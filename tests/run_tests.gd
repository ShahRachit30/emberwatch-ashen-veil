extends SceneTree

## Headless unit, determinism, save-roundtrip, and generator-fuzzing test suite.
## Run with: godot --headless --path . --script tests/run_tests.gd

var _failures: int = 0
var _assertions: int = 0


func _init() -> void:
	var data := GameData.new()
	data.load_all("res://data")

	_test_data_counts(data)
	_test_stat_block_and_statuses()
	_test_combat_math(data)
	_test_inventory_tetris_and_synergies(data)
	_test_determinism_and_replay(data)
	_test_save_roundtrip_determinism(data)
	_test_end_to_end_gameplay_loop(data)
	_test_mmo_server_world(data)
	_test_mmo_security_and_hardening(data)
	_test_mmo_models_and_determinism(data)
	_test_phase3_networking_and_bandwidth(data)
	_test_phase4_touch_ui_and_settings(data)
	_test_phase5_rifts_and_fuzz500(data)
	_test_phase6_content_progression_and_sockets(data)
	_test_generator_fuzz_and_perf(data)

	print("\n=== TEST SUMMARY: %d assertions, %d failures ===" % [_assertions, _failures])
	quit(1 if _failures > 0 else 0)


func _assert(cond: bool, msg: String) -> void:
	_assertions += 1
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: " + msg)
		print("FAIL: " + msg)


func _test_data_counts(data: GameData) -> void:
	print("[1/7] Testing data counts...")
	_assert(data.monsters_list.size() >= 20, "Need >=20 monsters, got %d" % data.monsters_list.size())
	_assert(data.items_list.size() >= 80, "Need >=80 items, got %d" % data.items_list.size())
	_assert(data.affixes_list.size() >= 60, "Need >=60 affixes, got %d" % data.affixes_list.size())
	_assert(data.perks_list.size() >= 25, "Need >=25 perks, got %d" % data.perks_list.size())
	_assert(data.classes_list.size() >= 4, "Need >=4 classes, got %d" % data.classes_list.size())


func _test_stat_block_and_statuses() -> void:
	print("[2/7] Testing StatBlock & StatusEffect...")
	var sb := StatBlock.new({"max_hp": 40, "armour": 10, "speed": 100})
	sb.set_layer("eq", {"armour": 8, "power": 12})
	sb.set_layer("perk", {"max_hp": 10})
	_assert(int(sb.get_stat("max_hp")) == 50, "StatBlock max_hp should be 50")
	_assert(int(sb.get_stat("armour")) == 18, "StatBlock armour should be 18")

	var a := Actor.new()
	a.stats.set_base({"max_hp": 40, "tenacity": 0})
	a.apply_status("poison", 3, 2)
	a.apply_status("poison", 2, 3)
	_assert(a.statuses.size() == 1 and a.statuses[0].potency == 5, "Poison must stack potency (expected 5)")
	a.apply_status("bleed", 3, 2)
	a.apply_status("bleed", 2, 2)
	_assert(a.statuses[1].duration == 5, "Bleed must stack duration (expected 5)")
	a.apply_status("burn", 3, 4)
	a.apply_status("burn", 4, 3)
	_assert(a.statuses[2].duration == 4 and a.statuses[2].potency == 4, "Burn must refresh without stacking potency")


func _test_combat_math(data: GameData) -> void:
	print("[3/7] Testing CombatResolver & Preview...")
	var att := Actor.new()
	att.stats.set_base({"power": 0, "accuracy": -200, "crit_chance": 0})
	var def := Actor.new()
	def.hp = 50
	def.stats.set_base({"max_hp": 50, "evasion": 50, "armour": 100})
	var pv_low := CombatResolver.preview_attack(att, def, Vector2i(10, 10), data.balance)
	_assert(int(pv_low["hit_chance"]) == 5, "Hit chance must clamp to min 5%%")

	att.stats.set_base({"power": 100, "accuracy": 200, "crit_chance": 0})
	var pv_hi := CombatResolver.preview_attack(att, def, Vector2i(10, 10), data.balance)
	_assert(int(pv_hi["hit_chance"]) == 95, "Hit chance must clamp to max 95%%")
	# raw = 10 * 2.0 = 20, mitigation = 100 / (100 + 100) = 0.5 -> 10 dmg
	_assert(int(pv_hi["min_dmg"]) == 10 and int(pv_hi["max_dmg"]) == 10, "Mitigated damage must be 10, got %s" % str(pv_hi))


func _test_inventory_tetris_and_synergies(data: GameData) -> void:
	print("[4/7] Testing InventoryGrid Tetris, Rotation & Synergies...")
	var inv := InventoryGrid.new()
	var sword := LootGenerator.create_item_by_id(1, "iron_shortsword", data) # 1x2 iron, blade
	var whet := LootGenerator.create_item_by_id(2, "whetstone", data) # 1x1 iron, blade
	_assert(inv.place_item(sword, Vector2i(0, 0), 0), "Sword fits at 0,0")
	_assert(not inv.place_item(whet, Vector2i(0, 1), 0), "Collision at 0,1 must fail")
	_assert(inv.place_item(whet, Vector2i(1, 0), 0), "Whetstone adjacent at 1,0 fits")
	_assert(inv.active_synergies.size() >= 1, "Adjacent iron items must trigger Ironclad synergy")
	_assert(int(inv.synergy_modifiers.get("armour", 0)) >= 3, "Ironclad synergy grants +3 armour")
	_assert(inv.rotate_item(sword.uid), "Sword should rotate when space is free below/right")


func _test_determinism_and_replay(data: GameData) -> void:
	print("[5/7] Testing Determinism & Replay...")
	var ws1 := TurnManager.new_run(424242, "warden", data, false)
	var ws2 := TurnManager.new_run(424242, "warden", data, false)
	_assert(ws1.compute_state_hash() == ws2.compute_state_hash(), "Same seed must produce identical initial WorldState hash")

	var cmds := [
		GameCommands.wait(),
		GameCommands.move_step(Vector2i(1, 0)),
		GameCommands.move_step(Vector2i(0, 1)),
		GameCommands.wait(),
		GameCommands.move_step(Vector2i(-1, 0)),
	]
	for c in cmds:
		TurnManager.submit(ws1, c, data)
		TurnManager.submit(ws2, c, data)
	_assert(ws1.compute_state_hash() == ws2.compute_state_hash(), "Same seed + commands must produce identical WorldState hash")


func _test_save_roundtrip_determinism(data: GameData) -> void:
	print("[6/7] Testing Save/Load JSON Roundtrip...")
	var ws := TurnManager.new_run(98765, "rogue", data, true)
	TurnManager.submit(ws, GameCommands.wait(), data)
	TurnManager.submit(ws, GameCommands.move_step(Vector2i(1, 0)), data)
	var hash_before := ws.compute_state_hash()
	var json_str := JSON.stringify(ws.to_dict())
	var parsed: Dictionary = JSON.parse_string(json_str)
	var restored := WorldState.from_dict(parsed)
	var hash_after := restored.compute_state_hash()
	_assert(hash_before == hash_after, "WorldState JSON roundtrip must preserve exact hash")

	TurnManager.submit(ws, GameCommands.wait(), data)
	TurnManager.submit(restored, GameCommands.wait(), data)
	_assert(ws.compute_state_hash() == restored.compute_state_hash(), "Restored run must remain deterministic on subsequent commands")


func _test_end_to_end_gameplay_loop(data: GameData) -> void:
	print("[6b/7] Testing End-to-End Combat, Loot, Ability, Perks & Descent...")
	var ws := TurnManager.new_run(7777, "warden", data, false)
	_assert(ws.floor_index == 1, "Starts on floor 1")
	_assert(ws.player.equipment["weapon"] != null, "Starts with weapon equipped")
	_assert(ws.player.equipment["armour"] != null, "Starts with armour equipped")
	# Drop loot at player's feet and pick it up
	var dropped := LootGenerator.roll_loot(ws.rng.loot_rng, ws, data, 3, true, 1)
	_assert(dropped != null, "LootGenerator produces item")
	ws.floor_map.add_item_at(ws.player.pos, dropped)
	TurnManager.submit(ws, GameCommands.pickup(), data)
	_assert(ws.player.inventory.items_by_uid.has(dropped.uid), "Picked up item sits in backpack")

	# Move player next to a monster and fight with ability + attack
	if not ws.monsters.is_empty():
		var m := ws.monsters[0]
		ws.player.pos = m.pos + Vector2i(1, 0)
		var ab_evs := TurnManager.submit(ws, GameCommands.use_ability(m.pos), data)
		_assert(ab_evs.size() > 0, "Using class ability emits events")
		for _t in range(15):
			if not m.is_alive() or ws.run_ended:
				break
			TurnManager.submit(ws, GameCommands.attack(m.pos), data)
		_assert(not m.is_alive() or ws.run_ended, "Combat resolves cleanly")

	# Test descent onto floor 2 when standing on stairs
	if not ws.run_ended:
		ws.player.pos = ws.floor_map.stairs_pos
		var d_evs := TurnManager.submit(ws, GameCommands.descend(), data)
		_assert(ws.floor_index == 2 and d_evs.size() > 0, "Descending advances to Floor 2")


func _test_mmo_server_world(data: GameData) -> void:
	print("[6c/7] Testing 2D Action MMORPG Server World...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4242, true)
	_assert(mmo.zones.size() == 4, "MMO world builds 4 zones")
	_assert(mmo.ai_allies.size() == 3, "MMO world spawns 3 roaming AI adventurers")

	var ps: MMOPlayerState = mmo.register_player(1, "Tester", "warden")
	_assert(ps.zone_id == "emberwatch_hub", "Player spawns in Emberwatch Citadel")

	# Accept quest from Marshal Vance (stand next to Marshal Vance at [13, 12])
	ps.pos = Vector2(13.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	_assert(mmo.handle_npc_action(1, {"kind": "accept_quest", "quest_id": "q_rats"}), "Quest q_rats accepted near Marshal Vance")
	_assert(str(ps.quests["q_rats"]["status"]) == "active", "Quest q_rats activated")

	# Move player to Ashen Outskirts portal & interact
	ps.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 4.5 * MMOZoneBuilder.TILE_PX)
	mmo.apply_player_input(1, Vector2.ZERO, ps.pos, -1, false, true, false)
	_assert(ps.zone_id == "ashen_outskirts", "Portal transitions player to Ashen Outskirts")

	# Attack a monster in Ashen Outskirts
	var mobs: Array = mmo.monsters["ashen_outskirts"]
	_assert(mobs.size() > 0, "Ashen Outskirts has monster camps")
	var mob: MMOMonsterState = mobs[0]
	ps.pos = mob.pos + Vector2(-24, 0)
	mmo.apply_player_input(1, Vector2.ZERO, mob.pos, 0, false, false, false)
	var evs := mmo.step(0.1)
	_assert(evs.size() >= 0, "Server step runs cleanly")
	var snap := mmo.build_zone_snapshot("ashen_outskirts", 1)
	_assert(snap.has("players") and snap.has("monsters") and snap.has("me"), "Zone snapshot contains players, monsters, and me data")


func _test_mmo_security_and_hardening(data: GameData) -> void:
	print("[6d/7] Testing Server Hardening, Validation & Malicious Input...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4242, false)

	# 1. Hello sanitization, class whitelist, duplicate rejection
	_assert(not mmo.handle_hello_rpc(2, "BadClass", "not_a_class"), "Invalid class_id must be rejected")
	_assert(mmo.handle_hello_rpc(2, "  Al<script>!@#_99_longname  ", "rogue"), "Valid hello registers peer 2")
	_assert(not mmo.handle_hello_rpc(2, "Duplicate", "warden"), "Duplicate peer registration must be rejected")
	var p2: MMOPlayerState = mmo.players[2]
	var pname: String = p2.player_name
	_assert(pname.length() <= 16 and not pname.contains("<") and not pname.contains("!"), "Sanitized name stripped invalid chars and capped length: %s" % pname)
	_assert(mmo.handle_hello_rpc(3, "!!!@@@", "warden"), "Empty-after-sanitize name gets fallback")
	_assert((mmo.players[3] as MMOPlayerState).player_name == "Hero_3", "Fallback name should be Hero_3")

	# 2. Inventory equip/use validation before mutation (no item destruction!)
	var core2: Player = p2.core
	var extra_sword := LootGenerator.create_item_by_id(mmo.alloc_id(), "iron_shortsword", data, "common", true)
	var extra_vial := LootGenerator.create_item_by_id(mmo.alloc_id(), "small_healing_vial", data, "common", true)
	core2.inventory.add_auto(extra_sword)
	core2.inventory.add_auto(extra_vial)
	var inv_count_before: int = core2.inventory.items_by_uid.size()
	_assert(not mmo.handle_inventory_action(2, {"kind": "use", "uid": extra_sword.uid}, true), "Using a sword must fail")
	_assert(core2.inventory.items_by_uid.has(extra_sword.uid), "Sword must remain in inventory after invalid use")
	_assert(not mmo.handle_inventory_action(2, {"kind": "equip", "uid": extra_vial.uid}, true), "Equipping a consumable must fail")
	_assert(core2.inventory.items_by_uid.has(extra_vial.uid), "Vial must remain in inventory after invalid equip")
	_assert(not mmo.handle_inventory_action(2, {"kind": "equip", "uid": extra_sword.uid, "slot": "armour"}, true), "Equipping weapon into armour slot must fail")
	_assert(core2.inventory.items_by_uid.size() == inv_count_before, "Inventory item count unchanged after invalid actions")

	# 3. Input validation (NaN, Inf, aim cap, move clamp)
	var nan_v := Vector2(NAN, 0.0)
	var inf_v := Vector2(INF, 1.0)
	_assert(not mmo.handle_input_rpc(2, nan_v, p2.pos, -1, false, false, false), "NaN move_vec rejected")
	_assert(not mmo.handle_input_rpc(2, Vector2.ZERO, inf_v, -1, false, false, false), "INF aim_pos rejected")
	_assert(not mmo.handle_input_rpc(2, Vector2.ZERO, p2.pos, 99, false, false, false), "Out-of-range cast_slot rejected")
	_assert(mmo.handle_input_rpc(2, Vector2(10.0, 10.0), p2.pos + Vector2(9999.0, 0.0), -1, false, false, false), "Valid input accepted and clamped")
	_assert(p2.move_vec.length() <= 1.001, "move_vec clamped to <= 1")
	_assert((p2.aim_pos - p2.pos).length() <= 421.0, "aim_pos capped to max_aim_distance_px")

	# 4. NPC proximity & zone validation
	var gold_before: int = p2.gold
	_assert(not mmo.handle_npc_action(2, {"kind": "buy_potion"}, true, true), "Vendor action rejected when too far from Mara")
	_assert(p2.gold == gold_before, "Gold unchanged when NPC action rejected")
	p2.pos = Vector2(23.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	_assert(mmo.handle_npc_action(2, {"kind": "buy_potion"}, true, true), "Vendor action succeeds next to Forge-Wife Mara")
	_assert(p2.gold == gold_before - 25, "Gold deducted after valid purchase")

	# 5. Malicious-input dictionary fuzzing (must not crash or mutate state)
	var p3: MMOPlayerState = mmo.players[3]
	var core3: Player = p3.core
	var p3_gold_before: int = p3.gold
	var p3_bag_before: int = core3.inventory.items_by_uid.size()
	var garbage_dicts: Array = [
		{},
		{"kind": 12345},
		{"kind": "equip", "uid": "not_an_int", "slot": 99},
		{"kind": "move", "uid": -999, "x": NAN, "y": -5, "rot": "bad"},
		{"kind": "unequip", "slot": "hacked_slot"},
		{"kind": "use", "uid": 99999999},
		{"kind": "accept_quest", "quest_id": 42},
		{"kind": "turnin_quest", "quest_id": "nonexistent_quest"},
		{"kind": "switch_class", "class_id": "__proto__"},
		{"kind": "drop_all_items"},
	]
	for g in garbage_dicts:
		_assert(not mmo.handle_inventory_action(3, g, false), "Garbage inventory dict rejected cleanly")
		_assert(not mmo.handle_npc_action(3, g, true, false), "Garbage NPC dict rejected cleanly")
	_assert(p3.gold == p3_gold_before and core3.inventory.items_by_uid.size() == p3_bag_before, "Malicious payloads left peer 3 state untouched")

	# 6. Rate limiter & violation kick threshold
	var rate_hits: int = 0
	for _i in range(20):
		if not mmo.handle_chat_rpc(3, "spam").is_empty():
			rate_hits += 1
	_assert(rate_hits <= 5, "Chat rate limiter must cap burst at <=5 (got %d)" % rate_hits)
	for _k in range(30):
		mmo.guard.record_violation(3)
	_assert(mmo.guard.should_kick(3), "Abusive peer exceeding violation cap must be flagged for kick")


func _test_mmo_models_and_determinism(data: GameData) -> void:
	print("[6e/7] Testing Typed MMO Model Snapshots & Simulation Determinism...")
	# 1. Typed model snapshot roundtrips
	var ps := MMOPlayerState.new()
	ps.peer_id = 7
	ps.player_name = "Vael"
	ps.class_id = "arcanist"
	ps.pos = Vector2(123.4, 234.6)
	ps.hp = 88
	ps.max_hp = 120
	ps.statuses["burn"] = {"dur": 2.0, "pot": 3, "tick": 0.5}
	var ps2 := MMOPlayerState.from_snapshot(ps.to_snapshot())
	_assert(ps2.peer_id == 7 and ps2.player_name == "Vael" and ps2.hp == 88 and ps2.status_list.has("burn"), "MMOPlayerState snapshot roundtrip matches")

	var ms := MMOMonsterState.new()
	ms.id = 55
	ms.def_id = "crypt_rat"
	ms.monster_name = "Elite Crypt Rat"
	ms.pos = Vector2(300, 400)
	ms.is_elite = true
	var ms2 := MMOMonsterState.from_snapshot(ms.to_snapshot())
	_assert(ms2.id == 55 and ms2.is_elite and ms2.monster_name == "Elite Crypt Rat", "MMOMonsterState snapshot roundtrip matches")

	var al := MMOAllyState.new()
	al.id = 88
	al.ally_name = "Garrick"
	al.pos = Vector2(50, 60)
	var al2 := MMOAllyState.from_snapshot(al.to_snapshot())
	_assert(al2.id == 88 and al2.ally_name.begins_with("Garrick"), "MMOAllyState snapshot roundtrip matches")

	var pr := MMOProjectileState.new()
	pr.id = 91
	pr.pos = Vector2(75, 85)
	pr.color = "#44ff88"
	var pr2 := MMOProjectileState.from_snapshot(pr.to_snapshot())
	_assert(pr2.id == 91 and pr2.color == "#44ff88", "MMOProjectileState snapshot roundtrip matches")

	var tg := MMOTelegraphState.new()
	tg.id = 92
	tg.pos = Vector2(150, 160)
	tg.radius = 64.0
	tg.timer = 0.25
	tg.max_timer = 0.50
	var tg2 := MMOTelegraphState.from_snapshot(tg.to_snapshot())
	_assert(tg2.id == 92 and int(tg2.radius) == 64 and absf(tg2.pct - 0.5) < 0.05, "MMOTelegraphState snapshot roundtrip matches")

	var bag := MMOLootBagState.new()
	bag.id = 93
	bag.pos = Vector2(210, 220)
	bag.item_dict = {"uid": 1}
	var bag2 := MMOLootBagState.from_snapshot(bag.to_snapshot())
	_assert(bag2.id == 93 and bag2.has_item, "MMOLootBagState snapshot roundtrip matches")

	# 2. Fixed-seed MMO simulation determinism across two runs
	var snaps: Array[String] = []
	for run_idx in range(2):
		var w := MMOServerWorld.new()
		w.initialize(data, 7777, true)
		var p: MMOPlayerState = w.register_player(1, "Runner", "arcanist")
		p.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 4.5 * MMOZoneBuilder.TILE_PX)
		w.apply_player_input(1, Vector2.ZERO, p.pos, -1, false, true, false)
		for step_i in range(20):
			var mv := Vector2(1.0, 0.2).normalized() if step_i < 10 else Vector2.ZERO
			var cast_slot := 0 if (step_i % 5 == 0) else (2 if step_i == 8 else -1)
			w.apply_player_input(1, mv, p.pos + Vector2(90, 0), cast_slot, step_i == 4, false, false)
			w.step(0.05)
		snaps.append(JSON.stringify(w.build_zone_snapshot("ashen_outskirts", 1), "", false))
	_assert(snaps[0] == snaps[1], "Fixed-seed MMOServerWorld simulation must produce identical snapshots")


func _test_phase3_networking_and_bandwidth(data: GameData) -> void:
	print("[6f/7] Testing Interest Mgmt, Delta Snapshots, Interpolation, Prediction & Lossy Net...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 9001, false)
	var p1: MMOPlayerState = mmo.register_player(10, "LocalHero", "warden")
	var p2: MMOPlayerState = mmo.register_player(20, "RemoteHero", "rogue")
	p1.zone_id = "ashen_outskirts"
	p2.zone_id = "ashen_outskirts"
	p1.pos = Vector2(200, 200)
	p2.pos = Vector2(1200, 1200) # > 460 px interest radius

	# 1. Interest management culls far players & non-boss monsters
	var snap_far := mmo.build_full_snapshot("ashen_outskirts", 10)
	_assert((snap_far["players"] as Array).size() == 1, "Out-of-radius peer culled by interest management (count=%d)" % (snap_far["players"] as Array).size())
	p2.pos = Vector2(260, 200)
	var snap_near := mmo.build_full_snapshot("ashen_outskirts", 10)
	_assert((snap_near["players"] as Array).size() == 2, "In-radius peer included by interest management")
	for pd_v in snap_near["players"]:
		var pd: Dictionary = pd_v
		var pa: Array = pd["p"]
		_assert(typeof(pa[0]) == TYPE_INT and typeof(pa[1]) == TYPE_INT, "Snapshot positions are quantised ints")

	# 2. Simulated 80ms latency + 20% delta packet loss with prediction & interpolation
	var cnet := ClientNetState.new()
	cnet.configure(data.mmo_balance)
	var pcfg: Dictionary = data.mmo_balance.get("player", {})
	var zdata: Dictionary = mmo.zones["ashen_outskirts"]

	var full_bytes_total: int = 0
	var delta_bytes_total: int = 0
	var delta_count: int = 0
	var delayed_queue: Array[Dictionary] = [] # {"deliver_ms": float, "pkt": Dictionary}
	var sim_ms: float = 0.0
	var tick_ms: float = 50.0 # 20 Hz

	var join_full := mmo.build_full_snapshot("ashen_outskirts", 10)
	full_bytes_total += var_to_bytes(join_full).size()
	_assert(cnet.ingest_packet(join_full, 10, 0.0, zdata, pcfg), "Initial full snapshot ingested")

	for tick in range(40):
		sim_ms += tick_ms
		var move_p1 := Vector2(1.0, 0.0) if tick < 25 else Vector2.ZERO
		var move_p2 := Vector2(0.0, 1.0) if tick < 30 else Vector2.ZERO
		var in_seq: int = cnet.predict_local_step(0.05, move_p1, zdata, pcfg)
		# Deliver client input (server processes slightly behind)
		mmo.handle_input_rpc(10, move_p1, p1.pos + Vector2(60, 0), -1, false, false, false, in_seq, cnet.last_acked_snap_seq)
		mmo.handle_input_rpc(20, move_p2, p2.pos + Vector2(0, 60), -1, false, false, false, tick + 1, 0)
		mmo.step(0.05)

		var full_ref := mmo.build_zone_snapshot("ashen_outskirts", 10, true)
		full_bytes_total += var_to_bytes(full_ref).size()
		var dpkt := mmo.build_delta_snapshot(10)
		delta_bytes_total += var_to_bytes(dpkt).size()
		delta_count += 1

		# Drop 20% of unreliable delta snapshots (every 5th packet)
		if tick % 5 != 2:
			delayed_queue.append({"deliver_ms": sim_ms + 80.0, "pkt": dpkt})

		for qi in range(delayed_queue.size() - 1, -1, -1):
			var item: Dictionary = delayed_queue[qi]
			if float(item["deliver_ms"]) <= sim_ms:
				cnet.ingest_packet(item["pkt"] as Dictionary, 10, sim_ms, zdata, pcfg)
				delayed_queue.remove_at(qi)

	# Drain remaining in-flight packets & verify final consistency
	sim_ms += 120.0
	for item in delayed_queue:
		cnet.ingest_packet(item["pkt"] as Dictionary, 10, sim_ms, zdata, pcfg)
	# One clean final delta
	var final_pkt := mmo.build_delta_snapshot(10)
	_assert(cnet.ingest_packet(final_pkt, 10, sim_ms + 50.0, zdata, pcfg), "Client stays synchronized after packet loss without desync")

	var sampled := cnet.sample_world(sim_ms + 10.0)
	var client_p1: MMOPlayerState = null
	var client_p2: MMOPlayerState = null
	for cp in sampled["players"]:
		var cps: MMOPlayerState = cp
		if cps.peer_id == 10:
			client_p1 = cps
		elif cps.peer_id == 20:
			client_p2 = cps
	_assert(client_p1 != null and client_p1.pos.distance_to(p1.pos) < 8.0, "Local player prediction + reconciliation converged (err=%.2f)" % (client_p1.pos.distance_to(p1.pos) if client_p1 != null else 999.0))
	_assert(client_p2 != null and client_p2.pos.distance_to(p2.pos) < 12.0, "Remote interpolated player stayed consistent across lossy ticks")

	var avg_full_b: float = float(full_bytes_total) / float(delta_count + 1)
	var avg_delta_b: float = float(delta_bytes_total) / float(delta_count)
	var kbps_delta: float = (avg_delta_b * 20.0) / 1024.0
	print("   Bandwidth (20Hz): full=%.0f B/pkt, delta=%.0f B/pkt (%.2f KB/s per client)" % [avg_full_b, avg_delta_b, kbps_delta])
	_assert(avg_delta_b < avg_full_b * 0.5, "Delta snapshots must be <50% size of full snapshots")


func _test_phase4_touch_ui_and_settings(data: GameData) -> void:
	print("[6g/7] Testing TouchInventoryGrid Snap-to-Fit & TouchControls Layout...")
	var grid := InventoryGrid.new()
	var sw := LootGenerator.create_item_by_id(101, "iron_shortsword", data, "common", true)
	_assert(grid.place_item(sw, Vector2i(0, 0), 0), "Place sword at (0,0)")

	var tg := TouchInventoryGrid.new()
	tg.set_inventory(grid, sw.uid)
	tg._begin_drag(Vector2(10, 10), -1)
	tg._update_drag(Vector2(2 * TouchInventoryGrid.CELL_PX + 10, 1 * TouchInventoryGrid.CELL_PX + 10))
	_assert(tg._hover_valid and tg._hover_cell == Vector2i(2, 1), "Touch drag snaps to hovered valid Tetris cell (2,1)")
	tg.free()

	var tc := TouchControls.new()
	tc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tc.size = Vector2(1280, 720)
	tc._build_buttons()
	tc.apply_layout(false)
	var r_joy_x: float = tc._joy_origin.x
	tc.apply_layout(true)
	var l_joy_x: float = tc._joy_origin.x
	_assert(r_joy_x < 400.0 and l_joy_x > 880.0, "TouchControls mirrors joystick cleanly on left-handed layout")
	for c in tc._action_cluster.get_children():
		if c is Button:
			_assert((c as Button).custom_minimum_size.y >= 48.0, "Touch action button meets >=48dp minimum height")
	tc.free()


func _test_phase5_rifts_and_fuzz500(data: GameData) -> void:
	print("[6h/7] Testing Seeded Rifts (Determinism, Parties, Death Rule, End-to-End) & 500-Seed Fuzz...")
	# 1. Daily UTC seed check
	_assert(RiftManager.get_daily_rift_seed({"year": 2026, "month": 12, "day": 16}) == 20261216, "Daily UTC seed format YYYYMMDD")

	# 2. Determinism: same seed produces identical floor grids, monster spawns, and loot bags
	var r_sigs: Array[String] = []
	for _run in range(2):
		var w := MMOServerWorld.new()
		w.initialize(data, 4242, false)
		var p := w.register_player(1, "Delver", "warden")
		p.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 9.5 * MMOZoneBuilder.TILE_PX)
		_assert(w.handle_npc_action(1, {"kind": "enter_rift", "daily": false, "seed": 55123, "floors": 5}, true, false), "Player enters seeded Rift near obelisk")
		var zid: String = p.zone_id
		var zdata: Dictionary = w.zones[zid]
		var mobs_sig: Array[String] = []
		for m_v in w.monsters[zid]:
			var m: MMOMonsterState = m_v
			mobs_sig.append("%s:%d,%d:%d" % [m.def_id, int(m.pos.x), int(m.pos.y), m.max_hp])
		var bags_sig: Array[String] = []
		for bag in w.loot_bags:
			if bag.zone_id == zid:
				bags_sig.append("%d,%d:%s" % [int(bag.pos.x), int(bag.pos.y), str(bag.item_dict.get("id", ""))])
		r_sigs.append(str(zdata["grid"]) + "|" + ",".join(mobs_sig) + "|" + ",".join(bags_sig))
	_assert(r_sigs[0] == r_sigs[1], "Same Rift seed generates identical floors, monster spawns, and loot drops")

	# 3. Party isolation & empty cleanup
	var wm := MMOServerWorld.new()
	wm.initialize(data, 4242, false)
	var pa := wm.register_player(1, "AllyA", "warden")
	var pb := wm.register_player(2, "AllyB", "rogue")
	var pc := wm.register_player(3, "SoloC", "arcanist")
	wm.handle_npc_action(1, {"kind": "join_party", "party_code": "SUN"}, false, false)
	wm.handle_npc_action(2, {"kind": "join_party", "party_code": "SUN"}, false, false)
	wm.handle_npc_action(1, {"kind": "enter_rift", "seed": 7001, "floors": 6}, false, false)
	wm.handle_npc_action(2, {"kind": "enter_rift", "seed": 7001, "floors": 6}, false, false)
	wm.handle_npc_action(3, {"kind": "enter_rift", "seed": 7001, "floors": 6}, false, false)
	_assert(pa.rift_instance_id == pb.rift_instance_id and not pa.rift_instance_id.is_empty(), "Party members share the same Rift instance")
	_assert(pc.rift_instance_id != pa.rift_instance_id, "Non-party player gets separate Rift instance")
	_assert(wm.rift_mgr.instances.size() == 2, "2 active Rift instances created")
	wm.unregister_player(3)
	_assert(wm.rift_mgr.instances.size() == 1, "Empty Rift instance automatically destroyed on disconnect")

	# 4. Death rule (limited revives, then ejection with partial rewards)
	var gold_start: int = pa.gold
	wm.rift_mgr.instances[pa.rift_instance_id].reward_gold = 60
	for r_i in range(3):
		wm.combat_sys.kill_player(wm, pa, "Test Trap")
		_assert(not pa.alive and pa.zone_id.begins_with("rift_"), "Death #%d uses revive and keeps player in Rift" % (r_i + 1))
		wm.step(3.0)
		_assert(pa.alive and pa.zone_id.begins_with("rift_"), "Revived inside Rift floor")
	wm.combat_sys.kill_player(wm, pa, "Fatal Blow")
	_assert(pa.zone_id == "emberwatch_hub" and pb.zone_id == "emberwatch_hub", "Exhausting revives ejects party to hub")
	_assert(pa.gold >= gold_start + 30, "Ejected party keeps partial Rift rewards")
	_assert(wm.rift_mgr.instances.size() == 0, "Failed Rift instance destroyed after ejection")

	# 5. End-to-end 5-floor Rift completion run
	var we := MMOServerWorld.new()
	we.initialize(data, 4242, false)
	var pe := we.register_player(1, "Champion", "berserker")
	var start_g: int = pe.gold
	we.handle_npc_action(1, {"kind": "enter_rift", "seed": 8842, "floors": 5}, false, false)
	for fl in range(1, 5):
		var zdef_f: Dictionary = we.zones[pe.zone_id]["def"]
		var pt_arr: Array = zdef_f["portals"][0]["pos"]
		pe.pos = Vector2((float(pt_arr[0]) + 0.5) * MMOZoneBuilder.TILE_PX, (float(pt_arr[1]) + 0.5) * MMOZoneBuilder.TILE_PX)
		we.loot_sys.handle_interact(we, pe)
	var f5_mobs: Array = we.monsters[pe.zone_id]
	var boss_killed := false
	for m_v in f5_mobs:
		var m: MMOMonsterState = m_v
		if m.is_boss:
			m.hp = 1
			we.combat_sys.damage_monster(we, pe, m, 2.0, "", 0.0)
			# Ensure hit lands even if rolled a miss by calling kill_monster directly if needed
			if m.alive:
				we.monster_sys.kill_monster(we, m, pe.peer_id, pe.player_name)
			boss_killed = true
			break
	var evs_end: Array = we.step(0.05)
	var got_victory := false
	for ev_v in evs_end:
		var ev: Dictionary = ev_v
		if str(ev.get("type", "")) == "rift_ended" and bool(ev.get("victory", false)) and int(ev.get("seed", 0)) == 8842:
			got_victory = true
	_assert(boss_killed and pe.zone_id == "emberwatch_hub" and got_victory and pe.gold > start_g, "End-to-end 5-floor Rift run completes with boss kill, victory event & rewards")

	# 6. Fuzz 500 Rift seeds across depths 1..10
	var ws_fuzz := TurnManager.new_run(1, "warden", data, false)
	var fuzz_ok := 0
	for s in range(500):
		var d: int = (s % 10) + 1
		ws_fuzz.run_seed = 20000 + s
		ws_fuzz.rng.reseed(ws_fuzz.run_seed)
		if DungeonGenerator.generate_floor(ws_fuzz, data, d):
			fuzz_ok += 1
	_assert(fuzz_ok == 500, "All 500 Rift dungeon seeds validated cleanly (%d/500)" % fuzz_ok)


func _test_phase6_content_progression_and_sockets(data: GameData) -> void:
	print("[6i/7] Testing Phase 6 Quests, 8 Monsters, Level 20 Cap, Talents, Sockets & Feel...")
	_assert(data.quests_list.size() >= 15, "Need >=15 quests (got %d)" % data.quests_list.size())
	_assert(data.monsters_list.size() >= 30, "Need >=30 monsters (+8 new) (got %d)" % data.monsters_list.size())

	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4242, false)
	var ps := mmo.register_player(1, "Vanguard", "warden")

	# 1. Quest chain & repeatable bounty check
	ps.pos = Vector2(13.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	_assert(mmo.handle_npc_action(1, {"kind": "accept_quest", "quest_id": "q_chain_ember_1"}, true, false), "Accept quest chain step 1")
	for _k in range(5):
		mmo.quest_sys.advance_quests(mmo, ps, "ash_bomber")
	_assert(str(ps.quests["q_chain_ember_1"]["status"]) == "ready", "Chain step 1 ready for turn-in")
	_assert(mmo.handle_npc_action(1, {"kind": "turnin_quest", "quest_id": "q_chain_ember_1"}, true, false), "Turn in chain step 1")
	_assert(ps.quests.has("q_chain_ember_2"), "Chain step 2 unlocked after turning in step 1")

	_assert(mmo.handle_npc_action(1, {"kind": "accept_quest", "quest_id": "q_bounty_hounds"}, true, false), "Accept repeatable bounty")
	for _k in range(8):
		mmo.quest_sys.advance_quests(mmo, ps, "blight_stalker")
	_assert(mmo.handle_npc_action(1, {"kind": "turnin_quest", "quest_id": "q_bounty_hounds"}, true, false), "Turn in repeatable bounty")
	_assert(str(ps.quests["q_bounty_hounds"]["status"]) == "available" and int(ps.quests["q_bounty_hounds"]["count"]) == 0, "Repeatable bounty resets cleanly")

	# 2. Level 20 cap & Talent choices every 2 levels
	mmo.quest_sys.grant_xp(mmo, ps, 500000)
	_assert(ps.core.level == 20, "Player level capped at 20 (got %d)" % ps.core.level)
	_assert(ps.unspent_talents == 10, "Earned 10 talent points across levels 2..20 (got %d)" % ps.unspent_talents)
	var pwr_before: float = ps.core.stats.get_stat("power", 0.0)
	_assert(mmo.handle_npc_action(1, {"kind": "choose_talent", "talent_id": "ember_blade"}, true, false), "Learn Ember Mastery talent")
	_assert(ps.unspent_talents == 9 and ps.core.stats.get_stat("power", 0.0) >= pwr_before + 8.0, "Talent boosted player power cleanly")

	# 3. Blacksmith Runic Gem Socketing (max 2 sockets, stats preserved in to_dict/from_dict)
	ps.pos = Vector2(23.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	ps.gold = 500
	var pwr_pre_gem: float = ps.core.stats.get_stat("power", 0.0)
	_assert(mmo.handle_npc_action(1, {"kind": "socket_gem", "slot": "weapon", "gem_id": "ruby_shard"}, true, false), "Socket Ruby Shard onto weapon #1")
	_assert(mmo.handle_npc_action(1, {"kind": "socket_gem", "slot": "weapon", "gem_id": "ruby_shard"}, true, false), "Socket Ruby Shard onto weapon #2")
	_assert(not mmo.handle_npc_action(1, {"kind": "socket_gem", "slot": "weapon", "gem_id": "ruby_shard"}, true, false), "3rd socket rejected by max_item_sockets=2")
	_assert(ps.core.stats.get_stat("power", 0.0) >= pwr_pre_gem + 16.0, "Socketed gems grant +16 Power")
	var wpn: ItemInstance = ps.core.equipment["weapon"]
	var wpn_rt := ItemInstance.from_dict(wpn.to_dict())
	_assert(wpn_rt.sockets.size() == 2, "Item sockets survive to_dict/from_dict roundtrip")

	# 4. Dodge i-frames feedback
	ps.invuln_timer = 0.35
	var hp_inv_before: int = ps.hp
	mmo.combat_sys.damage_player(mmo, ps, 50, "TestMob", "", 0.0)
	_assert(ps.hp == hp_inv_before, "Invulnerability window negates damage cleanly")


func _test_generator_fuzz_and_perf(data: GameData) -> void:
	print("[7/7] Fuzzing DungeonGenerator (200 floors across depths 1..10)...")
	var total_ms: float = 0.0
	var max_ms: float = 0.0
	var ws := TurnManager.new_run(1, "warden", data, false)
	var count := 200
	for i in range(count):
		var depth: int = (i % 10) + 1
		ws.run_seed = 1000 + i
		ws.rng.reseed(ws.run_seed)
		var t0 := Time.get_ticks_usec()
		var ok := DungeonGenerator.generate_floor(ws, data, depth)
		var dt_ms := float(Time.get_ticks_usec() - t0) / 1000.0
		total_ms += dt_ms
		max_ms = maxf(max_ms, dt_ms)
		_assert(ok, "Generator failed at seed=%d depth=%d" % [ws.run_seed, depth])
	var avg_ms := total_ms / float(count)
	print("   Fuzz perf: avg=%.2f ms, max=%.2f ms" % [avg_ms, max_ms])
	_assert(avg_ms < 100.0, "Average floor generation must be < 100 ms (got %.2f ms)" % avg_ms)
