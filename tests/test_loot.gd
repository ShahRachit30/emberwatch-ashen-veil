extends RefCounted

## Tests LootGenerator, End-to-End Dungeon Gameplay Loop, and Generator Fuzzing.


func run(data: GameData, t: TestContext) -> void:
	_test_end_to_end_gameplay_loop(data, t)
	_test_generator_fuzz_and_perf(data, t)


func _test_end_to_end_gameplay_loop(data: GameData, t: TestContext) -> void:
	print("[Loot] Testing End-to-End Combat, Loot, Ability, Perks & Descent...")
	var ws := TurnManager.new_run(7777, "warden", data, false)
	t.check(ws.floor_index == 1, "Starts on floor 1")
	t.check(ws.player.equipment["weapon"] != null, "Starts with weapon equipped")
	t.check(ws.player.equipment["armour"] != null, "Starts with armour equipped")
	var dropped := LootGenerator.roll_loot(ws.rng.loot_rng, ws, data, 3, true, 1)
	t.check(dropped != null, "LootGenerator produces item")
	ws.floor_map.add_item_at(ws.player.pos, dropped)
	TurnManager.submit(ws, GameCommands.pickup(), data)
	t.check(ws.player.inventory.items_by_uid.has(dropped.uid), "Picked up item sits in backpack")

	if not ws.monsters.is_empty():
		var m := ws.monsters[0]
		ws.player.pos = m.pos + Vector2i(1, 0)
		var ab_evs := TurnManager.submit(ws, GameCommands.use_ability(m.pos), data)
		t.check(ab_evs.size() > 0, "Using class ability emits events")
		for _t in range(15):
			if not m.is_alive() or ws.run_ended:
				break
			TurnManager.submit(ws, GameCommands.attack(m.pos), data)
		t.check(not m.is_alive() or ws.run_ended, "Combat resolves cleanly")

	if not ws.run_ended:
		ws.player.pos = ws.floor_map.stairs_pos
		var d_evs := TurnManager.submit(ws, GameCommands.descend(), data)
		t.check(ws.floor_index == 2 and d_evs.size() > 0, "Descending advances to Floor 2")


func _test_generator_fuzz_and_perf(data: GameData, t: TestContext) -> void:
	print("[Loot] Fuzzing DungeonGenerator (200 floors across depths 1..10)...")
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
		t.check(ok, "Generator failed at seed=%d depth=%d" % [ws.run_seed, depth])
	var avg_ms := total_ms / float(count)
	print("   Fuzz perf: avg=%.2f ms, max=%.2f ms" % [avg_ms, max_ms])
	t.check(avg_ms < 100.0, "Average floor generation must be < 100 ms (got %.2f ms)" % avg_ms)
