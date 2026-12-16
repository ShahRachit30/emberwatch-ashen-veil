class_name ItemInstance
extends RefCounted

## Runtime instance of an item with rolled rarity, affixes, rotation, and identification state.

var uid: int = 0
var def_id: String = ""
var base_name: String = ""
var category: String = "misc"
var slot: String = "none"
var rarity: String = "common"
var base_shape: Array[Vector2i] = []
var rotation: int = 0 # 0, 1, 2, 3 (90 deg clockwise steps)
var tags: Array[String] = []
var base_modifiers: Dictionary = {}
var affixes: Array = [] # Array of affix dicts
var damage_min: int = 0
var damage_max: int = 0
var attack_range: int = 1
var use_effect: Dictionary = {}
var identified: bool = true
var bag_pos: Vector2i = Vector2i(-1, -1)
var sockets: Array = [] # Array of {"id": String, "name": String, "modifiers": Dict}


func get_display_name() -> String:
	if not identified:
		return "Unidentified %s" % category.capitalize()
	var prefix_str := ""
	var suffix_str := ""
	for af in affixes:
		var kind := str(af.get("kind", "prefix"))
		if kind == "prefix" and prefix_str.is_empty():
			prefix_str = str(af.get("name", "")) + " "
		elif kind == "suffix" and suffix_str.is_empty():
			suffix_str = " " + str(af.get("name", ""))
	return "%s%s%s" % [prefix_str, base_name, suffix_str]


func get_total_modifiers() -> Dictionary:
	var result: Dictionary = {}
	for k in base_modifiers.keys():
		result[k] = float(result.get(k, 0.0)) + float(base_modifiers[k])
	if identified:
		for af in affixes:
			var mods: Dictionary = af.get("modifiers", {})
			for k in mods.keys():
				result[k] = float(result.get(k, 0.0)) + float(mods[k])
	for sk_v in sockets:
		var sk: Dictionary = sk_v
		var smods: Dictionary = sk.get("modifiers", {})
		for k in smods.keys():
			result[k] = float(result.get(k, 0.0)) + float(smods[k])
	return result


func get_rotated_cells(rot_override: int = -1) -> Array[Vector2i]:
	var r: int = (rotation if rot_override < 0 else rot_override) % 4
	var pts: Array[Vector2i] = []
	for p in base_shape:
		var v: Vector2i = p
		for _i in range(r):
			v = Vector2i(-v.y, v.x)
		pts.append(v)
	if pts.is_empty():
		return [Vector2i.ZERO]
	var min_x: int = pts[0].x
	var min_y: int = pts[0].y
	for p in pts:
		min_x = mini(min_x, p.x)
		min_y = mini(min_y, p.y)
	var normalized: Array[Vector2i] = []
	for p in pts:
		normalized.append(Vector2i(p.x - min_x, p.y - min_y))
	return normalized


func get_bounds(rot_override: int = -1) -> Vector2i:
	var cells := get_rotated_cells(rot_override)
	var max_x: int = 0
	var max_y: int = 0
	for c in cells:
		max_x = maxi(max_x, c.x)
		max_y = maxi(max_y, c.y)
	return Vector2i(max_x + 1, max_y + 1)


func describe_stats() -> String:
	var lines: Array[String] = []
	if not identified:
		lines.append("Properties hidden. Use a Scroll of Insight or equip to identify.")
		return "\n".join(lines)
	lines.append("Rarity: %s | Category: %s" % [rarity.capitalize(), category.capitalize()])
	if category == "weapon":
		lines.append("Damage: %d - %d (Range %d)" % [damage_min, damage_max, attack_range])
	var mods := get_total_modifiers()
	var mod_keys := mods.keys()
	mod_keys.sort()
	for k in mod_keys:
		var val: float = float(mods[k])
		if absf(val) > 0.001:
			var sign_s := "+" if val > 0 else ""
			lines.append("%s%d %s" % [sign_s, int(round(val)), str(k).replace("_", " ").capitalize()])
	if not use_effect.is_empty():
		lines.append("Use: %s" % _describe_use_effect())
	if not sockets.is_empty():
		var snames: Array[String] = []
		for sk_v in sockets:
			snames.append(str((sk_v as Dictionary).get("name", "Gem")))
		lines.append("Sockets (%d): %s" % [sockets.size(), ", ".join(snames)])
	if tags.size() > 0:
		lines.append("Tags: %s" % ", ".join(tags))
	return "\n".join(lines)


func _describe_use_effect() -> String:
	var t := str(use_effect.get("type", ""))
	match t:
		"heal":
			return "Restore %d HP" % int(use_effect.get("amount", 0))
		"torch":
			return "Restore %d Torch Fuel" % int(use_effect.get("amount", 0))
		"cleanse_all":
			return "Cleanse all status effects and heal %d HP" % int(use_effect.get("heal", 0))
		"cleanse_bleed":
			return "Stop bleeding and heal %d HP" % int(use_effect.get("heal", 0))
		"ranged_damage":
			return "Deal %d dmg (range %d, %s)" % [int(use_effect.get("damage", 0)), int(use_effect.get("range", 4)), str(use_effect.get("status", ""))]
		"identify_all":
			return "Identify all items in pack and gear"
		"blink":
			return "Teleport to a nearby visible tile"
		"buff_armour":
			return "+%d Armour for %d turns" % [int(use_effect.get("amount", 0)), int(use_effect.get("duration", 0))]
		"buff_evasion":
			return "+%d Evasion for %d turns" % [int(use_effect.get("amount", 0)), int(use_effect.get("duration", 0))]
		"nova_damage":
			return "Deal %d dmg to monsters within %d tiles" % [int(use_effect.get("damage", 0)), int(use_effect.get("radius", 3))]
		"perm_max_hp":
			return "+%d Max HP permanently and heal %d" % [int(use_effect.get("amount", 0)), int(use_effect.get("heal", 0))]
		"energy_boost":
			return "Gain immediate extra turn"
		_:
			return t


func to_dict() -> Dictionary:
	var shape_arr: Array = []
	for p in base_shape:
		shape_arr.append([p.x, p.y])
	return {
		"uid": uid,
		"def_id": def_id,
		"base_name": base_name,
		"category": category,
		"slot": slot,
		"rarity": rarity,
		"base_shape": shape_arr,
		"rotation": rotation,
		"tags": tags.duplicate(),
		"base_modifiers": base_modifiers.duplicate(true),
		"affixes": affixes.duplicate(true),
		"damage_min": damage_min,
		"damage_max": damage_max,
		"attack_range": attack_range,
		"use_effect": use_effect.duplicate(true),
		"identified": identified,
		"bag_pos": [bag_pos.x, bag_pos.y],
		"sockets": sockets.duplicate(true),
	}


static func from_dict(d: Dictionary) -> ItemInstance:
	var it := ItemInstance.new()
	it.uid = int(d.get("uid", 0))
	it.def_id = str(d.get("def_id", ""))
	it.base_name = str(d.get("base_name", ""))
	it.category = str(d.get("category", "misc"))
	it.slot = str(d.get("slot", "none"))
	it.rarity = str(d.get("rarity", "common"))
	it.base_shape.clear()
	for pair in d.get("base_shape", [[0, 0]]):
		it.base_shape.append(Vector2i(int(pair[0]), int(pair[1])))
	it.rotation = int(d.get("rotation", 0))
	it.tags.clear()
	for t in d.get("tags", []):
		it.tags.append(str(t))
	it.base_modifiers = d.get("base_modifiers", {}).duplicate(true)
	it.affixes = d.get("affixes", []).duplicate(true)
	it.damage_min = int(d.get("damage_min", 0))
	it.damage_max = int(d.get("damage_max", 0))
	it.attack_range = int(d.get("attack_range", 1))
	it.use_effect = d.get("use_effect", {}).duplicate(true)
	it.identified = bool(d.get("identified", true))
	var bp: Array = d.get("bag_pos", [-1, -1])
	it.bag_pos = Vector2i(int(bp[0]), int(bp[1]))
	it.sockets = d.get("sockets", []).duplicate(true)
	return it
