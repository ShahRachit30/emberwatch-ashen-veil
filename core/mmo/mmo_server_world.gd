class_name MMOServerWorld
extends RefCounted

## Thin coordinator for the authoritative real-time 2D MMORPG simulation.

const TILE_PX := MMOZoneBuilder.TILE_PX

var data: GameData
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var zones: Dictionary = {} # zone_id -> zone_data from MMOZoneBuilder
var players: Dictionary = {} # peer_id (int) -> MMOPlayerState
var ai_allies: Array[MMOAllyState] = []
var monsters: Dictionary = {} # zone_id -> Array[MMOMonsterState]
var projectiles: Array[MMOProjectileState] = []
var telegraphs: Array[MMOTelegraphState] = []
var loot_bags: Array[MMOLootBagState] = []
var pending_events: Array = []
var next_entity_id: int = 1000
var spawn_ai_allies: bool = true
var world_time: float = 0.0
var guard: ServerGuard = ServerGuard.new()
var character_store: CharacterStore = null
var last_hello_error: String = ""
var last_kicked_peers: Array[int] = []
var max_clients_override: int = 0

var _peer_snap_history: Dictionary = {} # peer_id -> Array[Dictionary]
var _peer_snap_seq: Dictionary = {} # peer_id -> int
var _peer_ack_seq: Dictionary = {} # peer_id -> int

var quest_sys: QuestSystem = QuestSystem.new()
var combat_sys: CombatSystem = CombatSystem.new()
var loot_sys: LootSystem = LootSystem.new()
var monster_sys: MonsterAISystem = MonsterAISystem.new()
var ally_sys: AllyAISystem = AllyAISystem.new()
var npc_sys: NpcSystem = NpcSystem.new()
var rift_mgr: RiftManager = RiftManager.new()


func initialize(p_data: GameData, seed_val: int = 4242, with_ai_allies: bool = true) -> void:
	data = p_data
	rng.seed = seed_val
	spawn_ai_allies = with_ai_allies
	next_entity_id = 1000
	world_time = 0.0
	guard.configure(data.mmo_balance)
	zones.clear()
	monsters.clear()
	players.clear()
	ai_allies.clear()
	projectiles.clear()
	telegraphs.clear()
	loot_bags.clear()
	pending_events.clear()
	_peer_snap_history.clear()
	_peer_snap_seq.clear()
	_peer_ack_seq.clear()
	rift_mgr.clear()

	for zdef_v in data.zones_list:
		var zdef: Dictionary = zdef_v
		var zid: String = str(zdef["id"])
		zones[zid] = MMOZoneBuilder.build_zone(zdef)
		var zone_mobs: Array[MMOMonsterState] = []
		monsters[zid] = zone_mobs
		monster_sys.spawn_zone_camps(self, zid, zdef)

	if spawn_ai_allies:
		ally_sys.spawn_initial_allies(self)


func alloc_id() -> int:
	next_entity_id += 1
	return next_entity_id


func enable_character_store(store_dir: String = "") -> void:
	var dir_path: String = store_dir.strip_edges()
	if dir_path.is_empty():
		dir_path = str(data.mmo_balance.get("server", {}).get("character_store_dir", "user://server_characters"))
	character_store = CharacterStore.new()
	character_store.configure(dir_path)


func save_player_by_peer(peer_id: int) -> bool:
	if character_store == null or not players.has(peer_id):
		return false
	var ps: MMOPlayerState = players[peer_id]
	if ps.player_id.is_empty():
		return false
	return character_store.save_player_state(ps)


func save_all_players() -> int:
	if character_store == null:
		return 0
	var count: int = 0
	for pid_v in players.keys():
		if save_player_by_peer(int(pid_v)):
			count += 1
	return count


func emit_event(ev: Dictionary) -> void:
	pending_events.append(ev)
	if character_store != null:
		var etype: String = str(ev.get("type", ""))
		if (etype == "zone_changed" or etype == "rift_ended") and ev.has("peer_id"):
			save_player_by_peer(int(ev["peer_id"]))


func register_player(peer_id: int, p_name: String, class_id: String, saved_dict: Dictionary = {}) -> MMOPlayerState:
	var cid: String = class_id if data.classes.has(class_id) else "warden"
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
	var talents_state: Dictionary = {}
	var unspent_talents_val: int = 0
	var onboarding_state: Dictionary = {"step": 0, "completed": false, "skipped": false}
	var quests_state: Dictionary = {
		"q_rats": {"status": "available", "count": 0},
		"q_chain_ember_1": {"status": "available", "count": 0},
		"q_rift_delver": {"status": "available", "count": 0},
		"q_bounty_hounds": {"status": "available", "count": 0},
	}

	if not saved_dict.is_empty():
		p_obj = Player.from_dict(saved_dict.get("player_core", {}))
		p_obj.id = peer_id
		p_obj.actor_name = p_name if not p_name.strip_edges().is_empty() else p_obj.actor_name
		gold = int(saved_dict.get("gold", 50))
		weapon_upg = int(saved_dict.get("weapon_upgrade", 0))
		armour_upg = int(saved_dict.get("armour_upgrade", 0))
		if saved_dict.get("quests", null) is Dictionary:
			quests_state = (saved_dict["quests"] as Dictionary).duplicate(true)
		if saved_dict.get("talents", null) is Dictionary:
			talents_state = (saved_dict["talents"] as Dictionary).duplicate(true)
		unspent_talents_val = int(saved_dict.get("unspent_talents", 0))
		if saved_dict.get("onboarding", null) is Dictionary:
			onboarding_state = (saved_dict["onboarding"] as Dictionary).duplicate(true)
	else:
		for item_id_v in cls.get("starting_items", []):
			var it := LootGenerator.create_item_by_id(alloc_id(), str(item_id_v), data, "common", true)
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

	var ps := MMOPlayerState.new()
	ps.peer_id = peer_id
	ps.player_name = p_obj.actor_name
	ps.class_id = p_obj.class_id
	ps.core = p_obj
	ps.level = p_obj.level
	ps.zone_id = "emberwatch_hub"
	ps.pos = start_pos
	ps.aim_pos = start_pos + Vector2(32, 0)
	ps.hp = max_hp
	ps.max_hp = max_hp
	ps.gold = gold
	ps.weapon_upgrade = weapon_upg
	ps.armour_upgrade = armour_upg
	ps.quests = quests_state
	ps.talents = talents_state
	ps.unspent_talents = unspent_talents_val
	ps.onboarding = onboarding_state

	StatusSystem.recompute_player_derived(ps)
	ps.hp = ps.max_hp
	players[peer_id] = ps
	emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s (%s) joined Emberwatch: Ashen Veil." % [ps.player_name, ps.class_id.capitalize()]})
	return ps


func unregister_player(peer_id: int) -> void:
	save_player_by_peer(peer_id)
	guard.clear_peer(peer_id)
	_peer_snap_history.erase(peer_id)
	_peer_snap_seq.erase(peer_id)
	_peer_ack_seq.erase(peer_id)
	if players.has(peer_id):
		var ps: MMOPlayerState = players[peer_id]
		var nm: String = ps.player_name
		players.erase(peer_id)
		rift_mgr.cleanup_empty_instances(self)
		emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s left the realm." % nm})


func handle_hello_rpc(
	peer_id: int,
	raw_name: Variant,
	raw_class_id: Variant,
	raw_player_id: Variant = "",
	raw_token: Variant = "",
	peer_ip: String = "",
	client_proto: int = ServerGuard.PROTOCOL_VERSION
) -> bool:
	last_hello_error = ""
	var expected_proto: int = int(data.mmo_balance.get("server", {}).get("protocol_version", ServerGuard.PROTOCOL_VERSION))
	if client_proto != expected_proto:
		last_hello_error = "protocol_mismatch"
		guard.record_violation(peer_id)
		return false
	if not guard.consume_hello_rate(peer_id, peer_ip, world_time):
		last_hello_error = "hello_rate_limited"
		return false
	var max_len: int = int(data.mmo_balance.get("server", {}).get("max_name_length", 16))
	var require_id: bool = character_store != null
	var res: Dictionary = ServerGuard.validate_hello(players, peer_id, raw_name, raw_class_id, data, max_len, raw_player_id, raw_token, require_id)
	if not bool(res.get("ok", false)):
		last_hello_error = str(res.get("reason", "invalid_hello"))
		guard.record_violation(peer_id)
		return false

	var saved_dict: Dictionary = {}
	var clean_pid: String = str(res.get("player_id", ""))
	if character_store != null:
		var auth_res: Dictionary = character_store.authenticate_or_create(clean_pid, str(res.get("token", "")))
		if not bool(auth_res.get("ok", false)):
			last_hello_error = str(auth_res.get("reason", "auth_failed"))
			guard.record_violation(peer_id)
			return false
		saved_dict = (auth_res.get("character", {}) as Dictionary).duplicate(true)

	# Kick active older session using the same verified player_id so reconnect preserves latest state
	if not clean_pid.is_empty():
		var duplicate_pids: Array[int] = []
		for existing_v in players.keys():
			var existing_pid: int = int(existing_v)
			if existing_pid == peer_id:
				continue
			var eps: MMOPlayerState = players[existing_pid]
			if eps.player_id == clean_pid:
				duplicate_pids.append(existing_pid)
		for old_pid in duplicate_pids:
			save_player_by_peer(old_pid)
			unregister_player(old_pid)
			last_kicked_peers.append(old_pid)
		if not duplicate_pids.is_empty() and character_store != null:
			var fresh_rec: Dictionary = character_store.load_record(clean_pid)
			if not fresh_rec.is_empty():
				saved_dict = (fresh_rec.get("character", {}) as Dictionary).duplicate(true)

	var cap: int = maxi(1, max_clients_override if max_clients_override > 0 else int(data.mmo_balance.get("server", {}).get("max_clients", 16)))
	if not players.has(peer_id) and players.size() >= cap:
		last_hello_error = "server_full"
		return false

	var ps: MMOPlayerState = register_player(peer_id, str(res["name"]), str(res["class_id"]), saved_dict)
	ps.player_id = clean_pid
	if character_store != null and not clean_pid.is_empty():
		character_store.save_player_state(ps)
	return true


func record_peer_ack(peer_id: int, ack_seq: int) -> void:
	if ack_seq > int(_peer_ack_seq.get(peer_id, 0)):
		_peer_ack_seq[peer_id] = ack_seq


func handle_input_rpc(
	peer_id: int,
	move_vec: Variant,
	aim_pos: Variant,
	cast_slot: Variant,
	dash_pressed: Variant,
	interact_pressed: Variant,
	potion_pressed: Variant,
	input_seq: int = 0,
	ack_snap_seq: int = -1
) -> bool:
	if ack_snap_seq > 0:
		record_peer_ack(peer_id, ack_snap_seq)
	if not guard.consume_rate(peer_id, "input", world_time):
		return false
	if not players.has(peer_id):
		guard.record_violation(peer_id)
		return false
	if not (dash_pressed is bool) or not (interact_pressed is bool) or not (potion_pressed is bool):
		guard.record_violation(peer_id)
		return false
	var ps: MMOPlayerState = players[peer_id]
	var max_aim: float = float(data.mmo_balance.get("server", {}).get("max_aim_distance_px", 420.0))
	var vres: Dictionary = ServerGuard.validate_input(move_vec, aim_pos, cast_slot, ps.pos, max_aim)
	if not bool(vres.get("ok", false)):
		guard.record_violation(peer_id)
		return false
	if input_seq > ps.last_acked_input_seq:
		ps.last_acked_input_seq = input_seq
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
	var bounded: String = (raw_text as String).substr(0, max_chat * 2).strip_edges()
	var clean: String = ""
	for i in range(bounded.length()):
		var c: int = bounded.unicode_at(i)
		if c >= 32 and c != 127:
			clean += char(c)
		if clean.length() >= max_chat:
			break
	return clean.strip_edges()


func apply_player_input(peer_id: int, move_vec: Vector2, aim_pos: Vector2, cast_slot: int, dash_pressed: bool, interact_pressed: bool, potion_pressed: bool) -> void:
	if not players.has(peer_id):
		return
	var ps: MMOPlayerState = players[peer_id]
	if not ps.alive:
		return

	ps.move_vec = move_vec.limit_length(1.0)
	ps.aim_pos = aim_pos
	if absf(aim_pos.x - ps.pos.x) > 4.0:
		ps.facing = 1 if aim_pos.x >= ps.pos.x else -1
	elif absf(move_vec.x) > 0.1:
		ps.facing = 1 if move_vec.x > 0 else -1

	if dash_pressed and ps.dash_cd <= 0.0 and ps.cast_timer <= 0.0:
		combat_sys.perform_dash(self, ps)
	if potion_pressed:
		combat_sys.use_healing_potion(self, ps)
	if interact_pressed:
		loot_sys.handle_interact(self, ps)
	if cast_slot >= 0 and cast_slot <= 4 and ps.cast_timer <= 0.0:
		combat_sys.try_start_skill(self, ps, cast_slot, aim_pos)


func handle_inventory_action(peer_id: int, act: Variant, check_rate: bool = false) -> bool:
	return loot_sys.handle_inventory_action(self, peer_id, act, check_rate)


func handle_npc_action(peer_id: int, act: Variant, enforce_distance: bool = true, check_rate: bool = false) -> bool:
	return npc_sys.handle_npc_action(self, peer_id, act, enforce_distance, check_rate)


func step(delta: float) -> Array:
	world_time += delta

	_step_players(delta)
	ally_sys.step_allies(self, delta)
	monster_sys.step_monsters(self, delta)
	combat_sys.step_projectiles(self, delta)
	combat_sys.step_telegraphs(self, delta)
	loot_sys.step_loot_bags(self, delta)
	rift_mgr.cleanup_empty_instances(self)

	var out: Array = pending_events.duplicate(true)
	pending_events.clear()
	return out


func _step_players(delta: float) -> void:
	for pid_v in players.keys():
		var ps: MMOPlayerState = players[int(pid_v)]
		if not ps.alive:
			ps.respawn_timer -= delta
			if ps.respawn_timer <= 0.0:
				combat_sys.respawn_player_at_hub(self, ps)
			continue

		ps.attack_anim = maxf(0.0, ps.attack_anim - delta)
		ps.invuln_timer = maxf(0.0, ps.invuln_timer - delta)
		ps.dash_cd = maxf(0.0, ps.dash_cd - delta)
		for i in range(ps.cooldowns.size()):
			ps.cooldowns[i] = maxf(0.0, ps.cooldowns[i] - delta)

		var buff_changed := false
		for bkey in ps.buffs.keys():
			var b: Dictionary = ps.buffs[bkey]
			b["dur"] = float(b["dur"]) - delta
			if float(b["dur"]) <= 0.0:
				ps.buffs.erase(bkey)
				buff_changed = true
		if buff_changed:
			StatusSystem.recompute_player_derived(ps)

		var zid: String = ps.zone_id
		if not zones.has(zid):
			continue
		var zdef: Dictionary = zones[zid]["def"]
		var in_hub: bool = bool(zdef.get("safe_zone", false))
		var pcfg: Dictionary = data.mmo_balance.get("player", {})
		var hp_regen: float = float(pcfg.get("hub_hp_regen_per_sec", 14.0)) if in_hub else float(pcfg.get("wild_hp_regen_per_sec", 0.6))
		var mp_regen: float = float(pcfg.get("hub_mana_regen_per_sec", 18.0)) if in_hub else float(pcfg.get("wild_mana_regen_per_sec", 7.5))
		if int(world_time * 10.0) != int((world_time - delta) * 10.0) and rng.randf() < hp_regen * 0.1:
			ps.hp = mini(ps.max_hp, ps.hp + 1)
		if in_hub:
			ps.hp = mini(ps.max_hp, int(round(float(ps.hp) + hp_regen * delta)))
		ps.mana = minf(ps.max_mana, ps.mana + mp_regen * delta)

		StatusSystem.tick_player_statuses(ps, delta, self)
		if not ps.alive:
			continue
		zid = ps.zone_id
		if not zones.has(zid):
			continue

		if ps.cast_timer > 0.0:
			ps.cast_timer -= delta
			if ps.cast_timer <= 0.0:
				var s_idx: int = ps.cast_skill_idx
				ps.cast_skill_idx = -1
				combat_sys.execute_player_skill(self, ps, s_idx, ps.cast_aim)
		else:
			if ps.move_vec.length_squared() > 0.01 and not StatusSystem.has_status(ps.statuses, "stun"):
				var spd: float = clampf(float(ps.core.get_speed()) * 1.15, 70.0, 195.0)
				if StatusSystem.has_status(ps.statuses, "slow"):
					spd *= 0.65
				zid = ps.zone_id
				if not zones.has(zid):
					continue
				var zdata: Dictionary = zones[zid]
				var cur: Vector2 = ps.pos
				var step_v: Vector2 = ps.move_vec * spd * delta
				var try_x := Vector2(cur.x + step_v.x, cur.y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_x, 7.0):
					cur = try_x
				var try_y := Vector2(cur.x, cur.y + step_v.y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_y, 7.0):
					cur = try_y
				ps.pos = cur
				ps.moving = true
				ps.anim_t += delta * 8.0
			else:
				ps.moving = false
				ps.anim_t += delta * 2.0


func build_full_snapshot(zone_id: String, viewer_peer_id: int) -> Dictionary:
	var seq: int = int(_peer_snap_seq.get(viewer_peer_id, 0)) + 1
	_peer_snap_seq[viewer_peer_id] = seq
	var full: Dictionary = build_zone_snapshot(zone_id, viewer_peer_id, true)
	full["full"] = 1
	full["q"] = seq
	full["t"] = int(round(world_time * 1000.0))
	if zone_id.begins_with("rift_") and zones.has(zone_id):
		full["zone_data"] = zones[zone_id]
	_push_peer_history(viewer_peer_id, full)
	return full


func build_delta_snapshot(viewer_peer_id: int) -> Dictionary:
	if not players.has(viewer_peer_id):
		return {}
	var me_ps: MMOPlayerState = players[viewer_peer_id]
	var zid: String = me_ps.zone_id
	var hist: Array = _peer_snap_history.get(viewer_peer_id, [])
	if hist.is_empty():
		return build_full_snapshot(zid, viewer_peer_id)

	var ack_seq: int = int(_peer_ack_seq.get(viewer_peer_id, 0))
	var base_snap: Dictionary = {}
	if ack_seq > 0:
		for h_v in hist:
			var h: Dictionary = h_v
			if int(h.get("q", 0)) == ack_seq and str(h.get("zone_id", "")) == zid:
				base_snap = h
				break
	if base_snap.is_empty():
		var last_h: Dictionary = hist[hist.size() - 1]
		if str(last_h.get("zone_id", "")) == zid and ack_seq <= 0:
			base_snap = last_h
	if base_snap.is_empty():
		return build_full_snapshot(zid, viewer_peer_id)

	var seq: int = int(_peer_snap_seq.get(viewer_peer_id, 0)) + 1
	_peer_snap_seq[viewer_peer_id] = seq
	var curr_full: Dictionary = build_zone_snapshot(zid, viewer_peer_id, true)
	curr_full["full"] = 1
	curr_full["q"] = seq
	curr_full["t"] = int(round(world_time * 1000.0))
	_push_peer_history(viewer_peer_id, curr_full)

	return SnapshotCodec.compute_delta(base_snap, curr_full, seq, int(base_snap.get("q", 0)))


func _push_peer_history(peer_id: int, full_snap: Dictionary) -> void:
	if not _peer_snap_history.has(peer_id):
		_peer_snap_history[peer_id] = []
	var hist: Array = _peer_snap_history[peer_id]
	hist.append(full_snap)
	var limit: int = maxi(4, int(data.mmo_balance.get("network", {}).get("server_history_size", 16)))
	while hist.size() > limit:
		hist.pop_front()


func build_zone_snapshot(zone_id: String, viewer_peer_id: int, apply_interest: bool = true) -> Dictionary:
	var net_cfg: Dictionary = data.mmo_balance.get("network", {})
	var interest_r: float = float(net_cfg.get("interest_radius_px", 460.0))
	var boss_r: float = float(net_cfg.get("boss_interest_radius_px", 900.0))
	var use_interest: bool = apply_interest and players.has(viewer_peer_id)
	var viewer_pos: Vector2 = (players[viewer_peer_id] as MMOPlayerState).pos if use_interest else Vector2.ZERO

	var p_arr: Array = []
	for pid_v in players.keys():
		var pid: int = int(pid_v)
		var ps: MMOPlayerState = players[pid]
		if ps.zone_id == zone_id:
			if not use_interest or pid == viewer_peer_id or ps.pos.distance_to(viewer_pos) <= interest_r:
				p_arr.append(ps.to_snapshot())

	for ally in ai_allies:
		if ally.zone_id == zone_id and ally.alive:
			if not use_interest or ally.pos.distance_to(viewer_pos) <= interest_r:
				p_arr.append(ally.to_snapshot())

	var m_arr: Array = []
	for m_v in monsters.get(zone_id, []):
		var m: MMOMonsterState = m_v
		if m.alive:
			var max_d: float = boss_r if m.is_boss else interest_r
			if not use_interest or m.pos.distance_to(viewer_pos) <= max_d:
				m_arr.append(m.to_snapshot())

	var pr_arr: Array = []
	for pr in projectiles:
		if pr.zone_id == zone_id:
			if not use_interest or pr.pos.distance_to(viewer_pos) <= interest_r:
				pr_arr.append(pr.to_snapshot())

	var tg_arr: Array = []
	for tg in telegraphs:
		if tg.zone_id == zone_id:
			if not use_interest or tg.pos.distance_to(viewer_pos) <= interest_r + tg.radius:
				tg_arr.append(tg.to_snapshot())

	var bag_arr: Array = []
	for bag in loot_bags:
		if bag.zone_id == zone_id:
			if not use_interest or bag.pos.distance_to(viewer_pos) <= interest_r:
				bag_arr.append(bag.to_snapshot())

	var me_data: Dictionary = {}
	if players.has(viewer_peer_id):
		var me: MMOPlayerState = players[viewer_peer_id]
		var inst: RiftManager.RiftInstance = rift_mgr.get_instance_for_player(me)
		if inst != null and not inst.finished_ended:
			var cur_fl := 1
			for fl_v in inst.floor_zones.keys():
				if str(inst.floor_zones[fl_v]) == me.zone_id:
					cur_fl = int(fl_v)
					break
			me.rift_summary = {
				"active": true,
				"seed": inst.seed,
				"daily": inst.is_daily,
				"floor": cur_fl,
				"floor_count": inst.floor_count,
				"revives_left": inst.revives_left,
			}
		else:
			me.rift_summary = {}
		me_data = me.to_me_dict()

	return {
		"zone_id": zone_id,
		"players": p_arr,
		"monsters": m_arr,
		"projectiles": pr_arr,
		"telegraphs": tg_arr,
		"loot_bags": bag_arr,
		"me": me_data,
	}
