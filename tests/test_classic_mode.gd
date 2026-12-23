extends RefCounted

## Fix 9 headless smoke test for Classic Turn-Based Roguelike mode:
## Start run -> explore/fight on Floor 1 -> descend to Floor 2 -> die in combat -> verify death summary.


func run(data: GameData, t: TestContext) -> void:
	print("[ClassicMode] Testing end-to-end Classic Roguelike run (Floor 1 -> Floor 2 -> Combat Death)...")
	var ws: WorldState = TurnManager.new_run(1337, "warden", data, false)
	(
		t
		. check(
			ws != null and ws.floor_index == 1 and ws.player.is_alive(),
			"Classic Roguelike run starts on Floor 1 with living hero",
		)
	)
	var v1: Dictionary = FloorValidator.validate(ws.floor_map, ws.monsters, 0, 9999, 4)
	t.check(bool(v1.get("ok", false)), "Classic Floor 1 validates cleanly")

	# Play a few turns: wait / step onto adjacent walkable tile
	for _i in range(3):
		TurnManager.submit(ws, GameCommands.wait(), data)
	t.check(ws.turn_count >= 3 and not ws.run_ended, "Wait turns advance turn_count cleanly")

	# Move player onto Floor 1 stairs and descend to Floor 2
	ws.player.pos = ws.floor_map.stairs_pos
	TurnManager.submit(ws, GameCommands.descend(), data)
	t.check(ws.floor_index == 2 and ws.player.is_alive(), "Player descends to Classic Floor 2")
	var v2: Dictionary = FloorValidator.validate(ws.floor_map, ws.monsters, 0, 9999, 4)
	t.check(bool(v2.get("ok", false)), "Classic Floor 2 validates cleanly")

	# Engage an adjacent monster at lethal low HP to trigger real combat death
	t.check(ws.monsters.size() > 0, "Floor 2 spawned monsters")
	if ws.monsters.size() > 0:
		var m: Monster = ws.monsters[0]
		ws.player.pos = m.pos + Vector2i(1, 0)
		if not ws.floor_map.is_walkable(ws.player.pos):
			for off in [Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if ws.floor_map.is_walkable(m.pos + off):
					ws.player.pos = m.pos + off
					break
		ws.player.hp = 1
		var guard_turns := 0
		while not ws.run_ended and guard_turns < 25:
			TurnManager.submit(ws, GameCommands.wait(), data)
			guard_turns += 1

	t.check(ws.run_ended and not ws.victory and not ws.player.is_alive(), "Fatal combat ends Classic run cleanly (permadeath)")
	t.check(ws.floor_index == 2 and ws.turn_count > 3, "Death summary preserves floor_index=2 and turns=%d" % ws.turn_count)
