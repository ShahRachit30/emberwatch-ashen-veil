class_name GridPathfinding
extends RefCounted

## Deterministic A* grid pathfinding with no diagonal corner cutting.

const DIRS_8 := [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
	Vector2i(1, -1),
	Vector2i(1, 1),
	Vector2i(-1, 1),
	Vector2i(-1, -1),
]


static func find_path(
	floor_map: FloorMap,
	start: Vector2i,
	goal: Vector2i,
	blocked_positions: Dictionary = {},
	require_explored: bool = false,
	max_steps: int = 400
) -> Array[Vector2i]:
	if start == goal:
		return []
	if not floor_map.is_walkable(goal):
		return []
	if require_explored and not floor_map.is_explored(goal):
		return []

	var open_list: Array[Vector2i] = [start]
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start: 0.0}
	var f_score: Dictionary = {start: _heuristic(start, goal)}
	var closed: Dictionary = {}
	var iterations: int = 0

	while not open_list.is_empty() and iterations < max_steps:
		iterations += 1
		# Pick lowest f_score deterministically
		var best_idx: int = 0
		var best_f: float = float(f_score.get(open_list[0], 1e9))
		for i in range(1, open_list.size()):
			var cand: Vector2i = open_list[i]
			var cf: float = float(f_score.get(cand, 1e9))
			if cf < best_f - 0.0001:
				best_f = cf
				best_idx = i
			elif absf(cf - best_f) <= 0.0001:
				var bp: Vector2i = open_list[best_idx]
				if cand.y < bp.y or (cand.y == bp.y and cand.x < bp.x):
					best_idx = i

		var current: Vector2i = open_list[best_idx]
		open_list.remove_at(best_idx)
		if current == goal:
			return _reconstruct(came_from, current, start)
		closed[current] = true

		for d in DIRS_8:
			var nb: Vector2i = current + d
			if closed.has(nb):
				continue
			if not floor_map.is_walkable(nb):
				continue
			if require_explored and not floor_map.is_explored(nb):
				continue
			if nb != goal and blocked_positions.has(nb):
				continue
			# Prevent diagonal corner-cutting around walls or closed doors
			if d.x != 0 and d.y != 0:
				var c1 := Vector2i(current.x + d.x, current.y)
				var c2 := Vector2i(current.x, current.y + d.y)
				if not floor_map.is_walkable(c1) or not floor_map.is_walkable(c2):
					continue
				if floor_map.get_tile(c1) == TileTypes.Kind.DOOR_CLOSED or floor_map.get_tile(c2) == TileTypes.Kind.DOOR_CLOSED:
					continue

			var step_cost: float = (1.414 if (d.x != 0 and d.y != 0) else 1.0) * TileTypes.movement_cost(floor_map.get_tile(nb))
			var tentative_g: float = float(g_score.get(current, 1e9)) + step_cost
			if tentative_g < float(g_score.get(nb, 1e9)):
				came_from[nb] = current
				g_score[nb] = tentative_g
				f_score[nb] = tentative_g + _heuristic(nb, goal)
				if not open_list.has(nb):
					open_list.append(nb)
	return []


static func _heuristic(a: Vector2i, b: Vector2i) -> float:
	var dx: int = abs(a.x - b.x)
	var dy: int = abs(a.y - b.y)
	return float(maxi(dx, dy)) + 0.414 * float(mini(dx, dy))


static func _reconstruct(came_from: Dictionary, current: Vector2i, start: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var cur := current
	while cur != start:
		path.append(cur)
		if not came_from.has(cur):
			return []
		cur = came_from[cur]
	path.reverse()
	return path
