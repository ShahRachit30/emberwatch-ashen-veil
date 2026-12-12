class_name MMOZoneBuilder
extends RefCounted

## Builds deterministic 2D MMORPG zone tile grids, props, collision, and portals.

const TILE_PX: int = 24

enum TileKind {
	VOID = 0,
	FLOOR = 1,
	WALL = 2,
	ROAD = 3,
	CARPET = 4,
	WATER = 5,
	PILLAR = 6,
	BRAZIER = 7,
	PORTAL = 8,
	ANVIL = 9,
	QUEST_BOARD = 10,
	CHEST = 11,
}


static func build_zone(zone_def: Dictionary) -> Dictionary:
	var w: int = int(zone_def.get("width", 40))
	var h: int = int(zone_def.get("height", 36))
	var zid: String = str(zone_def.get("id", "emberwatch_hub"))
	var grid: PackedInt32Array = PackedInt32Array()
	grid.resize(w * h)
	grid.fill(TileKind.FLOOR)

	# Perimeter walls
	for x in range(w):
		grid[x] = TileKind.WALL
		grid[(h - 1) * w + x] = TileKind.WALL
	for y in range(h):
		grid[y * w] = TileKind.WALL
		grid[y * w + (w - 1)] = TileKind.WALL

	if zid == "emberwatch_hub":
		_decorate_hub(grid, w, h, zone_def)
	else:
		_decorate_wilds(grid, w, h, zone_def)

	# Place portals cleanly and ensure surrounding tiles are walkable
	for pt in zone_def.get("portals", []):
		var p_arr: Array = pt.get("pos", [18, 4])
		var px: int = clampi(int(p_arr[0]), 2, w - 3)
		var py: int = clampi(int(p_arr[1]), 2, h - 3)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				grid[(py + dy) * w + (px + dx)] = TileKind.ROAD
		grid[py * w + px] = TileKind.PORTAL

	return {
		"id": zid,
		"def": zone_def,
		"width": w,
		"height": h,
		"grid": grid,
	}


static func _decorate_hub(grid: PackedInt32Array, w: int, h: int, _def: Dictionary) -> void:
	# Central courtyard road cross
	var cx: int = w / 2
	var cy: int = h / 2
	for y in range(3, h - 3):
		for dx in range(-1, 2):
			grid[y * w + (cx + dx)] = TileKind.ROAD
	for x in range(5, w - 5):
		for dy in range(-1, 2):
			grid[(cy + dy) * w + x] = TileKind.ROAD

	# Central royal carpet plaza
	for y in range(cy - 3, cy + 4):
		for x in range(cx - 3, cx + 4):
			grid[y * w + x] = TileKind.CARPET

	# Decorative water basins in corners
	for bx in [4, w - 8]:
		for by in [4, h - 7]:
			for y in range(by, by + 3):
				for x in range(bx, bx + 4):
					grid[y * w + x] = TileKind.WATER

	# Braziers & Pillars lining central hall
	for bx in [cx - 4, cx + 4]:
		for by in [5, cy - 4, cy + 4, h - 6]:
			grid[by * w + bx] = TileKind.BRAZIER
	for px in [cx - 6, cx + 6]:
		for py in [8, cy, h - 9]:
			grid[py * w + px] = TileKind.PILLAR

	# Quest board & Blacksmith anvil near NPCs
	grid[11 * w + 13] = TileKind.QUEST_BOARD
	grid[11 * w + 23] = TileKind.ANVIL


static func _decorate_wilds(grid: PackedInt32Array, w: int, h: int, zone_def: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(str(zone_def.get("id", "wild")).hash()) + 99

	var cx: int = w / 2
	# Main stone path north-south
	for y in range(2, h - 2):
		for dx in range(-1, 2):
			grid[y * w + (cx + dx)] = TileKind.ROAD

	# Branching paths toward each monster camp
	for camp in zone_def.get("camps", []):
		var cp: Array = camp.get("pos", [cx, 18])
		var tx: int = clampi(int(cp[0]), 3, w - 4)
		var ty: int = clampi(int(cp[1]), 3, h - 4)
		var x0: int = mini(cx, tx)
		var x1: int = maxi(cx, tx)
		for x in range(x0, x1 + 1):
			grid[ty * w + x] = TileKind.ROAD
			if ty + 1 < h - 2:
				grid[(ty + 1) * w + x] = TileKind.ROAD

	# Ruined walls, pillars, pools & braziers away from roads and camps
	for _i in range(18):
		var rx: int = rng.randi_range(4, w - 7)
		var ry: int = rng.randi_range(5, h - 7)
		var rw: int = rng.randi_range(2, 4)
		var rh: int = rng.randi_range(1, 2)
		if _near_special(Vector2i(rx, ry), zone_def, cx):
			continue
		for y in range(ry, ry + rh):
			for x in range(rx, rx + rw):
				if grid[y * w + x] == TileKind.FLOOR:
					grid[y * w + x] = TileKind.WALL if rng.randf() < 0.7 else TileKind.WATER

	for _b in range(14):
		var px: int = rng.randi_range(3, w - 4)
		var py: int = rng.randi_range(3, h - 4)
		if grid[py * w + px] == TileKind.FLOOR and not _near_special(Vector2i(px, py), zone_def, cx):
			grid[py * w + px] = TileKind.BRAZIER if rng.randf() < 0.45 else TileKind.PILLAR

	# Boss arena framing at north camp
	for camp in zone_def.get("camps", []):
		if bool(camp.get("boss", false)):
			var cp: Array = camp.get("pos", [cx, 9])
			var bx: int = int(cp[0])
			var by: int = int(cp[1])
			for ox in [-4, 4]:
				for oy in [-3, 3]:
					var tx: int = clampi(bx + ox, 2, w - 3)
					var ty: int = clampi(by + oy, 2, h - 3)
					grid[ty * w + tx] = TileKind.BRAZIER


static func _near_special(p: Vector2i, zone_def: Dictionary, cx: int) -> bool:
	if abs(p.x - cx) <= 4:
		return true
	for camp in zone_def.get("camps", []):
		var cp: Array = camp.get("pos", [0, 0])
		if abs(p.x - int(cp[0])) <= 5 and abs(p.y - int(cp[1])) <= 5:
			return true
	for pt in zone_def.get("portals", []):
		var pp: Array = pt.get("pos", [0, 0])
		if abs(p.x - int(pp[0])) <= 4 and abs(p.y - int(pp[1])) <= 4:
			return true
	return false


static func is_tile_solid(kind: int) -> bool:
	return kind == TileKind.VOID or kind == TileKind.WALL or kind == TileKind.WATER or kind == TileKind.PILLAR or kind == TileKind.BRAZIER or kind == TileKind.ANVIL or kind == TileKind.QUEST_BOARD


static func is_world_walkable(zone_data: Dictionary, world_pos: Vector2, radius: float = 7.0) -> bool:
	var w: int = int(zone_data["width"])
	var h: int = int(zone_data["height"])
	var grid: PackedInt32Array = zone_data["grid"]
	var offsets := [
		Vector2(-radius, -radius),
		Vector2(radius, -radius),
		Vector2(-radius, radius),
		Vector2(radius, radius),
	]
	for off in offsets:
		var p: Vector2 = world_pos + off
		var tx: int = int(floor(p.x / float(TILE_PX)))
		var ty: int = int(floor(p.y / float(TILE_PX)))
		if tx < 0 or tx >= w or ty < 0 or ty >= h:
			return false
		if is_tile_solid(grid[ty * w + tx]):
			return false
	return true
