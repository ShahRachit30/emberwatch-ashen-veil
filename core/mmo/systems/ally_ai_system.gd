class_name AllyAISystem
extends RefCounted

## Handles spawning and patrolling AI adventurer companions across outdoor zones.


func spawn_initial_allies(world: MMOServerWorld) -> void:
	var tp: float = MMOServerWorld.TILE_PX
	var presets: Array = [
		{"name": "Sir Garrick", "class_id": "warden", "zone_id": "ashen_outskirts", "pos": Vector2(20 * tp, 26 * tp)},
		{"name": "Lyra Swift", "class_id": "rogue", "zone_id": "ashen_outskirts", "pos": Vector2(15 * tp, 20 * tp)},
		{"name": "Pyre Vael", "class_id": "arcanist", "zone_id": "fungal_catacombs", "pos": Vector2(22 * tp, 28 * tp)},
	]
	for pr_v in presets:
		var pr: Dictionary = pr_v
		var ally := MMOAllyState.new()
		ally.id = world.alloc_id()
		ally.ally_name = str(pr["name"])
		ally.class_id = str(pr["class_id"])
		ally.zone_id = str(pr["zone_id"])
		ally.pos = pr["pos"]
		ally.home_pos = pr["pos"]
		ally.level = 3 if ally.zone_id == "ashen_outskirts" else 6
		world.ai_allies.append(ally)


func step_allies(world: MMOServerWorld, delta: float) -> void:
	for ally in world.ai_allies:
		if not ally.alive:
			ally.respawn_timer -= delta
			if ally.respawn_timer <= 0.0:
				ally.alive = true
				ally.hp = ally.max_hp
				ally.pos = ally.home_pos
			continue
		ally.attack_cd = maxf(0.0, ally.attack_cd - delta)
		ally.anim_t += delta * 5.0
		var zid: String = ally.zone_id
		var nearest_mob: MMOMonsterState = null
		var best_d: float = 160.0
		for m_v in world.monsters.get(zid, []):
			var m: MMOMonsterState = m_v
			if m.alive and not m.is_boss:
				var d: float = (m.pos - ally.pos).length()
				if d < best_d:
					best_d = d
					nearest_mob = m
		if nearest_mob != null:
			var to_m: Vector2 = nearest_mob.pos - ally.pos
			ally.facing = 1 if to_m.x >= 0 else -1
			var desired_r: float = 110.0 if ally.class_id == "arcanist" else 34.0
			if to_m.length() > desired_r:
				var nxt: Vector2 = ally.pos + to_m.normalized() * 82.0 * delta
				if MMOZoneBuilder.is_world_walkable(world.zones[zid], nxt, 7.0):
					ally.pos = nxt
			elif ally.attack_cd <= 0.0:
				ally.attack_cd = 1.15
				var dmg: int = 8 + ally.level * 2
				nearest_mob.hp = maxi(0, nearest_mob.hp - dmg)
				world.emit_event({"type": "combat_text", "zone_id": zid, "pos": nearest_mob.pos, "text": str(dmg), "kind": "dmg"})
				if ally.class_id == "arcanist":
					world.emit_event({"type": "vfx", "kind": "beam", "zone_id": zid, "from": ally.pos, "to": nearest_mob.pos, "color": "#ff8833"})
				if nearest_mob.hp <= 0:
					world.monster_sys.kill_monster(world, nearest_mob, -1, ally.ally_name)
		else:
			var to_home: Vector2 = ally.home_pos - ally.pos
			if to_home.length() > 16.0:
				var nxt: Vector2 = ally.pos + to_home.normalized() * 70.0 * delta
				if MMOZoneBuilder.is_world_walkable(world.zones[zid], nxt, 7.0):
					ally.pos = nxt
