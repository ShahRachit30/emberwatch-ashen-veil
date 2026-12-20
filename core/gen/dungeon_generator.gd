class_name DungeonGenerator
extends RefCounted

## Deterministic multi-room BSP dungeon generator with validation & role placement.


static func generate_floor(ws: WorldState, data: GameData, depth: int) -> bool:
	var theme: Dictionary = data.get_theme_for_depth(depth)
	var sc: Dictionary = data.balance.get("scaling", {})
	var threat_budget: int = int(sc.get("threat_budget_base", 8)) + int(sc.get("threat_budget_per_depth", 5)) * depth
	var map_w: int = clampi(32 + depth, 32, 44)
	var map_h: int = clampi(32 + depth, 32, 44)

	for attempt in range(30):
		var map_rng := ws.rng.make_floor_rng(depth, attempt * 3 + 1)
		var spawn_rng := ws.rng.make_floor_rng(depth, attempt * 3 + 2)
		var loot_rng := ws.rng.make_floor_rng(depth, attempt * 3 + 3)

		var fm := FloorMap.new()
		fm.setup(map_w, map_h, depth, str(theme.get("id", "outer_crypt")))

		var layout := RoomGraph.generate_layout(map_rng, map_w, map_h, 8, 4)
		var rooms: Array = layout["rooms"]
		var centers: Array = layout["centers"]
		var edges: Array = layout["edges"]
		var adj: Dictionary = layout["adj"]

		if rooms.size() < 4:
			continue

		# Carve rooms
		for r in rooms:
			var rect: Rect2i = r
			for y in range(rect.position.y, rect.position.y + rect.size.y):
				for x in range(rect.position.x, rect.position.x + rect.size.x):
					fm.set_tile(Vector2i(x, y), TileTypes.Kind.FLOOR)

		# Carve L-corridors
		var corridor_tiles: Array[Vector2i] = []
		for e in edges:
			var a: Vector2i = centers[e[0]]
			var b: Vector2i = centers[e[1]]
			if map_rng.randi_range(0, 1) == 0:
				_carve_h(fm, a.x, b.x, a.y, corridor_tiles)
				_carve_v(fm, a.y, b.y, b.x, corridor_tiles)
			else:
				_carve_v(fm, a.y, b.y, a.x, corridor_tiles)
				_carve_h(fm, a.x, b.x, b.y, corridor_tiles)

		# Place doors at room thresholds
		_place_doors(map_rng, fm, rooms)

		# Graph BFS from room 0 to pick farthest room for stairs/boss
		var room_dists := _bfs_room_dists(adj, 0, rooms.size())
		var start_room_idx: int = 0
		var stairs_room_idx: int = 0
		var max_rd: int = -1
		for ri in range(rooms.size()):
			var d: int = int(room_dists.get(ri, 0))
			if d > max_rd:
				max_rd = d
				stairs_room_idx = ri

		var roles: Array[String] = []
		roles.resize(rooms.size())
		roles.fill("normal")
		roles[start_room_idx] = "start"
		roles[stairs_room_idx] = "boss" if (depth == 5 or depth == 10) else "stairs"

		# Assign special rooms among remaining rooms sorted deterministically
		var other_indices: Array[int] = []
		for ri in range(rooms.size()):
			if ri != start_room_idx and ri != stairs_room_idx:
				other_indices.append(ri)
		if other_indices.size() >= 1:
			roles[other_indices[0]] = "treasure"
		if other_indices.size() >= 2:
			roles[other_indices[1]] = "shrine"
		if other_indices.size() >= 3 and depth >= 2:
			roles[other_indices[2]] = "trap_vault"

		fm.rooms.clear()
		for ri in range(rooms.size()):
			var r: Rect2i = rooms[ri]
			var c: Vector2i = centers[ri]
			fm.rooms.append({
				"rect": [r.position.x, r.position.y, r.size.x, r.size.y],
				"center": [c.x, c.y],
				"role": roles[ri],
			})

		fm.start_pos = centers[start_room_idx]
		fm.stairs_pos = centers[stairs_room_idx]
		fm.set_tile(fm.stairs_pos, TileTypes.Kind.STAIRS_DOWN)

		# Populate room features & loot
		var occupied: Dictionary = {fm.start_pos: true, fm.stairs_pos: true}
		for ri in range(rooms.size()):
			var r: Rect2i = rooms[ri]
			var c: Vector2i = centers[ri]
			var role: String = roles[ri]
			if role == "shrine":
				fm.set_tile(c, TileTypes.Kind.SHRINE)
				occupied[c] = true
			elif role == "treasure":
				fm.set_tile(c, TileTypes.Kind.CHEST)
				occupied[c] = true
				var bonus_it := LootGenerator.roll_loot(loot_rng, ws, data, depth, false, 1)
				if bonus_it != null:
					var drop_p := Vector2i(clampi(c.x + 1, r.position.x, r.position.x + r.size.x - 1), c.y)
					fm.add_item_at(drop_p, bonus_it)
			elif role == "trap_vault":
				fm.set_tile(c, TileTypes.Kind.CHEST)
				occupied[c] = true
				for _t in range(2):
					var tp := _random_room_pos(map_rng, r, occupied)
					if tp != Vector2i(-1, -1):
						fm.set_tile(tp, TileTypes.Kind.TRAP)
						occupied[tp] = true
			elif role == "normal" and map_rng.randf() < 0.35:
				var tp := _random_room_pos(map_rng, r, occupied)
				if tp != Vector2i(-1, -1):
					fm.set_tile(tp, TileTypes.Kind.TRAP)
					occupied[tp] = true
				if map_rng.randf() < 0.45:
					var lp := _random_room_pos(map_rng, r, occupied)
					if lp != Vector2i(-1, -1):
						var floor_it := LootGenerator.roll_loot(loot_rng, ws, data, depth, false, 0)
						if floor_it != null:
							fm.add_item_at(lp, floor_it)

		# Populate monsters within threat budget
		var monsters: Array[Monster] = []
		var spent_threat: int = 0
		var pool: Array = []
		for mdef in data.monsters_list:
			if int(mdef.get("spawn_weight", 0)) <= 0:
				continue
			if depth >= int(mdef.get("min_depth", 1)) and depth <= int(mdef.get("max_depth", 10)):
				pool.append(mdef)

		var candidate_rooms: Array[int] = []
		for ri in range(rooms.size()):
			if roles[ri] != "start":
				candidate_rooms.append(ri)

		var guard_iters: int = 0
		while spent_threat < threat_budget and not pool.is_empty() and not candidate_rooms.is_empty() and guard_iters < 40:
			guard_iters += 1
			var mdef: Dictionary = RngStreams.weighted_pick(spawn_rng, pool, "spawn_weight")
			var cost: int = int(mdef.get("threat_cost", 4))
			if spent_threat > 0 and spent_threat + cost > threat_budget + 5:
				break
			var ri: int = candidate_rooms[spawn_rng.randi_range(0, candidate_rooms.size() - 1)]
			var r: Rect2i = rooms[ri]
			var mpos := _random_room_pos(spawn_rng, r, occupied)
			if mpos == Vector2i(-1, -1):
				continue
			if FieldOfView.has_los(fm, fm.start_pos, mpos, 9):
				continue
			var elite: bool = depth >= 3 and spawn_rng.randf() < (0.08 + 0.02 * float(depth))
			var affix_n: int = 1 if (elite or (depth >= 4 and spawn_rng.randf() < 0.12)) else 0
			var mafs := AffixRoller.roll_monster_affixes(spawn_rng, depth, affix_n, data.affixes_list)
			var mon := Monster.create_from_def(ws.allocate_uid(), mdef, depth, data.balance, elite, mafs)
			mon.pos = mpos
			monsters.append(mon)
			occupied[mpos] = true
			spent_threat += cost

		# Spawn Boss on depth 5 or 10
		if depth == 5 or depth == 10:
			var boss_id := "rot_warden_boss" if depth == 5 else "ashen_archon_boss"
			if data.monsters.has(boss_id):
				var boss_r: Rect2i = rooms[stairs_room_idx]
				var bpos := _random_room_pos(spawn_rng, boss_r, occupied)
				if bpos == Vector2i(-1, -1):
					bpos = fm.stairs_pos + Vector2i(1, 0)
				if fm.is_walkable(bpos):
					var boss := Monster.create_from_def(ws.allocate_uid(), data.monsters[boss_id], depth, data.balance, false, [])
					boss.pos = bpos
					monsters.append(boss)
					occupied[bpos] = true

		var check := FloorValidator.validate(fm, monsters, spent_threat, threat_budget, 12)
		if bool(check.get("ok", false)):
			ws.floor_index = depth
			ws.floor_map = fm
			ws.monsters = monsters
			ws.player.pos = fm.start_pos
			FieldOfView.compute_fov(ws.floor_map, ws.player.pos, ws.player.get_vision_radius(data.balance))
			return true

	push_error("DungeonGenerator: failed to validate floor after 30 attempts (depth=%d)" % depth)
	return false


static func _carve_h(fm: FloorMap, x1: int, x2: int, y: int, out_tiles: Array[Vector2i]) -> void:
	var lo: int = mini(x1, x2)
	var hi: int = maxi(x1, x2)
	for x in range(lo, hi + 1):
		var p := Vector2i(x, y)
		if fm.get_tile(p) == TileTypes.Kind.WALL:
			fm.set_tile(p, TileTypes.Kind.FLOOR)
			out_tiles.append(p)


static func _carve_v(fm: FloorMap, y1: int, y2: int, x: int, out_tiles: Array[Vector2i]) -> void:
	var lo: int = mini(y1, y2)
	var hi: int = maxi(y1, y2)
	for y in range(lo, hi + 1):
		var p := Vector2i(x, y)
		if fm.get_tile(p) == TileTypes.Kind.WALL:
			fm.set_tile(p, TileTypes.Kind.FLOOR)
			out_tiles.append(p)


static func _place_doors(rng: RandomNumberGenerator, fm: FloorMap, rooms: Array) -> void:
	for r in rooms:
		var rect: Rect2i = r
		# Check 1-tile outside room perimeter for corridor openings flanked by walls
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			_try_door_at(rng, fm, Vector2i(x, rect.position.y - 1), true)
			_try_door_at(rng, fm, Vector2i(x, rect.position.y + rect.size.y), true)
		for y in range(rect.position.y, rect.position.y + rect.size.y):
			_try_door_at(rng, fm, Vector2i(rect.position.x - 1, y), false)
			_try_door_at(rng, fm, Vector2i(rect.position.x + rect.size.x, y), false)


static func _try_door_at(rng: RandomNumberGenerator, fm: FloorMap, p: Vector2i, horizontal_walls: bool) -> void:
	if fm.get_tile(p) != TileTypes.Kind.FLOOR:
		return
	if horizontal_walls:
		var w_left := fm.get_tile(p + Vector2i(-1, 0)) == TileTypes.Kind.WALL
		var w_right := fm.get_tile(p + Vector2i(1, 0)) == TileTypes.Kind.WALL
		var f_up := fm.is_walkable(p + Vector2i(0, -1))
		var f_down := fm.is_walkable(p + Vector2i(0, 1))
		if w_left and w_right and f_up and f_down and rng.randf() < 0.72:
			fm.set_tile(p, TileTypes.Kind.DOOR_CLOSED)
	else:
		var w_up := fm.get_tile(p + Vector2i(0, -1)) == TileTypes.Kind.WALL
		var w_down := fm.get_tile(p + Vector2i(0, 1)) == TileTypes.Kind.WALL
		var f_left := fm.is_walkable(p + Vector2i(-1, 0))
		var f_right := fm.is_walkable(p + Vector2i(1, 0))
		if w_up and w_down and f_left and f_right and rng.randf() < 0.72:
			fm.set_tile(p, TileTypes.Kind.DOOR_CLOSED)


static func _bfs_room_dists(adj: Dictionary, start_idx: int, _count: int) -> Dictionary:
	var dists: Dictionary = {start_idx: 0}
	var q: Array[int] = [start_idx]
	var head: int = 0
	while head < q.size():
		var cur: int = q[head]
		head += 1
		var d: int = int(dists[cur])
		var nbs: Array = adj.get(cur, [])
		for nb in nbs:
			if not dists.has(nb):
				dists[nb] = d + 1
				q.append(nb)
	return dists


static func _random_room_pos(rng: RandomNumberGenerator, rect: Rect2i, occupied: Dictionary) -> Vector2i:
	for _i in range(16):
		var p := Vector2i(
			rng.randi_range(rect.position.x, rect.position.x + rect.size.x - 1),
			rng.randi_range(rect.position.y, rect.position.y + rect.size.y - 1)
		)
		if not occupied.has(p):
			return p
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			var p := Vector2i(x, y)
			if not occupied.has(p):
				return p
	return Vector2i(-1, -1)
