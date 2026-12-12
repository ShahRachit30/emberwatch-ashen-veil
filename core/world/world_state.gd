class_name WorldState
extends RefCounted

## Complete serializable state of an active dungeon run.

var run_seed: int = 1
var floor_index: int = 1
var turn_count: int = 0
var player: Player = Player.new()
var monsters: Array[Monster] = []
var floor_map: FloorMap = FloorMap.new()
var rng: RngStreams = RngStreams.new(1)
var next_uid: int = 100
var message_log: Array[String] = []
var command_log: Array = []
var hard_mode_unidentified: bool = false
var run_ended: bool = false
var victory: bool = false
var cause_of_death: String = ""
var killed_by: String = ""


func allocate_uid() -> int:
	next_uid += 1
	return next_uid


func add_message(msg: String) -> void:
	message_log.append(msg)
	if message_log.size() > 100:
		message_log.pop_front()


func get_monster_at(pos: Vector2i) -> Monster:
	for m in monsters:
		if m.is_alive() and m.pos == pos:
			return m
	return null


func get_monster_by_id(m_id: int) -> Monster:
	for m in monsters:
		if m.id == m_id:
			return m
	return null


func get_blocked_positions(ignore_actor_id: int = -1) -> Dictionary:
	var blocked: Dictionary = {}
	if player.is_alive() and player.id != ignore_actor_id:
		blocked[player.pos] = true
	for m in monsters:
		if m.is_alive() and m.id != ignore_actor_id:
			blocked[m.pos] = true
	return blocked


func remove_dead_monsters() -> void:
	for i in range(monsters.size() - 1, -1, -1):
		if not monsters[i].is_alive():
			monsters.remove_at(i)


func compute_state_hash() -> String:
	var norm: Variant = _normalize_numbers(to_dict())
	var payload := JSON.stringify(norm)
	return payload.sha256_text()


static func _normalize_numbers(v: Variant) -> Variant:
	if v is float:
		var f: float = v
		if is_finite(f) and f == floor(f) and absf(f) < 9e15:
			return int(f)
		return f
	if v is Dictionary:
		var out: Dictionary = {}
		var keys := (v as Dictionary).keys()
		keys.sort()
		for k in keys:
			out[k] = _normalize_numbers(v[k])
		return out
	if v is Array:
		var out_arr: Array = []
		for item in (v as Array):
			out_arr.append(_normalize_numbers(item))
		return out_arr
	return v


func to_dict() -> Dictionary:
	var m_arr: Array = []
	for m in monsters:
		m_arr.append(m.to_dict())
	return {
		"run_seed": run_seed,
		"floor_index": floor_index,
		"turn_count": turn_count,
		"next_uid": next_uid,
		"hard_mode_unidentified": hard_mode_unidentified,
		"run_ended": run_ended,
		"victory": victory,
		"cause_of_death": cause_of_death,
		"killed_by": killed_by,
		"player": player.to_dict(),
		"monsters": m_arr,
		"floor_map": floor_map.to_dict(),
		"rng": rng.to_dict(),
		"message_log": message_log.duplicate(),
		"command_log": command_log.duplicate(true),
	}


static func from_dict(d: Dictionary) -> WorldState:
	var ws := WorldState.new()
	ws.run_seed = int(d.get("run_seed", 1))
	ws.floor_index = int(d.get("floor_index", 1))
	ws.turn_count = int(d.get("turn_count", 0))
	ws.next_uid = int(d.get("next_uid", 100))
	ws.hard_mode_unidentified = bool(d.get("hard_mode_unidentified", false))
	ws.run_ended = bool(d.get("run_ended", false))
	ws.victory = bool(d.get("victory", false))
	ws.cause_of_death = str(d.get("cause_of_death", ""))
	ws.killed_by = str(d.get("killed_by", ""))
	ws.player = Player.from_dict(d.get("player", {}))
	ws.monsters.clear()
	for md in d.get("monsters", []):
		ws.monsters.append(Monster.from_dict(md))
	ws.floor_map = FloorMap.from_dict(d.get("floor_map", {}))
	ws.rng.from_dict(d.get("rng", {}))
	ws.message_log.clear()
	for msg in d.get("message_log", []):
		ws.message_log.append(str(msg))
	ws.command_log = d.get("command_log", []).duplicate(true)
	return ws
