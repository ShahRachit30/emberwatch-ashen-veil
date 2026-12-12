class_name StatBlock
extends RefCounted

## Composable stat block with stacked modifier dictionaries and lazy recompute.

const STAT_KEYS := [
	"max_hp", "power", "accuracy", "evasion", "armour", "crit_chance",
	"speed", "tenacity", "resistance", "torch_radius",
	"bleed_on_hit", "poison_on_hit", "burn_on_hit", "heal_bonus_pct"
]

var base_stats: Dictionary = {}
var _layers: Dictionary = {} # layer_id -> Dictionary of stat modifiers
var _dirty: bool = true
var _cached: Dictionary = {}


func _init(initial_base: Dictionary = {}) -> void:
	set_base(initial_base)


func set_base(stats: Dictionary) -> void:
	base_stats = stats.duplicate(true)
	_dirty = true


func set_layer(layer_id: String, modifiers: Dictionary) -> void:
	_layers[layer_id] = modifiers.duplicate(true)
	_dirty = true


func remove_layer(layer_id: String) -> void:
	if _layers.has(layer_id):
		_layers.erase(layer_id)
		_dirty = true


func clear_layers() -> void:
	_layers.clear()
	_dirty = true


func mark_dirty() -> void:
	_dirty = true


func get_stat(stat_name: String, fallback: float = 0.0) -> float:
	if _dirty:
		_recompute()
	return float(_cached.get(stat_name, fallback))


func get_all() -> Dictionary:
	if _dirty:
		_recompute()
	return _cached.duplicate()


func _recompute() -> void:
	_cached.clear()
	for k in STAT_KEYS:
		_cached[k] = 0.0
	for k in base_stats.keys():
		_cached[k] = float(_cached.get(k, 0.0)) + float(base_stats[k])
	var layer_keys := _layers.keys()
	layer_keys.sort()
	for lid in layer_keys:
		var layer: Dictionary = _layers[lid]
		for k in layer.keys():
			_cached[k] = float(_cached.get(k, 0.0)) + float(layer[k])
	# Enforce sane floors
	_cached["max_hp"] = maxf(1.0, float(_cached.get("max_hp", 10.0)))
	_cached["speed"] = maxf(25.0, float(_cached.get("speed", 100.0)))
	_cached["crit_chance"] = clampf(float(_cached.get("crit_chance", 0.0)), 0.0, 95.0)
	_cached["resistance"] = clampf(float(_cached.get("resistance", 0.0)), 0.0, 85.0)
	_cached["tenacity"] = clampf(float(_cached.get("tenacity", 0.0)), 0.0, 80.0)
	_dirty = false
