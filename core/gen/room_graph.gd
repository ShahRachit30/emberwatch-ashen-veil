class_name RoomGraph
extends RefCounted

## BSP room generator + MST with tactical loop edges + L-corridors & doors.

class BSPNode extends RefCounted:
	var rect: Rect2i
	var left: BSPNode = null
	var right: BSPNode = null
	var room: Rect2i = Rect2i()

	func _init(r: Rect2i) -> void:
		rect = r

	func is_leaf() -> bool:
		return left == null and right == null


static func generate_layout(
	rng: RandomNumberGenerator,
	width: int,
	height: int,
	min_leaf_size: int = 9,
	max_depth: int = 4
) -> Dictionary:
	var root := BSPNode.new(Rect2i(1, 1, width - 2, height - 2))
	_split(rng, root, min_leaf_size, 0, max_depth)

	var leaves: Array[BSPNode] = []
	_collect_leaves(root, leaves)

	var rooms: Array[Rect2i] = []
	for leaf in leaves:
		var max_w: int = mini(leaf.rect.size.x - 2, 10)
		var max_h: int = mini(leaf.rect.size.y - 2, 10)
		if max_w < 4 or max_h < 4:
			continue
		var rw: int = rng.randi_range(4, max_w)
		var rh: int = rng.randi_range(4, max_h)
		var rx: int = leaf.rect.position.x + rng.randi_range(1, leaf.rect.size.x - rw - 1)
		var ry: int = leaf.rect.position.y + rng.randi_range(1, leaf.rect.size.y - rh - 1)
		var r := Rect2i(rx, ry, rw, rh)
		leaf.room = r
		rooms.append(r)

	var centers: Array[Vector2i] = []
	for r in rooms:
		centers.append(Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2))

	# Build MST via Prim's algorithm (deterministic)
	var edges: Array = [] # Array of [idx_a, idx_b]
	var adj: Dictionary = {}
	for i in range(rooms.size()):
		adj[i] = []
	if rooms.size() >= 2:
		var in_tree: Array[bool] = []
		in_tree.resize(rooms.size())
		in_tree.fill(false)
		in_tree[0] = true
		var tree_count: int = 1
		while tree_count < rooms.size():
			var best_a: int = -1
			var best_b: int = -1
			var best_dist: int = 999999
			for i in range(rooms.size()):
				if not in_tree[i]:
					continue
				for j in range(rooms.size()):
					if in_tree[j]:
						continue
					var d: int = abs(centers[i].x - centers[j].x) + abs(centers[i].y - centers[j].y)
					if d < best_dist:
						best_dist = d
						best_a = i
						best_b = j
			if best_a == -1:
				break
			in_tree[best_b] = true
			tree_count += 1
			edges.append([best_a, best_b])
			adj[best_a].append(best_b)
			adj[best_b].append(best_a)

		# Add 1-2 tactical loop edges between close unconnected rooms
		var loop_candidates: Array = []
		for i in range(rooms.size()):
			for j in range(i + 1, rooms.size()):
				if adj[i].has(j):
					continue
				var d: int = abs(centers[i].x - centers[j].x) + abs(centers[i].y - centers[j].y)
				if d <= 18:
					loop_candidates.append([d, i, j])
		loop_candidates.sort_custom(func(a: Array, b: Array) -> bool:
			if a[0] != b[0]:
				return a[0] < b[0]
			if a[1] != b[1]:
				return a[1] < b[1]
			return a[2] < b[2]
		)
		var loops_to_add: int = mini(2, loop_candidates.size())
		for li in range(loops_to_add):
			var e: Array = loop_candidates[li]
			edges.append([e[1], e[2]])
			adj[e[1]].append(e[2])
			adj[e[2]].append(e[1])

	return {
		"rooms": rooms,
		"centers": centers,
		"edges": edges,
		"adj": adj,
	}


static func _split(rng: RandomNumberGenerator, node: BSPNode, min_size: int, depth: int, max_depth: int) -> void:
	if depth >= max_depth:
		return
	var can_h: bool = node.rect.size.y >= min_size * 2
	var can_v: bool = node.rect.size.x >= min_size * 2
	if not can_h and not can_v:
		return
	var split_h: bool
	if can_h and can_v:
		if node.rect.size.x > node.rect.size.y * 1.25:
			split_h = false
		elif node.rect.size.y > node.rect.size.x * 1.25:
			split_h = true
		else:
			split_h = rng.randi_range(0, 1) == 0
	else:
		split_h = can_h

	if split_h:
		var split_y: int = rng.randi_range(min_size, node.rect.size.y - min_size)
		node.left = BSPNode.new(Rect2i(node.rect.position.x, node.rect.position.y, node.rect.size.x, split_y))
		node.right = BSPNode.new(Rect2i(node.rect.position.x, node.rect.position.y + split_y, node.rect.size.x, node.rect.size.y - split_y))
	else:
		var split_x: int = rng.randi_range(min_size, node.rect.size.x - min_size)
		node.left = BSPNode.new(Rect2i(node.rect.position.x, node.rect.position.y, split_x, node.rect.size.y))
		node.right = BSPNode.new(Rect2i(node.rect.position.x + split_x, node.rect.position.y, node.rect.size.x - split_x, node.rect.size.y))

	_split(rng, node.left, min_size, depth + 1, max_depth)
	_split(rng, node.right, min_size, depth + 1, max_depth)


static func _collect_leaves(node: BSPNode, out: Array[BSPNode]) -> void:
	if node == null:
		return
	if node.is_leaf():
		out.append(node)
	else:
		_collect_leaves(node.left, out)
		_collect_leaves(node.right, out)
