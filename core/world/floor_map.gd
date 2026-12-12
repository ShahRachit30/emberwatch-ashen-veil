class_name FloorMap
extends RefCounted

## Grid representation of a single dungeon floor.

var depth: int = 1
var width: int = 40
var height: int = 40
var theme_id: String = "outer_crypt"
var tiles: PackedInt32Array = PackedInt32Array()
var explored: PackedByteArray = PackedByteArray()
var visible: PackedByteArray = PackedByteArray()
var rooms: Array = [] # Array of {"rect": [x,y,w,h], "role": String, "center": [cx,cy]}
var start_pos: Vector2i = Vector2i.ZERO
var stairs_pos: Vector2i = Vector2i.ZERO
var item_piles: Dictionary = {} # "x,y" -> Array[ItemInstance]
var used_features: Dictionary = {} # "x,y" -> true (used shrines/chests/disarmed traps)
var locked_doors: Dictionary = {} # "x,y" -> key_id String


func setup(w: int, h: int, p_depth: int, p_theme: String = "outer_crypt") -> void:
	width = w
	height = h
	depth = p_depth
	theme_id = p_theme
	var total: int = w * h
	tiles.resize(total)
	tiles.fill(TileTypes.Kind.WALL)
	explored.resize(total)
	explored.fill(0)
	visible.resize(total)
	visible.fill(0)
	rooms.clear()
	item_piles.clear()
	used_features.clear()
	locked_doors.clear()


func in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < width and pos.y >= 0 and pos.y < height


func _idx(pos: Vector2i) -> int:
	return pos.y * width + pos.x


func get_tile(pos: Vector2i) -> int:
	if not in_bounds(pos):
		return TileTypes.Kind.VOID
	return tiles[_idx(pos)]


func set_tile(pos: Vector2i, kind: int) -> void:
	if in_bounds(pos):
		tiles[_idx(pos)] = kind


func is_walkable(pos: Vector2i) -> bool:
	return TileTypes.is_walkable(get_tile(pos))


func blocks_sight(pos: Vector2i) -> bool:
	return TileTypes.blocks_sight(get_tile(pos))


func is_explored(pos: Vector2i) -> bool:
	if not in_bounds(pos):
		return false
	return explored[_idx(pos)] != 0


func is_visible(pos: Vector2i) -> bool:
	if not in_bounds(pos):
		return false
	return visible[_idx(pos)] != 0


func clear_visible() -> void:
	visible.fill(0)


func set_visible(pos: Vector2i) -> void:
	if in_bounds(pos):
		var i := _idx(pos)
		visible[i] = 1
		explored[i] = 1


static func pos_key(pos: Vector2i) -> String:
	return "%d,%d" % [pos.x, pos.y]


func add_item_at(pos: Vector2i, item: ItemInstance) -> void:
	var k := pos_key(pos)
	if not item_piles.has(k):
		item_piles[k] = []
	item_piles[k].append(item)


func get_items_at(pos: Vector2i) -> Array:
	return item_piles.get(pos_key(pos), [])


func pop_top_item_at(pos: Vector2i) -> ItemInstance:
	var k := pos_key(pos)
	if not item_piles.has(k):
		return null
	var arr: Array = item_piles[k]
	if arr.is_empty():
		item_piles.erase(k)
		return null
	var it: ItemInstance = arr.pop_back()
	if arr.is_empty():
		item_piles.erase(k)
	return it


func is_feature_used(pos: Vector2i) -> bool:
	return used_features.has(pos_key(pos))


func mark_feature_used(pos: Vector2i) -> void:
	used_features[pos_key(pos)] = true


func to_dict() -> Dictionary:
	var tiles_arr: Array = []
	for t in tiles:
		tiles_arr.append(t)
	var exp_arr: Array = []
	for e in explored:
		exp_arr.append(e)
	var piles_dict: Dictionary = {}
	var pkeys := item_piles.keys()
	pkeys.sort()
	for pk in pkeys:
		var serialized: Array = []
		for it in item_piles[pk]:
			serialized.append(it.to_dict())
		piles_dict[pk] = serialized
	return {
		"depth": depth,
		"width": width,
		"height": height,
		"theme_id": theme_id,
		"tiles": tiles_arr,
		"explored": exp_arr,
		"rooms": rooms.duplicate(true),
		"start_pos": [start_pos.x, start_pos.y],
		"stairs_pos": [stairs_pos.x, stairs_pos.y],
		"item_piles": piles_dict,
		"used_features": used_features.duplicate(true),
		"locked_doors": locked_doors.duplicate(true),
	}


static func from_dict(d: Dictionary) -> FloorMap:
	var fm := FloorMap.new()
	fm.setup(int(d.get("width", 40)), int(d.get("height", 40)), int(d.get("depth", 1)), str(d.get("theme_id", "outer_crypt")))
	var t_arr: Array = d.get("tiles", [])
	for i in range(mini(t_arr.size(), fm.tiles.size())):
		fm.tiles[i] = int(t_arr[i])
	var e_arr: Array = d.get("explored", [])
	for i in range(mini(e_arr.size(), fm.explored.size())):
		fm.explored[i] = int(e_arr[i])
	fm.rooms = d.get("rooms", []).duplicate(true)
	var sp: Array = d.get("start_pos", [0, 0])
	fm.start_pos = Vector2i(int(sp[0]), int(sp[1]))
	var stp: Array = d.get("stairs_pos", [0, 0])
	fm.stairs_pos = Vector2i(int(stp[0]), int(stp[1]))
	var piles_d: Dictionary = d.get("item_piles", {})
	for pk in piles_d.keys():
		var arr: Array = []
		for it_d in piles_d[pk]:
			arr.append(ItemInstance.from_dict(it_d))
		fm.item_piles[pk] = arr
	fm.used_features = d.get("used_features", {}).duplicate(true)
	fm.locked_doors = d.get("locked_doors", {}).duplicate(true)
	return fm
