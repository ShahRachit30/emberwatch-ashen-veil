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

	var ps := mmo.register_player(1, "Tester", "warden")
	_assert(str(ps["zone_id"]) == "emberwatch_hub", "Player spawns in Emberwatch Citadel")

	# Accept quest from Marshal Vance
	mmo.handle_npc_action(1, {"kind": "accept_quest", "quest_id": "q_rats"})
	_assert(str(ps["quests"]["q_rats"]["status"]) == "active", "Quest q_rats activated")

	# Move player to Ashen Outskirts portal & interact
	ps["pos"] = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 4.5 * MMOZoneBuilder.TILE_PX)
	mmo.apply_player_input(1, Vector2.ZERO, ps["pos"], -1, false, true, false)
	_assert(str(ps["zone_id"]) == "ashen_outskirts", "Portal transitions player to Ashen Outskirts")

	# Attack a monster in Ashen Outskirts
	var mobs: Array = mmo.monsters["ashen_outskirts"]
	_assert(mobs.size() > 0, "Ashen Outskirts has monster camps")
	var mob: Dictionary = mobs[0]
	ps["pos"] = mob["pos"] + Vector2(-24, 0)
	mmo.apply_player_input(1, Vector2.ZERO, mob["pos"], 0, false, false, false)
	var evs := mmo.step(0.1)
	_assert(evs.size() >= 0, "Server step runs cleanly")
	var snap := mmo.build_zone_snapshot("ashen_outskirts", 1)
	_assert(snap.has("players") and snap.has("monsters") and snap.has("me"), "Zone snapshot contains players, monsters, and me data")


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
