extends RefCounted

## Tests Save/Load JSON serialization roundtrip determinism.


func run(data: GameData, t: TestContext) -> void:
	print("[Save] Testing Save/Load JSON Roundtrip...")
	var ws := TurnManager.new_run(98765, "rogue", data, true)
	TurnManager.submit(ws, GameCommands.wait(), data)
	TurnManager.submit(ws, GameCommands.move_step(Vector2i(1, 0)), data)
	var hash_before := ws.compute_state_hash()
	var json_str := JSON.stringify(ws.to_dict())
	var parsed: Dictionary = JSON.parse_string(json_str)
	var restored := WorldState.from_dict(parsed)
	var hash_after := restored.compute_state_hash()
	t.check(hash_before == hash_after, "WorldState JSON roundtrip must preserve exact hash")

	TurnManager.submit(ws, GameCommands.wait(), data)
	TurnManager.submit(restored, GameCommands.wait(), data)
	t.check(ws.compute_state_hash() == restored.compute_state_hash(), "Restored run must remain deterministic on subsequent commands")
