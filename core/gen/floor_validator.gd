class_name FloorValidator
extends RefCounted

## Validates generated floors against reachability, pacing, safety, and threat caps.


static func validate(
	floor_map: FloorMap,
	monsters: Array[Monster],
	total_non_boss_threat: int,
	threat_budget: int,
	min_path_length: int = 12
) -> Dictionary:
	if not floor_map.is_walkable(floor_map.start_pos):
		return {"ok": false, "reason": "start_not_walkable"}
	if not floor_map.is_walkable(floor_map.stairs_pos):
		return {"ok": false, "reason": "stairs_not_walkable"}

	var manhattan: int = abs(floor_map.start_pos.x - floor_map.stairs_pos.x) + abs(floor_map.start_pos.y - floor_map.stairs_pos.y)
	if manhattan < 4:
		return {"ok": false, "reason": "stairs_too_close_manhattan"}

	# BFS flood-fill from start_pos
	var dists: Dictionary = {}
	var queue: Array[Vector2i] = [floor_map.start_pos]
	dists[floor_map.start_pos] = 0
	var head: int = 0
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		var cur_d: int = int(dists[cur])
		for d in dirs:
			var nb: Vector2i = cur + d
			if dists.has(nb):
				continue
			if floor_map.is_walkable(nb):
				dists[nb] = cur_d + 1
				queue.append(nb)

	if not dists.has(floor_map.stairs_pos):
		return {"ok": false, "reason": "stairs_unreachable"}

	var path_len: int = int(dists[floor_map.stairs_pos])
	if path_len < min_path_length:
		return {"ok": false, "reason": "path_too_short_%d" % path_len}

	# Check all walkable tiles are reachable
	for y in range(floor_map.height):
		for x in range(floor_map.width):
			var p := Vector2i(x, y)
			if floor_map.is_walkable(p) and not dists.has(p):
				return {"ok": false, "reason": "disconnected_walkable_tile"}

	# Ensure no monsters in LOS of start_pos
	for m in monsters:
		if FieldOfView.has_los(floor_map, floor_map.start_pos, m.pos, 9):
			return {"ok": false, "reason": "monster_in_start_los"}

	# Threat budget cap (allow small single-monster overshoot)
	if total_non_boss_threat > threat_budget + 8:
		return {"ok": false, "reason": "threat_budget_exceeded"}

	return {"ok": true, "path_len": path_len}
