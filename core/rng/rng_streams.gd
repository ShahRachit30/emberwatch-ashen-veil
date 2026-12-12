class_name RngStreams
extends RefCounted

## Independent deterministic RNG streams derived from a single run seed.
## Never uses global randi(); all state is explicitly serializable.

var base_seed: int = 1
var map_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var spawn_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var loot_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var combat_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var cosmetic_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(seed_value: int = 1) -> void:
	reseed(seed_value)


func reseed(seed_value: int) -> void:
	base_seed = seed_value
	map_rng.seed = _mix_seed(seed_value, 101)
	spawn_rng.seed = _mix_seed(seed_value, 202)
	loot_rng.seed = _mix_seed(seed_value, 303)
	combat_rng.seed = _mix_seed(seed_value, 404)
	cosmetic_rng.seed = _mix_seed(seed_value, 505)


func make_floor_rng(floor_index: int, salt: int = 0) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix_seed(base_seed, floor_index * 10007 + salt * 7919)
	return rng


static func _mix_seed(seed_val: int, stream_salt: int) -> int:
	# SplitMix-inspired deterministic integer mixing
	var x: int = seed_val ^ (stream_salt * 0x9E3779B9)
	x = ((x >> 16) ^ x) * 0x45d9f3b
	x = ((x >> 16) ^ x) * 0x45d9f3b
	x = (x >> 16) ^ x
	return abs(x) + 1


static func weighted_pick(rng: RandomNumberGenerator, entries: Array, weight_key: String = "weight") -> Variant:
	if entries.is_empty():
		return null
	var total: float = 0.0
	for e in entries:
		total += maxf(0.0, float(e.get(weight_key, 1.0)))
	if total <= 0.0:
		return entries[rng.randi_range(0, entries.size() - 1)]
	var roll: float = rng.randf_range(0.0, total)
	var acc: float = 0.0
	for e in entries:
		acc += maxf(0.0, float(e.get(weight_key, 1.0)))
		if roll <= acc:
			return e
	return entries[entries.size() - 1]


func to_dict() -> Dictionary:
	return {
		"base_seed": base_seed,
		"map_state": str(map_rng.state),
		"spawn_state": str(spawn_rng.state),
		"loot_state": str(loot_rng.state),
		"combat_state": str(combat_rng.state),
	}


func from_dict(d: Dictionary) -> void:
	base_seed = int(d.get("base_seed", 1))
	reseed(base_seed)
	if d.has("map_state"):
		map_rng.state = int(str(d["map_state"]))
	if d.has("spawn_state"):
		spawn_rng.state = int(str(d["spawn_state"]))
	if d.has("loot_state"):
		loot_rng.state = int(str(d["loot_state"]))
	if d.has("combat_state"):
		combat_rng.state = int(str(d["combat_state"]))
