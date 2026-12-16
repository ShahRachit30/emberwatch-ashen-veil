class_name GameData
extends RefCounted

## Pure-GDScript loader and index for JSON data tables (no Node dependencies).

var balance: Dictionary = {}
var mmo_balance: Dictionary = {}
var monsters: Dictionary = {}
var monsters_list: Array = []
var items: Dictionary = {}
var items_list: Array = []
var affixes: Dictionary = {}
var affixes_list: Array = []
var perks: Dictionary = {}
var perks_list: Array = []
var themes: Array = []
var classes: Dictionary = {}
var classes_list: Array = []
var skills_by_class: Dictionary = {}
var quests_list: Array = []
var quests: Dictionary = {}
var zones_list: Array = []
var zones: Dictionary = {}


func load_all(base_path: String = "res://data") -> void:
	balance = _read_json(base_path + "/balance/combat_balance.json", {})
	mmo_balance = _read_json(base_path + "/balance/mmo_balance.json", {})
	monsters_list = _read_json(base_path + "/monsters/monsters.json", [])
	items_list = _read_json(base_path + "/items/items.json", [])
	affixes_list = _read_json(base_path + "/affixes/affixes.json", [])
	perks_list = _read_json(base_path + "/perks/perks.json", [])
	themes = _read_json(base_path + "/themes/themes.json", [])
	classes_list = _read_json(base_path + "/classes/classes.json", [])
	skills_by_class = _read_json(base_path + "/skills/skills.json", {})
	quests_list = _read_json(base_path + "/quests/quests.json", [])
	zones_list = _read_json(base_path + "/zones/zones.json", [])

	monsters.clear()
	for m in monsters_list:
		monsters[m["id"]] = m
	items.clear()
	for it in items_list:
		items[it["id"]] = it
	affixes.clear()
	for af in affixes_list:
		affixes[af["id"]] = af
	perks.clear()
	for pk in perks_list:
		perks[pk["id"]] = pk
	classes.clear()
	for cl in classes_list:
		classes[cl["id"]] = cl
	quests.clear()
	for q in quests_list:
		quests[q["id"]] = q
	zones.clear()
	for z in zones_list:
		zones[z["id"]] = z


func get_theme_for_depth(depth: int) -> Dictionary:
	for t in themes:
		if depth >= int(t.get("min_depth", 1)) and depth <= int(t.get("max_depth", 10)):
			return t
	if themes.size() > 0:
		return themes[0]
	return {
		"id": "outer_crypt",
		"name": "Outer Crypt",
		"ambient_light": 0.14,
		"drone_freq": 62.0,
		"floor_tint": "#d8d8d0",
		"wall_tint": "#a8a8a0",
		"hazard": "spike_trap"
	}


static func _read_json(path: String, fallback: Variant) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("GameData: missing file %s" % path)
		return fallback
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed == null:
		push_error("GameData: invalid JSON in %s" % path)
		return fallback
	return parsed
