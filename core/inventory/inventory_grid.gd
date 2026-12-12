class_name InventoryGrid
extends RefCounted

## Polyomino backpack grid (6x6 max, 6x5 unlocked initially) with rotation,
## collision/bounds validation, auto-arrange, and adjacent item synergies.

const WIDTH: int = 6
const HEIGHT: int = 6
const BASE_UNLOCKED: int = 30 # 6x5 initially open; row 5 unlocks via perks/relics

var unlocked_cells: int = BASE_UNLOCKED
var items_by_uid: Dictionary = {} # uid (int) -> ItemInstance
var _grid: Array = [] # HEIGHT x WIDTH of int (0 = empty, >0 = uid)
var synergy_modifiers: Dictionary = {}
var active_synergies: Array[String] = []
var synergy_uids: Dictionary = {} # uid -> true if participating in >=1 synergy


func _init() -> void:
	_clear_grid()


func _clear_grid() -> void:
	_grid.clear()
	for y in range(HEIGHT):
		var row: Array[int] = []
		for x in range(WIDTH):
			row.append(0)
		_grid.append(row)


func is_cell_unlocked(pos: Vector2i) -> bool:
	if pos.x < 0 or pos.x >= WIDTH or pos.y < 0 or pos.y >= HEIGHT:
		return false
	var idx: int = pos.y * WIDTH + pos.x
	return idx < unlocked_cells


func set_bonus_cells(bonus: int) -> void:
	unlocked_cells = clampi(BASE_UNLOCKED + bonus, BASE_UNLOCKED, WIDTH * HEIGHT)


func get_item_at(pos: Vector2i) -> ItemInstance:
	if pos.x < 0 or pos.x >= WIDTH or pos.y < 0 or pos.y >= HEIGHT:
		return null
	var uid: int = _grid[pos.y][pos.x]
	if uid == 0:
		return null
	return items_by_uid.get(uid, null)


func can_place(item: ItemInstance, origin: Vector2i, rot_override: int = -1, ignore_uid: int = -1) -> bool:
	var cells := item.get_rotated_cells(rot_override)
	for offset in cells:
		var p: Vector2i = origin + offset
		if not is_cell_unlocked(p):
			return false
		var occ: int = _grid[p.y][p.x]
		if occ != 0 and occ != ignore_uid:
			return false
	return true


func place_item(item: ItemInstance, origin: Vector2i, rot_override: int = -1) -> bool:
	var rot: int = item.rotation if rot_override < 0 else (rot_override % 4)
	if not can_place(item, origin, rot, item.uid):
		return false
	if items_by_uid.has(item.uid):
		_erase_from_grid(item.uid)
	item.rotation = rot
	item.bag_pos = origin
	items_by_uid[item.uid] = item
	for offset in item.get_rotated_cells(rot):
		var p: Vector2i = origin + offset
		_grid[p.y][p.x] = item.uid
	recompute_synergies()
	return true


func remove_item(uid: int) -> ItemInstance:
	if not items_by_uid.has(uid):
		return null
	var it: ItemInstance = items_by_uid[uid]
	_erase_from_grid(uid)
	items_by_uid.erase(uid)
	it.bag_pos = Vector2i(-1, -1)
	recompute_synergies()
	return it


func _erase_from_grid(uid: int) -> void:
	for y in range(HEIGHT):
		for x in range(WIDTH):
			if _grid[y][x] == uid:
				_grid[y][x] = 0


func find_first_fit(item: ItemInstance) -> Dictionary:
	for r in range(4):
		var rot := (item.rotation + r) % 4
		for y in range(HEIGHT):
			for x in range(WIDTH):
				var origin := Vector2i(x, y)
				if can_place(item, origin, rot, item.uid):
					return {"ok": true, "pos": origin, "rot": rot}
	return {"ok": false, "pos": Vector2i(-1, -1), "rot": item.rotation}


func add_auto(item: ItemInstance) -> bool:
	var fit := find_first_fit(item)
	if not bool(fit.get("ok", false)):
		return false
	return place_item(item, fit["pos"], int(fit["rot"]))


func rotate_item(uid: int) -> bool:
	if not items_by_uid.has(uid):
		return false
	var it: ItemInstance = items_by_uid[uid]
	var next_rot: int = (it.rotation + 1) % 4
	if can_place(it, it.bag_pos, next_rot, uid):
		return place_item(it, it.bag_pos, next_rot)
	# Try nearby nudges (snap-to-fit on rotate)
	for dy in [0, -1, 1]:
		for dx in [0, -1, 1]:
			var candidate := it.bag_pos + Vector2i(dx, dy)
			if can_place(it, candidate, next_rot, uid):
				return place_item(it, candidate, next_rot)
	return false


func auto_arrange() -> bool:
	var list: Array = items_by_uid.values()
	# Sort descending by footprint area, then uid for determinism
	list.sort_custom(func(a: ItemInstance, b: ItemInstance) -> bool:
		var sa := a.base_shape.size()
		var sb := b.base_shape.size()
		if sa != sb:
			return sa > sb
		return a.uid < b.uid
	)
	var backup_pos: Dictionary = {}
	var backup_rot: Dictionary = {}
	for it in list:
		backup_pos[it.uid] = it.bag_pos
		backup_rot[it.uid] = it.rotation
	_clear_grid()
	items_by_uid.clear()
	for it in list:
		var fit := find_first_fit(it)
		if not bool(fit.get("ok", false)):
			# Restore original layout
			_clear_grid()
			for orig in list:
				orig.bag_pos = backup_pos[orig.uid]
				orig.rotation = backup_rot[orig.uid]
				items_by_uid[orig.uid] = orig
				for offset in orig.get_rotated_cells():
					var p: Vector2i = orig.bag_pos + offset
					_grid[p.y][p.x] = orig.uid
			recompute_synergies()
			return false
		it.rotation = int(fit["rot"])
		it.bag_pos = fit["pos"]
		items_by_uid[it.uid] = it
		for offset in it.get_rotated_cells():
			var p: Vector2i = it.bag_pos + offset
			_grid[p.y][p.x] = it.uid
	recompute_synergies()
	return true


func recompute_synergies() -> void:
	synergy_modifiers.clear()
	active_synergies.clear()
	synergy_uids.clear()

	# Find unique adjacent item pairs (uid_a < uid_b)
	var pairs: Dictionary = {}
	var dirs := [Vector2i.RIGHT, Vector2i.DOWN]
	for y in range(HEIGHT):
		for x in range(WIDTH):
			var uid_a: int = _grid[y][x]
			if uid_a == 0:
				continue
			for d in dirs:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if nx >= WIDTH or ny >= HEIGHT:
					continue
				var uid_b: int = _grid[ny][nx]
				if uid_b == 0 or uid_b == uid_a:
					continue
				var lo: int = mini(uid_a, uid_b)
				var hi: int = maxi(uid_a, uid_b)
				pairs["%d:%d" % [lo, hi]] = [lo, hi]

	var pair_keys := pairs.keys()
	pair_keys.sort()
	for pk in pair_keys:
		var pair: Array = pairs[pk]
		var a: ItemInstance = items_by_uid.get(pair[0], null)
		var b: ItemInstance = items_by_uid.get(pair[1], null)
		if a == null or b == null:
			continue
		if not a.identified or not b.identified:
			continue
		_eval_pair_synergy(a, b)


func _eval_pair_synergy(a: ItemInstance, b: ItemInstance) -> void:
	# Relics empower any adjacent gear or relic
	if a.category == "relic" or b.category == "relic":
		_add_syn_mod(a.uid, b.uid, {"accuracy": 2, "resistance": 3},
			"%s + %s: Relic Resonance (+2 Acc, +3 Res)" % [a.base_name, b.base_name])
	if a.tags.has("iron") and b.tags.has("iron"):
		_add_syn_mod(a.uid, b.uid, {"armour": 3},
			"%s + %s: Ironclad (+3 Armour)" % [a.base_name, b.base_name])
	if (a.tags.has("blade") and b.tags.has("bleed")) or (b.tags.has("blade") and a.tags.has("bleed")):
		_add_syn_mod(a.uid, b.uid, {"power": 3, "bleed_on_hit": 5},
			"%s + %s: Keen Edge (+3 Power, +5%% Bleed)" % [a.base_name, b.base_name])
	if (a.tags.has("arcane") and b.tags.has("ember")) or (b.tags.has("arcane") and a.tags.has("ember")):
		_add_syn_mod(a.uid, b.uid, {"power": 4, "burn_on_hit": 6},
			"%s + %s: Ember Conduit (+4 Power, +6%% Burn)" % [a.base_name, b.base_name])
	if (a.tags.has("blade") and b.tags.has("poison")) or (b.tags.has("blade") and a.tags.has("poison")):
		_add_syn_mod(a.uid, b.uid, {"poison_on_hit": 8},
			"%s + %s: Coated Steel (+8%% Poison)" % [a.base_name, b.base_name])
	if (a.tags.has("alchemical") and b.tags.has("healing")) or (b.tags.has("alchemical") and a.tags.has("healing")):
		_add_syn_mod(a.uid, b.uid, {"heal_bonus_pct": 12},
			"%s + %s: Distilled Balm (+12%% Healing)" % [a.base_name, b.base_name])
	if a.tags.has("light") and b.tags.has("light"):
		_add_syn_mod(a.uid, b.uid, {"evasion": 3, "speed": 3},
			"%s + %s: Lightfoot (+3 Eva, +3 Spd)" % [a.base_name, b.base_name])


func _add_syn_mod(uid_a: int, uid_b: int, mods: Dictionary, label: String) -> void:
	synergy_uids[uid_a] = true
	synergy_uids[uid_b] = true
	active_synergies.append(label)
	for k in mods.keys():
		synergy_modifiers[k] = float(synergy_modifiers.get(k, 0.0)) + float(mods[k])


func get_passive_relic_modifiers() -> Dictionary:
	var result: Dictionary = {}
	var uids := items_by_uid.keys()
	uids.sort()
	for uid in uids:
		var it: ItemInstance = items_by_uid[uid]
		if it.category == "relic" and it.identified:
			var mods := it.get_total_modifiers()
			for k in mods.keys():
				result[k] = float(result.get(k, 0.0)) + float(mods[k])
	return result


func to_dict() -> Dictionary:
	var list: Array = []
	var uids := items_by_uid.keys()
	uids.sort()
	for uid in uids:
		list.append(items_by_uid[uid].to_dict())
	return {
		"unlocked_cells": unlocked_cells,
		"items": list,
	}


static func from_dict(d: Dictionary) -> InventoryGrid:
	var inv := InventoryGrid.new()
	inv.unlocked_cells = int(d.get("unlocked_cells", BASE_UNLOCKED))
	for it_d in d.get("items", []):
		var it := ItemInstance.from_dict(it_d)
		inv.place_item(it, it.bag_pos, it.rotation)
	inv.recompute_synergies()
	return inv
