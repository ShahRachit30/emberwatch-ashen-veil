class_name FieldOfView
extends RefCounted

## Symmetric recursive shadowcasting for player torch FOV and monster LOS checks.

const OCTANTS := [
	[1, 0, 0, 1],
	[0, 1, 1, 0],
	[0, -1, 1, 0],
	[-1, 0, 0, 1],
	[-1, 0, 0, -1],
	[0, -1, -1, 0],
	[0, 1, -1, 0],
	[1, 0, 0, -1],
]


static func compute_fov(floor_map: FloorMap, origin: Vector2i, radius: int) -> void:
	floor_map.clear_visible()
	floor_map.set_visible(origin)
	for oct in OCTANTS:
		_cast_light(floor_map, origin.x, origin.y, radius, 1, 1.0, 0.0, oct[0], oct[1], oct[2], oct[3])


static func _cast_light(
	floor_map: FloorMap,
	cx: int,
	cy: int,
	radius: int,
	row: int,
	start_slope: float,
	end_slope: float,
	xx: int,
	xy: int,
	yx: int,
	yy: int
) -> void:
	if start_slope < end_slope:
		return
	var next_start: float = start_slope
	for j in range(row, radius + 1):
		var blocked := false
		var dy: int = -j
		for dx in range(-j, 1):
			var l_slope: float = (float(dx) - 0.5) / (float(dy) + 0.5)
			var r_slope: float = (float(dx) + 0.5) / (float(dy) - 0.5)
			if start_slope < r_slope:
				continue
			if end_slope > l_slope:
				break
			var ax: int = cx + dx * xx + dy * xy
			var ay: int = cy + dx * yx + dy * yy
			var p := Vector2i(ax, ay)
			if not floor_map.in_bounds(p):
				continue
			if dx * dx + dy * dy <= radius * radius:
				floor_map.set_visible(p)
			if blocked:
				if floor_map.blocks_sight(p):
					next_start = r_slope
					continue
				else:
					blocked = false
					start_slope = next_start
			else:
				if floor_map.blocks_sight(p) and j < radius:
					blocked = true
					_cast_light(floor_map, cx, cy, radius, j + 1, start_slope, l_slope, xx, xy, yx, yy)
					next_start = r_slope
		if blocked:
			break


static func has_los(floor_map: FloorMap, a: Vector2i, b: Vector2i, max_range: int = 12) -> bool:
	var diff := b - a
	if diff.x * diff.x + diff.y * diff.y > max_range * max_range:
		return false
	var pts := get_line(a, b)
	for i in range(1, pts.size() - 1):
		if floor_map.blocks_sight(pts[i]):
			return false
	return true


static func get_line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var pts: Array[Vector2i] = []
	var x0: int = a.x
	var y0: int = a.y
	var x1: int = b.x
	var y1: int = b.y
	var dx: int = abs(x1 - x0)
	var sx: int = 1 if x0 < x1 else -1
	var dy: int = -abs(y1 - y0)
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx + dy
	while true:
		pts.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return pts
