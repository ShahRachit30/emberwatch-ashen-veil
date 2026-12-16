class_name MMOServerWorld
extends RefCounted

## Authoritative real-time 2D MMORPG simulation: zones, players, AI allies,
## monster camps, aggro/leashing, cast bars, projectiles, telegraphs, loot & quests.

const TILE_PX := MMOZoneBuilder.TILE_PX

var data: GameData
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var zones: Dictionary = {} # zone_id -> zone_data from MMOZoneBuilder
var players: Dictionary = {} # peer_id (int) -> Dictionary
var ai_allies: Array = [] # Array of AI adventurer dicts
var monsters: Dictionary = {} # zone_id -> Array of monster dicts
var projectiles: Array = []
var telegraphs: Array = []
var loot_bags: Array = []
var pending_events: Array = [] # Events to broadcast to clients
var next_entity_id: int = 1000
var spawn_ai_allies: bool = true
var world_time: float = 0.0
var guard: ServerGuard = ServerGuard.new()


func initialize(p_data: GameData, seed_val: int = 4242, with_ai_allies: bool = true) -> void:
	data = p_data
	rng.seed = seed_val
	spawn_ai_allies = with_ai_allies
	guard.configure(data.mmo_balance)
	zones.clear()
	monsters.clear()
	players.clear()
	ai_allies.clear()
	projectiles.clear()
	telegraphs.clear()
	loot_bags.clear()
	pending_events.clear()

	for zdef in data.zones_list:
		var zid := str(zdef["id"])
		zones[zid] = MMOZoneBuilder.build_zone(zdef)
		monsters[zid] = []
		_spawn_zone_camps(zid, zdef)

	if spawn_ai_allies:
		_spawn_initial_allies()


func _alloc_id() -> int:
	next_entity_id += 1
	return next_entity_id


func _spawn_zone_camps(zid: String, zdef: Dictionary) -> void:
	for camp in zdef.get("camps", []):
		var cp: Array = camp.get("pos", [20, 20])
		var center := Vector2((float(cp[0]) + 0.5) * TILE_PX, (float(cp[1]) + 0.5) * TILE_PX)
		var depth: int = int(camp.get("depth", 1))
		var is_boss: bool = bool(camp.get("boss", false))
		var elite_first: bool = bool(camp.get("elite_first", false))
		var list: Array = camp.get("monsters", [])
		for i in range(list.size()):
			var m_def_id := str(list[i])
			var angle := float(i) * (TAU / maxf(1.0, float(list.size())))
			var off := Vector2.ZERO if is_boss else Vector2(cos(angle), sin(angle)) * 28.0
			var m: Variant = _create_mob(zid, m_def_id, center + off, depth, (elite_first and i == 0), is_boss)
			if m != null:
				monsters[zid].append(m)


func _create_mob(zid: String, def_id: String, spawn_pos: Vector2, depth: int, elite: bool, is_boss: bool) -> Variant:
	if not data.monsters.has(def_id):
		return null
	var mdef: Dictionary = data.monsters[def_id]
	var sc: Dictionary = data.balance.get("scaling", {})
	var hp_mult: float = 1.0 + float(sc.get("monster_hp_per_depth", 0.14)) * float(depth)
	var dmg_mult: float = 1.0 + float(sc.get("monster_dmg_per_depth", 0.10)) * float(depth)
	if elite:
		hp_mult += 0.55
		dmg_mult += 0.25

	var max_hp: int = maxi(12, int(round(float(mdef.get("hp", 16)) * hp_mult * (2.2 if is_boss else 1.5))))
	var dmg_min: int = maxi(2, int(round(float(mdef.get("damage_min", 4)) * dmg_mult)))
	var dmg_max: int = maxi(dmg_min, int(round(float(mdef.get("damage_max", 7)) * dmg_mult)))
	var title: String = ("Elite " if elite else "") + str(mdef.get("name", "Fiend"))

	return {
		"id": _alloc_id(),
		"def_id": def_id,
		"name": title,
		"zone_id": zid,
		"pos": spawn_pos,
		"spawn_pos": spawn_pos,
		"facing": 1,
		"hp": max_hp,
		"max_hp": max_hp,
		"dmg_min": dmg_min,
		"dmg_max": dmg_max,
		"armour": int(mdef.get("armour", 2)) + depth,
		"evasion": int(mdef.get("evasion", 5)),
		"speed": float(mdef.get("speed", 95)) * 0.72,
		"range": float(mdef.get("range", 1)) * 28.0 + 12.0,
		"ai": str(mdef.get("ai_behaviour", "melee_chaser")),
		"xp": int(mdef.get("xp", 12)) * (2 if elite else 1),
		"loot_chance": float(mdef.get("loot_chance", 0.35)) + (0.45 if elite else 0.0),
		"depth": depth,
		"is_elite": elite,
		"is_boss": is_boss,
		"boss_phase": 1,
		"alive": true,
		"respawn_timer": 0.0,
		"attack_cd": 0.0,
		"special_cd": 4.0,
		"cast_timer": 0.0,
		"cast_max": 0.0,
		"cast_name": "",
		"cast_target": Vector2.ZERO,
		"aggro": {}, # actor_id -> float threat
		"statuses": {}, # status_id -> {"dur": float, "pot": int, "tick": float}
		"anim_t": rng.randf_range(0.0, 4.0),
	}


func _spawn_initial_allies() -> void:
	var presets := [
		{"name": "Sir Garrick", "class_id": "warden", "zone_id": "ashen_outskirts", "pos": Vector2(20 * TILE_PX, 26 * TILE_PX)},
		{"name": "Lyra Swift", "class_id": "rogue", "zone_id": "ashen_outskirts", "pos": Vector2(15 * TILE_PX, 20 * TILE_PX)},
		{"name": "Pyre Vael", "class_id": "arcanist", "zone_id": "fungal_catacombs", "pos": Vector2(22 * TILE_PX, 28 * TILE_PX)},
	]
	for pr in presets:
		ai_allies.append({
			"id": _alloc_id(),
			"name": pr["name"],
			"class_id": pr["class_id"],
			"zone_id": pr["zone_id"],
			"pos": pr["pos"],
			"home_pos": pr["pos"],
			"facing": 1,
			"hp": 140,
			"max_hp": 140,
			"level": 3 if pr["zone_id"] == "ashen_outskirts" else 6,
			"attack_cd": 0.0,
			"alive": true,
			"respawn_timer": 0.0,
			"anim_t": 0.0,
		})


func register_player(peer_id: int, p_name: String, class_id: String, saved_dict: Dictionary = {}) -> Dictionary:
	var cid := class_id if data.classes.has(class_id) else "warden"
	var cls: Dictionary = data.classes[cid]
	var hub_def: Dictionary = data.zones["emberwatch_hub"]
	var sp: Array = hub_def.get("spawn_tile", [18, 15])
	var start_pos := Vector2((float(sp[0]) + 0.5) * TILE_PX, (float(sp[1]) + 0.5) * TILE_PX)

	var p_obj := Player.new()
	p_obj.id = peer_id
	var max_name_len: int = int(data.mmo_balance.get("server", {}).get("max_name_length", 16))
	p_obj.actor_name = ServerGuard.sanitize_player_name(p_name, peer_id, max_name_len)
	p_obj.class_id = cid
	p_obj.stats.set_base(cls.get("stats", {}))
	p_obj.xp_to_next = 40

	var gold: int = 50
	var weapon_upg: int = 0
	var armour_upg: int = 0
	var quests_state: Dictionary = {"q_rats": {"status": "available", "count": 0}}

	if not saved_dict.is_empty():
		p_obj = Player.from_dict(saved_dict.get("player_core", {}))
		p_obj.id = peer_id
		p_obj.actor_name = p_name if not p_name.strip_edges().is_empty() else p_obj.actor_name
		gold = int(saved_dict.get("gold", 50))
		weapon_upg = int(saved_dict.get("weapon_upgrade", 0))
		armour_upg = int(saved_dict.get("armour_upgrade", 0))
		quests_state = saved_dict.get("quests", quests_state).duplicate(true)
	else:
		for item_id in cls.get("starting_items", []):
			var it := LootGenerator.create_item_by_id(_alloc_id(), str(item_id), data, "common", true)
			if it == null:
				continue
			if it.slot == "weapon" and p_obj.equipment["weapon"] == null:
				p_obj.equip_item(it, "weapon")
			elif it.slot == "armour" and p_obj.equipment["armour"] == null:
				p_obj.equip_item(it, "armour")
			elif it.category == "consumable":
				var put_qs := false
				for qi in range(4):
					if p_obj.quick_slots[qi] == null:
						p_obj.quick_slots[qi] = it
						put_qs = true
						break
				if not put_qs:
					p_obj.inventory.add_auto(it)
			else:
				p_obj.inventory.add_auto(it)
		p_obj.recompute_all_modifiers()

	var max_hp: int = maxi(40, p_obj.get_max_hp() * 2 + 20)
	p_obj.hp = max_hp

	var p_state := {
		"peer_id": peer_id,
		"name": p_obj.actor_name,
		"class_id": p_obj.class_id,
		"core": p_obj,
		"zone_id": "emberwatch_hub",
		"pos": start_pos,
		"facing": 1,
		"move_vec": Vector2.ZERO,
		"aim_pos": start_pos + Vector2(32, 0),
		"hp": max_hp,
		"max_hp": max_hp,
		"mana": 100.0,
		"max_mana": 100.0,
		"gold": gold,
		"weapon_upgrade": weapon_upg,
		"armour_upgrade": armour_upg,
		"cooldowns": [0.0, 0.0, 0.0, 0.0, 0.0],
		"dash_cd": 0.0,
		"invuln_timer": 0.0,
		"cast_timer": 0.0,
		"cast_max": 0.0,
		"cast_skill_idx": -1,
		"cast_aim": Vector2.ZERO,
		"statuses": {},
		"buffs": {}, # buff_id -> {"dur": float, "mods": Dict}
		"quests": quests_state,
		"alive": true,
		"respawn_timer": 0.0,
		"anim_t": 0.0,
		"moving": false,
		"attack_anim": 0.0,
	}
	_recompute_player_derived(p_state)
	p_state["hp"] = p_state["max_hp"]
	players[peer_id] = p_state
	_emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s (%s) joined Emberwatch: Ashen Veil." % [p_state["name"], p_state["class_id"].capitalize()]})
	return p_state


func unregister_player(peer_id: int) -> void:
	guard.clear_peer(peer_id)
	if players.has(peer_id):
		var nm := str(players[peer_id]["name"])
		players.erase(peer_id)
		_emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s left the realm." % nm})


func handle_hello_rpc(peer_id: int, raw_name: Variant, raw_class_id: Variant) -> bool:
	var max_len: int = int(data.mmo_balance.get("server", {}).get("max_name_length", 16))
	var res := ServerGuard.validate_hello(players, peer_id, raw_name, raw_class_id, data, max_len)
	if not bool(res.get("ok", false)):
		guard.record_violation(peer_id)
		return false
	register_player(peer_id, str(res["name"]), str(res["class_id"]), {})
	return true


func handle_input_rpc(
	peer_id: int,
	move_vec: Variant,
	aim_pos: Variant,
	cast_slot: Variant,
	dash_pressed: Variant,
	interact_pressed: Variant,
	potion_pressed: Variant
) -> bool:
	if not guard.consume_rate(peer_id, "input", world_time):
		return false
	if not players.has(peer_id):
		guard.record_violation(peer_id)
		return false
	if not (dash_pressed is bool) or not (interact_pressed is bool) or not (potion_pressed is bool):
		guard.record_violation(peer_id)
		return false
	var ps: Dictionary = players[peer_id]
	var max_aim: float = float(data.mmo_balance.get("server", {}).get("max_aim_distance_px", 420.0))
	var vres := ServerGuard.validate_input(move_vec, aim_pos, cast_slot, ps["pos"], max_aim)
	if not bool(vres.get("ok", false)):
		guard.record_violation(peer_id)
		return false
	apply_player_input(
		peer_id,
		vres["move_vec"],
		vres["aim_pos"],
		int(vres["cast_slot"]),
		bool(dash_pressed),
		bool(interact_pressed),
		bool(potion_pressed)
	)
	return true


func handle_chat_rpc(peer_id: int, raw_text: Variant) -> String:
	if not guard.consume_rate(peer_id, "chat", world_time):
		return ""
	if not players.has(peer_id) or not (raw_text is String):
		guard.record_violation(peer_id)
		return ""
	var max_chat: int = int(data.mmo_balance.get("server", {}).get("max_chat_length", 120))
	var clean: String = (raw_text as String).strip_edges().substr(0, max_chat)
	return clean


func apply_player_input(peer_id: int, move_vec: Vector2, aim_pos: Vector2, cast_slot: int, dash_pressed: bool, interact_pressed: bool, potion_pressed: bool) -> void:
	if not players.has(peer_id):
		return
	var ps: Dictionary = players[peer_id]
	if not bool(ps["alive"]):
		return

	ps["move_vec"] = move_vec.limit_length(1.0)
	ps["aim_pos"] = aim_pos
	if absf(aim_pos.x - float(ps["pos"].x)) > 4.0:
		ps["facing"] = 1 if aim_pos.x >= float(ps["pos"].x) else -1
	elif absf(move_vec.x) > 0.1:
		ps["facing"] = 1 if move_vec.x > 0 else -1

	if dash_pressed and float(ps["dash_cd"]) <= 0.0 and float(ps["cast_timer"]) <= 0.0:
		_perform_dash(ps)

	if potion_pressed:
		_use_healing_potion(ps)

	if interact_pressed:
		_handle_interact(ps)

	if cast_slot >= 0 and cast_slot <= 4 and float(ps["cast_timer"]) <= 0.0:
		_try_start_skill(ps, cast_slot, aim_pos)


func step(delta: float) -> Array:
	pending_events.clear()
	world_time += delta

	_step_players(delta)
	_step_ai_allies(delta)
	_step_monsters(delta)
	_step_projectiles(delta)
	_step_telegraphs(delta)
	_step_loot_bags(delta)

	var out := pending_events.duplicate(true)
	pending_events.clear()
	return out


func _step_players(delta: float) -> void:
	for pid in players.keys():
		var ps: Dictionary = players[pid]
		if not bool(ps["alive"]):
			ps["respawn_timer"] = float(ps["respawn_timer"]) - delta
			if float(ps["respawn_timer"]) <= 0.0:
				_respawn_player_at_hub(ps)
			continue

		ps["attack_anim"] = maxf(0.0, float(ps["attack_anim"]) - delta)
		ps["invuln_timer"] = maxf(0.0, float(ps["invuln_timer"]) - delta)
		ps["dash_cd"] = maxf(0.0, float(ps["dash_cd"]) - delta)
		var cds: Array = ps["cooldowns"]
		for i in range(cds.size()):
			cds[i] = maxf(0.0, float(cds[i]) - delta)

		# Buff expiry
		var buffs: Dictionary = ps["buffs"]
		var buff_changed := false
		for bkey in buffs.keys():
			buffs[bkey]["dur"] = float(buffs[bkey]["dur"]) - delta
			if float(buffs[bkey]["dur"]) <= 0.0:
				buffs.erase(bkey)
				buff_changed = true
		if buff_changed:
			_recompute_player_derived(ps)

		# Natural regen (faster in hub)
		var zid := str(ps["zone_id"])
		var zdef: Dictionary = zones[zid]["def"]
		var in_hub := bool(zdef.get("safe_zone", false))
		var hp_regen: float = 14.0 if in_hub else 2.2
		var mp_regen: float = 18.0 if in_hub else 7.5
		ps["hp"] = mini(int(ps["max_hp"]), int(ps["hp"]) + (1 if int(world_time * 10) != int((world_time - delta) * 10) and rng.randf() < hp_regen * 0.1 else 0))
		if in_hub:
			ps["hp"] = mini(int(ps["max_hp"]), int(round(float(ps["hp"]) + hp_regen * delta)))
		ps["mana"] = minf(float(ps["max_mana"]), float(ps["mana"]) + mp_regen * delta)

		# Status ticks
		_tick_statuses(ps, delta, true)
		if not bool(ps["alive"]):
			continue

		# Cast bar progression
		if float(ps["cast_timer"]) > 0.0:
			ps["cast_timer"] = float(ps["cast_timer"]) - delta
			if float(ps["cast_timer"]) <= 0.0:
				var s_idx: int = int(ps["cast_skill_idx"])
				ps["cast_skill_idx"] = -1
				_execute_player_skill(ps, s_idx, ps["cast_aim"])
		else:
			# Movement
			var mv: Vector2 = ps["move_vec"]
			if mv.length_squared() > 0.01 and not _has_status(ps, "stun"):
				var core: Player = ps["core"]
				var spd: float = clampf(float(core.get_speed()) * 1.15, 70.0, 195.0)
				if _has_status(ps, "slow"):
					spd *= 0.65
				var zdata: Dictionary = zones[zid]
				var cur: Vector2 = ps["pos"]
				var step_v: Vector2 = mv * spd * delta
				var try_x := Vector2(cur.x + step_v.x, cur.y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_x, 7.0):
					cur = try_x
				var try_y := Vector2(cur.x, cur.y + step_v.y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_y, 7.0):
					cur = try_y
				ps["pos"] = cur
				ps["moving"] = true
				ps["anim_t"] = float(ps["anim_t"]) + delta * 8.0
			else:
				ps["moving"] = false
				ps["anim_t"] = float(ps["anim_t"]) + delta * 2.0


func _perform_dash(ps: Dictionary) -> void:
	ps["dash_cd"] = 2.6
	ps["invuln_timer"] = 0.35
	var dir: Vector2 = ps["move_vec"]
	if dir.length_squared() < 0.05:
		dir = (ps["aim_pos"] - ps["pos"]).normalized()
	if dir.length_squared() < 0.05:
		dir = Vector2(float(ps["facing"]), 0.0)
	var zdata: Dictionary = zones[str(ps["zone_id"])]
	var cur: Vector2 = ps["pos"]
	for _s in range(6):
		var cand: Vector2 = cur + dir * 11.0
		if MMOZoneBuilder.is_world_walkable(zdata, cand, 7.0):
			cur = cand
		else:
			break
	ps["pos"] = cur
	_emit_event({"type": "vfx", "kind": "dash", "zone_id": ps["zone_id"], "pos": cur, "color": "#88d4ff"})


func _try_start_skill(ps: Dictionary, slot_idx: int, aim_pos: Vector2) -> void:
	if _has_status(ps, "stun"):
		return
	var skills: Array = data.skills_by_class.get(str(ps["class_id"]), [])
	if slot_idx < 0 or slot_idx >= skills.size():
		return
	var sk: Dictionary = skills[slot_idx]
	var cds: Array = ps["cooldowns"]
	if float(cds[slot_idx]) > 0.0:
		return
	var cost: float = float(sk.get("mana_cost", 0.0))
	if float(ps["mana"]) < cost:
		return

	var zid := str(ps["zone_id"])
	if bool(zones[zid]["def"].get("safe_zone", false)) and str(sk.get("type", "")) != "buff_self":
		return

	ps["mana"] = float(ps["mana"]) - cost
	cds[slot_idx] = float(sk.get("cooldown", 1.0))
	var ct: float = float(sk.get("cast_time", 0.0))
	if ct > 0.01:
		ps["cast_timer"] = ct
		ps["cast_max"] = ct
		ps["cast_skill_idx"] = slot_idx
		ps["cast_aim"] = aim_pos
	else:
		_execute_player_skill(ps, slot_idx, aim_pos)


func _execute_player_skill(ps: Dictionary, slot_idx: int, aim_pos: Vector2) -> void:
	var skills: Array = data.skills_by_class.get(str(ps["class_id"]), [])
	if slot_idx < 0 or slot_idx >= skills.size():
		return
	var sk: Dictionary = skills[slot_idx]
	var stype := str(sk.get("type", "melee_arc"))
	var zid := str(ps["zone_id"])
	var pos: Vector2 = ps["pos"]
	var dir: Vector2 = (aim_pos - pos).normalized()
	if dir.length_squared() < 0.01:
		dir = Vector2(float(ps["facing"]), 0.0)

	ps["attack_anim"] = 0.22
	var mult: float = float(sk.get("damage_mult", 1.0))
	var status_id := str(sk.get("status", ""))
	var status_dur: float = float(sk.get("status_dur", 3.0))
	var col := str(sk.get("color", "#ffd25a"))

	match stype:
		"melee_arc":
			var rng_px: float = float(sk.get("range", 44.0))
			var half_arc: float = deg_to_rad(float(sk.get("arc_deg", 110.0)) * 0.5)
			_emit_event({"type": "vfx", "kind": "slash", "zone_id": zid, "pos": pos + dir * 20.0, "angle": dir.angle(), "color": col})
			for m in monsters.get(zid, []):
				if not bool(m["alive"]):
					continue
				var to_m: Vector2 = m["pos"] - pos
				if to_m.length() <= rng_px + 12.0:
					var ang := absf(dir.angle_to(to_m.normalized())) if to_m.length_squared() > 1.0 else 0.0
					if ang <= half_arc:
						_damage_monster(ps, m, mult, status_id, status_dur)

		"aoe_self":
			var rad: float = float(sk.get("radius", 80.0))
			_emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": pos, "radius": rad, "color": col})
			if str(sk.get("id", "")) == "warden_consecrate":
				var heal_v: int = maxi(8, int(round(float(ps["max_hp"]) * 0.10)))
				ps["hp"] = mini(int(ps["max_hp"]), int(ps["hp"]) + heal_v)
				_emit_event({"type": "combat_text", "zone_id": zid, "pos": pos, "text": "+%d" % heal_v, "kind": "heal"})
			for m in monsters.get(zid, []):
				if bool(m["alive"]) and (m["pos"] - pos).length() <= rad + 10.0:
					_damage_monster(ps, m, mult, status_id, status_dur)

		"buff_self":
			var b_mods: Dictionary = {}
			if sk.has("buff_armour"):
				b_mods["armour"] = int(sk["buff_armour"])
			if sk.has("buff_evasion"):
				b_mods["evasion"] = int(sk["buff_evasion"])
			if sk.has("buff_power"):
				b_mods["power"] = int(sk["buff_power"])
			ps["buffs"][str(sk["id"])] = {"dur": float(sk.get("buff_dur", 5.0)), "mods": b_mods}
			if sk.has("heal_pct"):
				var h: int = maxi(8, int(round(float(ps["max_hp"]) * float(sk["heal_pct"]) / 100.0)))
				ps["hp"] = mini(int(ps["max_hp"]), int(ps["hp"]) + h)
				_emit_event({"type": "combat_text", "zone_id": zid, "pos": pos, "text": "+%d" % h, "kind": "heal"})
			_recompute_player_derived(ps)
			_emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": pos, "radius": 28.0, "color": col})

		"projectile":
			_spawn_projectile(ps["peer_id"], true, zid, pos + dir * 10.0, dir * float(sk.get("speed", 350.0)), float(sk.get("range", 250.0)), mult, status_id, status_dur, col)

		"projectile_fan":
			var cnt: int = int(sk.get("count", 3))
			var spread: float = deg_to_rad(float(sk.get("spread_deg", 40.0)))
			var base_a := dir.angle()
			for i in range(cnt):
				var frac: float = 0.0 if cnt <= 1 else (float(i) / float(cnt - 1) - 0.5)
				var a := base_a + frac * spread
				var pdir := Vector2(cos(a), sin(a))
				_spawn_projectile(ps["peer_id"], true, zid, pos + pdir * 10.0, pdir * float(sk.get("speed", 360.0)), float(sk.get("range", 240.0)), mult, status_id, status_dur, col)

		"ground_aoe":
			var target: Vector2 = pos + (aim_pos - pos).limit_length(float(sk.get("range", 220.0)))
			var dmg := _calc_player_raw_damage(ps, mult)
			telegraphs.append({
				"id": _alloc_id(),
				"zone_id": zid,
				"pos": target,
				"radius": float(sk.get("radius", 64.0)),
				"timer": 0.35,
				"max_timer": 0.35,
				"is_player": true,
				"owner_id": ps["peer_id"],
				"damage": dmg,
				"status": status_id,
				"status_dur": status_dur,
				"color": col,
			})

		"dash_strike":
			var max_r: float = float(sk.get("range", 140.0))
			var steps: int = 8
			var step_len: float = minf(max_r, (aim_pos - pos).length()) / float(steps)
			var zdata: Dictionary = zones[zid]
			var cur := pos
			for _i in range(steps):
				var cand: Vector2 = cur + dir * step_len
				if MMOZoneBuilder.is_world_walkable(zdata, cand, 7.0):
					cur = cand
				else:
					break
			ps["pos"] = cur
			ps["invuln_timer"] = 0.25
			_emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": cur, "radius": 44.0, "color": col})
			for m in monsters.get(zid, []):
				if bool(m["alive"]) and (m["pos"] - cur).length() <= 50.0:
					_damage_monster(ps, m, mult, status_id, status_dur)


func _spawn_projectile(owner_id: int, is_player: bool, zid: String, pos: Vector2, vel: Vector2, max_range: float, mult: float, status_id: String, status_dur: float, col: String) -> void:
	projectiles.append({
		"id": _alloc_id(),
		"owner_id": owner_id,
		"is_player": is_player,
		"zone_id": zid,
		"pos": pos,
		"vel": vel,
		"range_left": max_range,
		"mult": mult,
		"status": status_id,
		"status_dur": status_dur,
		"color": col,
	})


func _calc_player_raw_damage(ps: Dictionary, mult: float) -> int:
	var core: Player = ps["core"]
	var rng_vec := core.get_weapon_damage_range()
	var upg_bonus: int = int(ps["weapon_upgrade"]) * 2
	var roll: int = rng.randi_range(rng_vec.x + upg_bonus, rng_vec.y + upg_bonus + 1)
	var pwr: float = core.stats.get_stat("power", 0.0)
	return maxi(1, int(round(float(roll) * maxf(0.3, 1.0 + pwr / 100.0) * mult)))


func _damage_monster(ps: Dictionary, m: Dictionary, mult: float, status_id: String, status_dur: float) -> void:
	if not bool(m["alive"]):
		return
	var core: Player = ps["core"]
	var hit_chance: float = clampf(84.0 + core.stats.get_stat("accuracy", 0.0) - float(m["evasion"]), 10.0, 98.0)
	if rng.randf_range(0.0, 100.0) >= hit_chance:
		_emit_event({"type": "combat_text", "zone_id": m["zone_id"], "pos": m["pos"], "text": "MISS", "kind": "miss"})
		return

	var crit_chance: float = core.stats.get_stat("crit_chance", 8.0)
	var is_crit: bool = rng.randf_range(0.0, 100.0) < crit_chance
	var raw: float = float(_calc_player_raw_damage(ps, mult))
	if is_crit:
		raw *= 1.6
	var armour_eff: float = float(m["armour"]) * (0.5 if is_crit else 1.0)
	var mit: float = 100.0 / (100.0 + maxf(0.0, armour_eff))
	var dmg: int = maxi(1, int(round(raw * mit)))

	m["hp"] = maxi(0, int(m["hp"]) - dmg)
	var aggro: Dictionary = m["aggro"]
	aggro[ps["peer_id"]] = float(aggro.get(ps["peer_id"], 0.0)) + float(dmg)

	if not status_id.is_empty():
		_apply_status(m, status_id, status_dur, 3)

	_emit_event({
		"type": "combat_text",
		"zone_id": m["zone_id"],
		"pos": m["pos"],
		"text": ("!" if is_crit else "") + str(dmg),
		"kind": "crit" if is_crit else "dmg",
	})

	if int(m["hp"]) <= 0:
		_kill_monster(m, ps)


func _kill_monster(m: Dictionary, killer_ps: Dictionary) -> void:
	m["alive"] = false
	m["respawn_timer"] = 90.0 if bool(m["is_boss"]) else 18.0
	m["aggro"].clear()
	m["cast_timer"] = 0.0

	var zid := str(m["zone_id"])
	var xp_gain: int = int(m["xp"])
	var gold_gain: int = rng.randi_range(4, 10) + int(m["depth"]) * 3 + (50 if bool(m["is_boss"]) else 0)

	# Grant XP & quest progress to all players in the same zone who dealt threat or are nearby
	for pid in players.keys():
		var ps: Dictionary = players[pid]
		if str(ps["zone_id"]) != zid or not bool(ps["alive"]):
			continue
		if pid == int(killer_ps.get("peer_id", -1)) or (ps["pos"] - m["pos"]).length() <= 260.0:
			_grant_xp(ps, xp_gain)
			_advance_quests(ps, str(m["def_id"]))
			var core: Player = ps["core"]
			core.kills += 1

	# Drop loot bag
	var dropped_item: Dictionary = {}
	if bool(m["is_boss"]) or rng.randf() < float(m["loot_chance"]):
		var ws_tmp := WorldState.new()
		ws_tmp.next_uid = next_entity_id
		var it := LootGenerator.roll_loot(rng, ws_tmp, data, int(m["depth"]), bool(m["is_elite"]) or bool(m["is_boss"]), 1 if bool(m["is_boss"]) else 0)
		next_entity_id = ws_tmp.next_uid + 1
		if it != null:
			dropped_item = it.to_dict()

	loot_bags.append({
		"id": _alloc_id(),
		"zone_id": zid,
		"pos": m["pos"],
		"gold": gold_gain,
		"item": dropped_item,
		"ttl": 90.0,
	})

	if bool(m["is_boss"]):
		_emit_event({"type": "chat", "zone_id": "all", "sender": "WORLD", "text": "%s has been slain by %s!" % [m["name"], killer_ps.get("name", "Heroes")]})


func _grant_xp(ps: Dictionary, amount: int) -> void:
	var core: Player = ps["core"]
	core.xp += amount
	_emit_event({"type": "combat_text", "zone_id": ps["zone_id"], "pos": ps["pos"] + Vector2(0, -14), "text": "+%d XP" % amount, "kind": "xp"})
	while core.xp >= core.xp_to_next:
		core.xp -= core.xp_to_next
		core.level += 1
		core.xp_to_next = int(round(35.0 * pow(float(core.level), 1.5)))
		_recompute_player_derived(ps)
		ps["hp"] = int(ps["max_hp"])
		ps["mana"] = float(ps["max_mana"])
		_emit_event({"type": "level_up", "peer_id": ps["peer_id"], "level": core.level, "zone_id": ps["zone_id"], "pos": ps["pos"]})
		_emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s reached Level %d!" % [ps["name"], core.level]})


func _advance_quests(ps: Dictionary, def_id: String) -> void:
	var qs: Dictionary = ps["quests"]
	for qid in qs.keys():
		var st: Dictionary = qs[qid]
		if str(st.get("status", "")) != "active":
			continue
		var qdef: Dictionary = data.quests.get(qid, {})
		var targets: Array = qdef.get("target_ids", [])
		if targets.has(def_id):
			var req: int = int(qdef.get("required_count", 1))
			st["count"] = mini(req, int(st.get("count", 0)) + 1)
			if int(st["count"]) >= req:
				st["status"] = "ready"
				_emit_event({"type": "chat", "zone_id": ps["zone_id"], "peer_id": ps["peer_id"], "sender": "QUEST", "text": "Quest complete: %s! Return to Marshal Vance." % str(qdef.get("title", qid))})


func _step_ai_allies(delta: float) -> void:
	for ally in ai_allies:
		if not bool(ally["alive"]):
			ally["respawn_timer"] = float(ally["respawn_timer"]) - delta
			if float(ally["respawn_timer"]) <= 0.0:
				ally["alive"] = true
				ally["hp"] = ally["max_hp"]
				ally["pos"] = ally["home_pos"]
			continue
		ally["attack_cd"] = maxf(0.0, float(ally["attack_cd"]) - delta)
		ally["anim_t"] = float(ally["anim_t"]) + delta * 5.0
		var zid := str(ally["zone_id"])
		var nearest_mob: Variant = null
		var best_d := 160.0
		for m in monsters.get(zid, []):
			if bool(m["alive"]) and not bool(m["is_boss"]):
				var d: float = (m["pos"] - ally["pos"]).length()
				if d < best_d:
					best_d = d
					nearest_mob = m
		if nearest_mob != null:
			var to_m: Vector2 = nearest_mob["pos"] - ally["pos"]
			ally["facing"] = 1 if to_m.x >= 0 else -1
			var desired_r: float = 110.0 if str(ally["class_id"]) == "arcanist" else 34.0
			if to_m.length() > desired_r:
				var nxt: Vector2 = ally["pos"] + to_m.normalized() * 82.0 * delta
				if MMOZoneBuilder.is_world_walkable(zones[zid], nxt, 7.0):
					ally["pos"] = nxt
			elif float(ally["attack_cd"]) <= 0.0:
				ally["attack_cd"] = 1.15
				var dmg := 8 + int(ally["level"]) * 2
				nearest_mob["hp"] = maxi(0, int(nearest_mob["hp"]) - dmg)
				_emit_event({"type": "combat_text", "zone_id": zid, "pos": nearest_mob["pos"], "text": str(dmg), "kind": "dmg"})
				if str(ally["class_id"]) == "arcanist":
					_emit_event({"type": "vfx", "kind": "beam", "zone_id": zid, "from": ally["pos"], "to": nearest_mob["pos"], "color": "#ff8833"})
				if int(nearest_mob["hp"]) <= 0:
					_kill_monster(nearest_mob, {"peer_id": -1, "name": ally["name"]})
		else:
			var to_home: Vector2 = ally["home_pos"] - ally["pos"]
			if to_home.length() > 16.0:
				var nxt: Vector2 = ally["pos"] + to_home.normalized() * 70.0 * delta
				if MMOZoneBuilder.is_world_walkable(zones[zid], nxt, 7.0):
					ally["pos"] = nxt


func _step_monsters(delta: float) -> void:
	for zid in monsters.keys():
		var list: Array = monsters[zid]
		var zdata: Dictionary = zones[zid]
		for m in list:
			if not bool(m["alive"]):
				m["respawn_timer"] = float(m["respawn_timer"]) - delta
				if float(m["respawn_timer"]) <= 0.0:
					m["alive"] = true
					m["hp"] = m["max_hp"]
					m["pos"] = m["spawn_pos"]
					m["boss_phase"] = 1
					m["statuses"].clear()
				continue

			m["anim_t"] = float(m["anim_t"]) + delta * 4.5
			m["attack_cd"] = maxf(0.0, float(m["attack_cd"]) - delta)
			m["special_cd"] = maxf(0.0, float(m["special_cd"]) - delta)

			_tick_statuses(m, delta, false)
			if not bool(m["alive"]):
				continue
			if _has_status(m, "stun"):
				continue

			# Boss Phase 2 transition
			if bool(m["is_boss"]) and int(m["boss_phase"]) == 1 and int(m["hp"]) <= int(m["max_hp"]) / 2:
				m["boss_phase"] = 2
				m["speed"] = float(m["speed"]) * 1.25
				_emit_event({"type": "chat", "zone_id": zid, "sender": "BOSS", "text": "%s enters Phase 2!" % m["name"]})

			# Find target player via aggro or proximity
			var target_ps: Dictionary = _pick_mob_target(m)
			if target_ps.is_empty():
				# Leash back toward spawn
				var to_sp: Vector2 = m["spawn_pos"] - m["pos"]
				if to_sp.length() > 14.0:
					m["pos"] = m["pos"] + to_sp.normalized() * float(m["speed"]) * delta
					m["hp"] = mini(int(m["max_hp"]), int(m["hp"]) + 1)
				m["cast_timer"] = 0.0
				continue

			# Leash if too far from spawn
			if (m["pos"] - m["spawn_pos"]).length() > 260.0 and not bool(m["is_boss"]):
				m["aggro"].clear()
				continue

			# Monster cast bar execution
			if float(m["cast_timer"]) > 0.0:
				m["cast_timer"] = float(m["cast_timer"]) - delta
				if float(m["cast_timer"]) <= 0.0:
					_finish_mob_cast(m)
				continue

			var to_p: Vector2 = target_ps["pos"] - m["pos"]
			var dist: float = to_p.length()
			m["facing"] = 1 if to_p.x >= 0 else -1

			# Boss / Caster special telegraphed AoE
			if (bool(m["is_boss"]) or str(m["ai"]) == "caster") and float(m["special_cd"]) <= 0.0 and dist <= 220.0:
				m["special_cd"] = 4.5 if bool(m["is_boss"]) and int(m["boss_phase"]) == 2 else 6.5
				m["cast_timer"] = 0.85
				m["cast_max"] = 0.85
				m["cast_name"] = "Ashen Slam" if bool(m["is_boss"]) else "Hex Blast"
				m["cast_target"] = target_ps["pos"]
				telegraphs.append({
					"id": _alloc_id(),
					"zone_id": zid,
					"pos": target_ps["pos"],
					"radius": 62.0 if bool(m["is_boss"]) else 42.0,
					"timer": 0.85,
					"max_timer": 0.85,
					"is_player": false,
					"owner_id": m["id"],
					"damage": int(round(float(m["dmg_max"]) * 1.45)),
					"status": "burn" if bool(m["is_boss"]) else "slow",
					"status_dur": 3.5,
					"color": "#ff3838",
				})
				continue

			var atk_r: float = float(m["range"])
			if dist <= atk_r:
				if float(m["attack_cd"]) <= 0.0:
					m["attack_cd"] = 1.25
					if atk_r > 60.0:
						var dir := to_p.normalized()
						_spawn_projectile(m["id"], false, zid, m["pos"] + dir * 10.0, dir * 240.0, atk_r + 40.0, float(m["dmg_max"]), "", 0.0, "#ff5844")
					else:
						_damage_player(target_ps, rng.randi_range(int(m["dmg_min"]), int(m["dmg_max"])), m["name"], "", 0.0)
			else:
				var spd: float = float(m["speed"]) * (0.65 if _has_status(m, "slow") else 1.0)
				var step_v: Vector2 = to_p.normalized() * spd * delta
				var try_x := Vector2(m["pos"].x + step_v.x, m["pos"].y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_x, 7.0):
					m["pos"] = try_x
				var try_y := Vector2(m["pos"].x, m["pos"].y + step_v.y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_y, 7.0):
					m["pos"] = try_y


func _finish_mob_cast(m: Dictionary) -> void:
	m["cast_name"] = ""


func _pick_mob_target(m: Dictionary) -> Dictionary:
	var zid := str(m["zone_id"])
	var aggro: Dictionary = m["aggro"]
	var best_ps: Dictionary = {}
	var best_threat: float = -1.0
	for pid in aggro.keys():
		if players.has(pid):
			var ps: Dictionary = players[pid]
			if bool(ps["alive"]) and str(ps["zone_id"]) == zid and (ps["pos"] - m["pos"]).length() <= 280.0:
				if float(aggro[pid]) > best_threat:
					best_threat = float(aggro[pid])
					best_ps = ps
	if not best_ps.is_empty():
		return best_ps

	# Otherwise aggro nearest player within sight radius
	var sight: float = 175.0 if bool(m["is_boss"]) else 135.0
	var closest_d := sight
	for pid in players.keys():
		var ps: Dictionary = players[pid]
		if bool(ps["alive"]) and str(ps["zone_id"]) == zid:
			var d: float = (ps["pos"] - m["pos"]).length()
			if d < closest_d:
				closest_d = d
				best_ps = ps
	return best_ps


func _damage_player(ps: Dictionary, raw_dmg: int, source_name: String, status_id: String, status_dur: float) -> void:
	if not bool(ps["alive"]) or float(ps["invuln_timer"]) > 0.0:
		return
	var core: Player = ps["core"]
	var eva: float = core.stats.get_stat("evasion", 5.0)
	if rng.randf_range(0.0, 100.0) < clampf(eva * 0.6, 0.0, 45.0):
		_emit_event({"type": "combat_text", "zone_id": ps["zone_id"], "pos": ps["pos"], "text": "DODGE", "kind": "miss"})
		return
	var arm: float = core.stats.get_stat("armour", 5.0) + float(ps["armour_upgrade"]) * 3.0
	var mit: float = 100.0 / (100.0 + maxf(0.0, arm))
	var dmg: int = maxi(1, int(round(float(raw_dmg) * mit)))
	ps["hp"] = maxi(0, int(ps["hp"]) - dmg)
	if not status_id.is_empty():
		_apply_status(ps, status_id, status_dur, 2)
	_emit_event({"type": "combat_text", "zone_id": ps["zone_id"], "pos": ps["pos"], "text": "-" + str(dmg), "kind": "player_hurt"})
	if int(ps["hp"]) <= 0:
		_kill_player(ps, source_name)


func _kill_player(ps: Dictionary, source_name: String) -> void:
	ps["alive"] = false
	ps["respawn_timer"] = 3.0
	ps["cast_timer"] = 0.0
	var lost_gold: int = int(floor(float(ps["gold"]) * 0.1))
	ps["gold"] = maxi(0, int(ps["gold"]) - lost_gold)
	_emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s fell to %s! Respawning in Emberwatch..." % [ps["name"], source_name]})


func _respawn_player_at_hub(ps: Dictionary) -> void:
	var hub_def: Dictionary = zones["emberwatch_hub"]["def"]
	var sp: Array = hub_def.get("spawn_tile", [18, 15])
	ps["zone_id"] = "emberwatch_hub"
	ps["pos"] = Vector2((float(sp[0]) + 0.5) * TILE_PX, (float(sp[1]) + 0.5) * TILE_PX)
	ps["alive"] = true
	ps["hp"] = ps["max_hp"]
	ps["mana"] = ps["max_mana"]
	ps["statuses"].clear()


func _step_projectiles(delta: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var pr: Dictionary = projectiles[i]
		var step_v: Vector2 = pr["vel"] * delta
		pr["pos"] = pr["pos"] + step_v
		pr["range_left"] = float(pr["range_left"]) - step_v.length()
		var zid := str(pr["zone_id"])

		if float(pr["range_left"]) <= 0.0 or not MMOZoneBuilder.is_world_walkable(zones[zid], pr["pos"], 2.0):
			projectiles.remove_at(i)
			continue

		if bool(pr["is_player"]):
			var pid: int = int(pr["owner_id"])
			var hit := false
			if players.has(pid):
				var ps: Dictionary = players[pid]
				for m in monsters.get(zid, []):
					if bool(m["alive"]) and (m["pos"] - pr["pos"]).length() <= 14.0:
						_damage_monster(ps, m, float(pr["mult"]), str(pr["status"]), float(pr["status_dur"]))
						hit = true
						break
			if hit:
				projectiles.remove_at(i)
		else:
			var hit_p := false
			for pid in players.keys():
				var ps: Dictionary = players[pid]
				if bool(ps["alive"]) and str(ps["zone_id"]) == zid and (ps["pos"] - pr["pos"]).length() <= 12.0:
					_damage_player(ps, int(round(float(pr["mult"]))), "Ranged Foe", str(pr["status"]), float(pr["status_dur"]))
					hit_p = true
					break
			if hit_p:
				projectiles.remove_at(i)


func _step_telegraphs(delta: float) -> void:
	for i in range(telegraphs.size() - 1, -1, -1):
		var tg: Dictionary = telegraphs[i]
		tg["timer"] = float(tg["timer"]) - delta
		if float(tg["timer"]) <= 0.0:
			var zid := str(tg["zone_id"])
			var rad: float = float(tg["radius"])
			_emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": tg["pos"], "radius": rad, "color": tg["color"]})
			if bool(tg["is_player"]):
				var oid: int = int(tg["owner_id"])
				if players.has(oid):
					var ps: Dictionary = players[oid]
					for m in monsters.get(zid, []):
						if bool(m["alive"]) and (m["pos"] - tg["pos"]).length() <= rad + 10.0:
							_damage_monster(ps, m, 1.8, str(tg["status"]), float(tg["status_dur"]))
			else:
				for pid in players.keys():
					var ps: Dictionary = players[pid]
					if bool(ps["alive"]) and str(ps["zone_id"]) == zid and (ps["pos"] - tg["pos"]).length() <= rad:
						_damage_player(ps, int(tg["damage"]), "Boss AoE", str(tg["status"]), float(tg["status_dur"]))
			telegraphs.remove_at(i)


func _step_loot_bags(delta: float) -> void:
	for i in range(loot_bags.size() - 1, -1, -1):
		loot_bags[i]["ttl"] = float(loot_bags[i]["ttl"]) - delta
		if float(loot_bags[i]["ttl"]) <= 0.0:
			loot_bags.remove_at(i)


func _handle_interact(ps: Dictionary) -> void:
	var zid := str(ps["zone_id"])
	var pos: Vector2 = ps["pos"]

	# 1. Pick up nearby loot bag
	for i in range(loot_bags.size() - 1, -1, -1):
		var bag: Dictionary = loot_bags[i]
		if str(bag["zone_id"]) == zid and (bag["pos"] - pos).length() <= 32.0:
			var g: int = int(bag["gold"])
			ps["gold"] = int(ps["gold"]) + g
			var msg := "+%d Gold" % g
			var it_dict: Dictionary = bag.get("item", {})
			if not it_dict.is_empty():
				var it := ItemInstance.from_dict(it_dict)
				var core: Player = ps["core"]
				if it.category == "consumable":
					var slotted := false
					for qi in range(4):
						if core.quick_slots[qi] == null:
							core.quick_slots[qi] = it
							slotted = true
							break
					if not slotted and not core.inventory.add_auto(it):
						_emit_event({"type": "chat", "zone_id": zid, "peer_id": ps["peer_id"], "sender": "LOOT", "text": "Bag full for %s!" % it.get_display_name()})
						return
				elif not core.inventory.add_auto(it):
					_emit_event({"type": "chat", "zone_id": zid, "peer_id": ps["peer_id"], "sender": "LOOT", "text": "Bag full for %s!" % it.get_display_name()})
					return
				msg += " & %s" % it.get_display_name()
			loot_bags.remove_at(i)
			_emit_event({"type": "combat_text", "zone_id": zid, "pos": pos, "text": msg, "kind": "loot"})
			_emit_event({"type": "chat", "zone_id": zid, "peer_id": ps["peer_id"], "sender": "LOOT", "text": "Looted %s." % msg})
			return

	# 2. Check Portal
	var zdef: Dictionary = zones[zid]["def"]
	for pt in zdef.get("portals", []):
		var pp: Array = pt["pos"]
		var p_world := Vector2((float(pp[0]) + 0.5) * TILE_PX, (float(pp[1]) + 0.5) * TILE_PX)
		if (p_world - pos).length() <= 34.0:
			var tz := str(pt["target_zone"])
			var tp: Array = pt["target_pos"]
			ps["zone_id"] = tz
			ps["pos"] = Vector2((float(tp[0]) + 0.5) * TILE_PX, (float(tp[1]) + 0.5) * TILE_PX)
			ps["cast_timer"] = 0.0
			_emit_event({"type": "zone_changed", "peer_id": ps["peer_id"], "zone_id": tz})
			return

	# 3. Check NPCs
	for npc in zdef.get("npcs", []):
		var np: Array = npc["pos"]
		var n_world := Vector2((float(np[0]) + 0.5) * TILE_PX, (float(np[1]) + 0.5) * TILE_PX)
		if (n_world - pos).length() <= 42.0:
			_emit_event({"type": "open_npc", "peer_id": ps["peer_id"], "role": npc["role"], "name": npc["name"]})
			return


func _use_healing_potion(ps: Dictionary) -> void:
	var core: Player = ps["core"]
	for qi in range(4):
		var it: ItemInstance = core.quick_slots[qi]
		if it != null and it.category == "consumable":
			var eff := it.use_effect
			if str(eff.get("type", "")) == "heal" or eff.has("heal"):
				var amt: int = maxi(15, int(eff.get("amount", eff.get("heal", 25))))
				ps["hp"] = mini(int(ps["max_hp"]), int(ps["hp"]) + amt)
				core.quick_slots[qi] = null
				_emit_event({"type": "combat_text", "zone_id": ps["zone_id"], "pos": ps["pos"], "text": "+%d HP" % amt, "kind": "heal"})
				return


func handle_inventory_action(peer_id: int, act: Variant, check_rate: bool = false) -> bool:
	if check_rate and not guard.consume_rate(peer_id, "inventory", world_time):
		return false
	if not players.has(peer_id):
		if check_rate:
			guard.record_violation(peer_id)
		return false
	var ps: Dictionary = players[peer_id]
	var core: Player = ps["core"]
	var vres := ServerGuard.validate_inventory_action(act, core)
	if not bool(vres.get("ok", false)):
		if check_rate:
			guard.record_violation(peer_id)
		return false

	var kind := str(vres["kind"])
	match kind:
		"equip":
			var uid: int = int(vres["uid"])
			var req_slot: String = str(vres["slot"])
			var it: ItemInstance = core.inventory.items_by_uid[uid]
			var orig_pos: Vector2i = it.bag_pos
			var orig_rot: int = it.rotation
			core.inventory.remove_item(uid)
			var prev := core.equip_item(it, req_slot)
			if prev != null and not core.inventory.add_auto(prev):
				# Roll back so neither item is lost if old gear cannot fit back into bag
				var target_key := req_slot
				if target_key.is_empty():
					target_key = "trinket_1" if it.slot == "trinket" else it.slot
				core.equipment[target_key] = prev
				core.inventory.place_item(it, orig_pos, orig_rot)
				_recompute_player_derived(ps)
				return false
		"unequip":
			var slot := str(vres["slot"])
			var prev: ItemInstance = core.equipment.get(slot, null)
			if prev == null or not core.inventory.add_auto(prev):
				return false
			core.equipment[slot] = null
		"rotate":
			if not core.inventory.rotate_item(int(vres["uid"])):
				return false
		"move":
			var it: ItemInstance = core.inventory.items_by_uid[int(vres["uid"])]
			if not core.inventory.place_item(it, Vector2i(int(vres["x"]), int(vres["y"])), int(vres["rot"])):
				return false
		"auto_pack":
			core.inventory.auto_arrange()
		"use":
			var uid: int = int(vres["uid"])
			var it: ItemInstance = core.inventory.remove_item(uid)
			var amt: int = maxi(20, int(it.use_effect.get("amount", 25)))
			ps["hp"] = mini(int(ps["max_hp"]), int(ps["hp"]) + amt)
			_emit_event({"type": "combat_text", "zone_id": ps["zone_id"], "pos": ps["pos"], "text": "+%d HP" % amt, "kind": "heal"})
	_recompute_player_derived(ps)
	return true


func handle_npc_action(peer_id: int, act: Variant, enforce_distance: bool = true, check_rate: bool = false) -> bool:
	if check_rate and not guard.consume_rate(peer_id, "npc", world_time):
		return false
	if not players.has(peer_id):
		if check_rate:
			guard.record_violation(peer_id)
		return false
	var ps: Dictionary = players[peer_id]
	var core: Player = ps["core"]
	var npc_range: float = float(data.mmo_balance.get("server", {}).get("npc_interact_range_px", 72.0))
	if enforce_distance:
		var vres := ServerGuard.validate_npc_action(act, ps, zones, data, npc_range)
		if not bool(vres.get("ok", false)):
			if check_rate:
				guard.record_violation(peer_id)
			return false
	elif not (act is Dictionary):
		return false

	var d: Dictionary = act
	var kind := str(d.get("kind", ""))
	var combat_cfg: Dictionary = data.mmo_balance.get("combat", {})
	var pot_cost: int = int(combat_cfg.get("potion_cost", 25))
	var max_upg: int = int(combat_cfg.get("max_gear_upgrade", 5))
	var base_upg_cost: int = int(combat_cfg.get("gear_upgrade_base_cost", 40))

	match kind:
		"accept_quest":
			var qid := str(d.get("quest_id", ""))
			if not data.quests.has(qid):
				return false
			if not ps["quests"].has(qid):
				ps["quests"][qid] = {"status": "active", "count": 0}
			elif str(ps["quests"][qid]["status"]) == "available":
				ps["quests"][qid]["status"] = "active"
		"turnin_quest":
			var qid := str(d.get("quest_id", ""))
			if not ps["quests"].has(qid) or str(ps["quests"][qid]["status"]) != "ready":
				return false
			var qdef: Dictionary = data.quests[qid]
			ps["quests"][qid]["status"] = "completed"
			ps["gold"] = int(ps["gold"]) + int(qdef.get("reward_gold", 50))
			_grant_xp(ps, int(qdef.get("reward_xp", 80)))
			var rew_id := str(qdef.get("reward_item", ""))
			if not rew_id.is_empty():
				var it := LootGenerator.create_item_by_id(_alloc_id(), rew_id, data, "rare", true)
				if it != null:
					core.inventory.add_auto(it)
			for q_entry in data.quests_list:
				var nid := str(q_entry["id"])
				if not ps["quests"].has(nid):
					ps["quests"][nid] = {"status": "available", "count": 0}
					break
		"buy_potion":
			if int(ps["gold"]) < pot_cost:
				return false
			var pot := LootGenerator.create_item_by_id(_alloc_id(), "small_healing_vial", data, "common", true)
			var placed := false
			for qi in range(4):
				if core.quick_slots[qi] == null:
					core.quick_slots[qi] = pot
					placed = true
					break
			if not placed:
				placed = core.inventory.add_auto(pot)
			if not placed:
				return false
			ps["gold"] = int(ps["gold"]) - pot_cost
		"upgrade_weapon":
			var cost := (int(ps["weapon_upgrade"]) + 1) * base_upg_cost
			if int(ps["gold"]) < cost or int(ps["weapon_upgrade"]) >= max_upg:
				return false
			ps["gold"] = int(ps["gold"]) - cost
			ps["weapon_upgrade"] = int(ps["weapon_upgrade"]) + 1
		"upgrade_armour":
			var cost := (int(ps["armour_upgrade"]) + 1) * base_upg_cost
			if int(ps["gold"]) < cost or int(ps["armour_upgrade"]) >= max_upg:
				return false
			ps["gold"] = int(ps["gold"]) - cost
			ps["armour_upgrade"] = int(ps["armour_upgrade"]) + 1
		"sell_bag":
			var sold := 0
			var uids := core.inventory.items_by_uid.keys()
			for uid in uids:
				var it: ItemInstance = core.inventory.items_by_uid[uid]
				if it.category != "relic":
					core.inventory.remove_item(uid)
					sold += 15 if it.rarity == "common" else 30
			ps["gold"] = int(ps["gold"]) + sold
		"switch_class":
			var cid := str(d.get("class_id", "warden"))
			if not data.classes.has(cid):
				return false
			ps["class_id"] = cid
			core.class_id = cid
			core.stats.set_base(data.classes[cid].get("stats", {}))
		_:
			return false
	_recompute_player_derived(ps)
	return true


func _recompute_player_derived(ps: Dictionary) -> void:
	var core: Player = ps["core"]
	core.recompute_all_modifiers()
	var buff_mods: Dictionary = {}
	for b in ps["buffs"].values():
		var m: Dictionary = b["mods"]
		for k in m.keys():
			buff_mods[k] = float(buff_mods.get(k, 0.0)) + float(m[k])
	core.stats.set_layer("mmo_buffs", buff_mods)
	ps["max_hp"] = maxi(40, core.get_max_hp() * 2 + 20)
	ps["hp"] = mini(int(ps["hp"]), int(ps["max_hp"]))


func _apply_status(target: Dictionary, sid: String, dur: float, pot: int) -> void:
	var sts: Dictionary = target["statuses"]
	sts[sid] = {"dur": maxf(dur, float(sts.get(sid, {}).get("dur", 0.0))), "pot": pot, "tick": 1.0}


func _has_status(target: Dictionary, sid: String) -> bool:
	return target["statuses"].has(sid)


func _tick_statuses(target: Dictionary, delta: float, is_player: bool) -> void:
	var sts: Dictionary = target["statuses"]
	for sid in sts.keys():
		sts[sid]["dur"] = float(sts[sid]["dur"]) - delta
		if sid == "burn" or sid == "bleed" or sid == "poison":
			sts[sid]["tick"] = float(sts[sid]["tick"]) - delta
			if float(sts[sid]["tick"]) <= 0.0:
				sts[sid]["tick"] = 1.0
				var dmg: int = int(sts[sid]["pot"])
				target["hp"] = maxi(0, int(target["hp"]) - dmg)
				_emit_event({"type": "combat_text", "zone_id": target["zone_id"], "pos": target["pos"], "text": str(dmg), "kind": "dot"})
				if int(target["hp"]) <= 0:
					if is_player:
						_kill_player(target, sid.capitalize())
					else:
						_kill_monster(target, {"peer_id": -1, "name": "Affliction"})
					return
		if float(sts[sid]["dur"]) <= 0.0:
			sts.erase(sid)


func build_zone_snapshot(zone_id: String, viewer_peer_id: int) -> Dictionary:
	var p_arr: Array = []
	for pid in players.keys():
		var ps: Dictionary = players[pid]
		if str(ps["zone_id"]) != zone_id:
			continue
		var core: Player = ps["core"]
		p_arr.append({
			"id": pid,
			"name": ps["name"],
			"class_id": ps["class_id"],
			"pos": [ps["pos"].x, ps["pos"].y],
			"facing": ps["facing"],
			"hp": ps["hp"],
			"max_hp": ps["max_hp"],
			"mana": int(ps["mana"]),
			"max_mana": int(ps["max_mana"]),
			"level": core.level,
			"alive": ps["alive"],
			"moving": ps["moving"],
			"anim_t": ps["anim_t"],
			"attack_anim": ps["attack_anim"],
			"cast_pct": clampf(1.0 - float(ps["cast_timer"]) / maxf(0.01, float(ps["cast_max"])), 0.0, 1.0) if float(ps["cast_timer"]) > 0.0 else 0.0,
			"statuses": ps["statuses"].keys(),
		})

	for ally in ai_allies:
		if str(ally["zone_id"]) == zone_id and bool(ally["alive"]):
			p_arr.append({
				"id": ally["id"],
				"name": ally["name"] + " [AI]",
				"class_id": ally["class_id"],
				"pos": [ally["pos"].x, ally["pos"].y],
				"facing": ally["facing"],
				"hp": ally["hp"],
				"max_hp": ally["max_hp"],
				"mana": 100,
				"max_mana": 100,
				"level": ally["level"],
				"alive": true,
				"moving": true,
				"anim_t": ally["anim_t"],
				"attack_anim": 0.0,
				"cast_pct": 0.0,
				"statuses": [],
				"is_ai": true,
			})

	var m_arr: Array = []
	for m in monsters.get(zone_id, []):
		if not bool(m["alive"]):
			continue
		m_arr.append({
			"id": m["id"],
			"def_id": m["def_id"],
			"name": m["name"],
			"pos": [m["pos"].x, m["pos"].y],
			"facing": m["facing"],
			"hp": m["hp"],
			"max_hp": m["max_hp"],
			"is_elite": m["is_elite"],
			"is_boss": m["is_boss"],
			"anim_t": m["anim_t"],
			"cast_name": m["cast_name"],
			"cast_pct": clampf(1.0 - float(m["cast_timer"]) / maxf(0.01, float(m["cast_max"])), 0.0, 1.0) if float(m["cast_timer"]) > 0.0 else 0.0,
			"statuses": m["statuses"].keys(),
		})

	var pr_arr: Array = []
	for pr in projectiles:
		if str(pr["zone_id"]) == zone_id:
			pr_arr.append({"pos": [pr["pos"].x, pr["pos"].y], "color": pr["color"]})

	var tg_arr: Array = []
	for tg in telegraphs:
		if str(tg["zone_id"]) == zone_id:
			tg_arr.append({
				"pos": [tg["pos"].x, tg["pos"].y],
				"radius": tg["radius"],
				"pct": clampf(1.0 - float(tg["timer"]) / maxf(0.01, float(tg["max_timer"])), 0.0, 1.0),
				"color": tg["color"],
			})

	var bag_arr: Array = []
	for bag in loot_bags:
		if str(bag["zone_id"]) == zone_id:
			bag_arr.append({"id": bag["id"], "pos": [bag["pos"].x, bag["pos"].y], "has_item": not bag["item"].is_empty()})

	var me_data: Dictionary = {}
	if players.has(viewer_peer_id):
		var me: Dictionary = players[viewer_peer_id]
		var core: Player = me["core"]
		me_data = {
			"zone_id": me["zone_id"],
			"gold": me["gold"],
			"xp": core.xp,
			"xp_to_next": core.xp_to_next,
			"cooldowns": me["cooldowns"].duplicate(),
			"dash_cd": me["dash_cd"],
			"weapon_upgrade": me["weapon_upgrade"],
			"armour_upgrade": me["armour_upgrade"],
			"quests": me["quests"].duplicate(true),
			"player_core": core.to_dict(),
			"stats": core.stats.get_all(),
		}

	return {
		"zone_id": zone_id,
		"players": p_arr,
		"monsters": m_arr,
		"projectiles": pr_arr,
		"telegraphs": tg_arr,
		"loot_bags": bag_arr,
		"me": me_data,
	}


func _emit_event(ev: Dictionary) -> void:
	pending_events.append(ev)
