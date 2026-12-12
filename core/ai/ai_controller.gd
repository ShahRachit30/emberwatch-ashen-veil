class_name AIController
extends RefCounted

## Data-driven monster AI state machine supporting 6 distinct tactical behaviours.


static func decide(mon: Monster, ws: WorldState) -> Dictionary:
	if mon.has_status("stun"):
		return {"action": "wait", "reason": "stunned"}

	var player: Player = ws.player
	var fm: FloorMap = ws.floor_map
	var dist_sq: int = (mon.pos - player.pos).length_squared()
	var cheb_dist: int = maxi(abs(mon.pos.x - player.pos.x), abs(mon.pos.y - player.pos.y))
	var sight_range: int = 6 if mon.ai_behaviour == "ambusher" else 9
	var can_see: bool = dist_sq <= sight_range * sight_range and FieldOfView.has_los(fm, mon.pos, player.pos, sight_range)

	# Boss phase transition below 50% HP
	if mon.ai_behaviour == "boss" and mon.boss_phase == 1 and mon.hp <= int(mon.get_max_hp() * 0.5):
		mon.boss_phase = 2
		mon.stats.set_layer("boss_phase", {"power": 15, "speed": 15})
		ws.add_message("%s enters a frenzied Phase 2!" % mon.actor_name)

	if can_see:
		mon.last_seen_player_pos = player.pos
		mon.ai_state = "chase"
		if mon.ai_behaviour == "pack_hunter":
			_alert_pack(mon, ws, player.pos)
	elif mon.ai_state == "idle":
		return {"action": "wait"}

	# Check flee threshold for kiters/casters when low HP (non-boss)
	if (mon.ai_behaviour == "ranged_kiter" or mon.ai_behaviour == "caster") and mon.hp <= int(mon.get_max_hp() * 0.25):
		mon.ai_state = "flee"

	var blocked := ws.get_blocked_positions(mon.id)

	# 1. Ranged / Caster / Boss ranged attack check
	if mon.attack_range > 1 and can_see and cheb_dist <= mon.attack_range:
		if (mon.ai_behaviour == "ranged_kiter" or mon.ai_behaviour == "caster") and cheb_dist <= 1:
			var kite_step := _step_away_from(mon.pos, player.pos, fm, blocked)
			if kite_step != Vector2i(-1, -1):
				return {"action": "move", "to": kite_step}
		return {"action": "attack", "target": player.pos}

	# 2. Melee adjacent attack
	if cheb_dist <= 1 and can_see:
		return {"action": "attack", "target": player.pos}

	# 3. Flee movement
	if mon.ai_state == "flee" and can_see:
		var flee_step := _step_away_from(mon.pos, player.pos, fm, blocked)
		if flee_step != Vector2i(-1, -1):
			return {"action": "move", "to": flee_step}
		if cheb_dist <= mon.attack_range and can_see:
			return {"action": "attack", "target": player.pos}

	# 4. Chase toward last seen player position
	if mon.last_seen_player_pos != Vector2i(-1, -1):
		if mon.pos == mon.last_seen_player_pos:
			mon.ai_state = "idle"
			mon.last_seen_player_pos = Vector2i(-1, -1)
			return {"action": "wait"}
		var path := GridPathfinding.find_path(fm, mon.pos, mon.last_seen_player_pos, blocked, false, 120)
		if not path.is_empty():
			var next_pos: Vector2i = path[0]
			if not blocked.has(next_pos):
				if fm.get_tile(next_pos) == TileTypes.Kind.DOOR_CLOSED:
					return {"action": "open_door", "to": next_pos}
				return {"action": "move", "to": next_pos}

	return {"action": "wait"}


static func _alert_pack(caller: Monster, ws: WorldState, player_pos: Vector2i) -> void:
	for other in ws.monsters:
		if not other.is_alive() or other.id == caller.id:
			continue
		if other.ai_behaviour == "pack_hunter" and (other.pos - caller.pos).length_squared() <= 36:
			other.ai_state = "chase"
			other.last_seen_player_pos = player_pos


static func _step_away_from(from_pos: Vector2i, threat_pos: Vector2i, fm: FloorMap, blocked: Dictionary) -> Vector2i:
	var best_pos := Vector2i(-1, -1)
	var best_dist: int = (from_pos - threat_pos).length_squared()
	for d in GridPathfinding.DIRS_8:
		var cand: Vector2i = from_pos + d
		if not fm.is_walkable(cand):
			continue
		if fm.get_tile(cand) == TileTypes.Kind.DOOR_CLOSED:
			continue
		if blocked.has(cand):
			continue
		if d.x != 0 and d.y != 0:
			if not fm.is_walkable(Vector2i(from_pos.x + d.x, from_pos.y)) or not fm.is_walkable(Vector2i(from_pos.x, from_pos.y + d.y)):
				continue
		var dist: int = (cand - threat_pos).length_squared()
		if dist > best_dist:
			best_dist = dist
			best_pos = cand
	return best_pos
