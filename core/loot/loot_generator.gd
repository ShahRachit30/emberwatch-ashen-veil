class_name LootGenerator
extends RefCounted

## Procedural loot generation with depth weighting, rarity, affixes, and hard-mode identification.


static func create_item_by_id(
	uid: int,
	def_id: String,
	data: GameData,
	rarity_override: String = "common",
	identified: bool = true
) -> ItemInstance:
	if not data.items.has(def_id):
		return null
	var def: Dictionary = data.items[def_id]
	var it := ItemInstance.new()
	it.uid = uid
	it.def_id = def_id
	it.base_name = str(def.get("name", def_id))
	it.category = str(def.get("category", "misc"))
	it.slot = str(def.get("slot", "none"))
	it.rarity = rarity_override
	it.base_shape.clear()
	for pair in def.get("shape", [[0, 0]]):
		it.base_shape.append(Vector2i(int(pair[0]), int(pair[1])))
	it.tags.clear()
	for t in def.get("tags", []):
		it.tags.append(str(t))
	it.base_modifiers = def.get("modifiers", {}).duplicate(true)
	it.damage_min = int(def.get("damage_min", 0))
	it.damage_max = int(def.get("damage_max", 0))
	it.attack_range = int(def.get("range", 1))
	it.use_effect = def.get("use_effect", {}).duplicate(true)
	it.identified = identified
	return it


static func roll_loot(
	rng: RandomNumberGenerator,
	ws: WorldState,
	data: GameData,
	depth: int,
	force_equipment: bool = false,
	bonus_rarity_shift: int = 0
) -> ItemInstance:
	var candidates: Array = []
	for def in data.items_list:
		var w: int = int(def.get("weight", 0))
		if w <= 0:
			continue
		if depth < int(def.get("min_depth", 1)):
			continue
		var cat := str(def.get("category", ""))
		if force_equipment and cat != "weapon" and cat != "armour" and cat != "trinket" and cat != "relic":
			continue
		candidates.append(def)
	if candidates.is_empty():
		return null

	var picked_def: Dictionary = RngStreams.weighted_pick(rng, candidates, "weight")
	var cat := str(picked_def.get("category", ""))
	var rarity := "common"
	var affixes: Array = []

	if cat == "weapon" or cat == "armour" or cat == "trinket":
		rarity = _roll_rarity(rng, depth, bonus_rarity_shift, data.balance)
		var affix_counts: Dictionary = data.balance.get("rarity_affix_counts", {})
		var count: int = int(affix_counts.get(rarity, 0))
		var tags_typed: Array[String] = []
		for t in picked_def.get("tags", []):
			tags_typed.append(str(t))
		affixes = AffixRoller.roll_item_affixes(rng, tags_typed, depth, count, data.affixes_list)
	elif cat == "relic":
		rarity = "relic"

	var identified := true
	if ws.hard_mode_unidentified and (cat == "weapon" or cat == "armour" or cat == "trinket" or cat == "relic"):
		if rarity != "common":
			identified = false

	var uid: int = ws.allocate_uid()
	var it := create_item_by_id(uid, str(picked_def["id"]), data, rarity, identified)
	it.affixes = affixes
	# Slight rarity power boost for weapons
	if it.category == "weapon" and rarity != "common":
		var bonus: int = 1 if rarity == "uncommon" else (2 if rarity == "rare" else 3)
		it.damage_min += bonus
		it.damage_max += bonus + 1
	return it


static func _roll_rarity(rng: RandomNumberGenerator, depth: int, shift: int, balance: Dictionary) -> String:
	var rw: Dictionary = balance.get("rarity_weights", {})
	var entries: Array = [
		{"id": "common", "weight": maxf(10.0, float(rw.get("common", 62)) - depth * 3.0 - shift * 15.0)},
		{"id": "uncommon", "weight": float(rw.get("uncommon", 24)) + depth * 1.5 + shift * 8.0},
		{"id": "rare", "weight": float(rw.get("rare", 10)) + depth * 1.2 + shift * 6.0},
		{"id": "epic", "weight": float(rw.get("epic", 3)) + maxf(0.0, (depth - 3) * 0.8) + shift * 3.0},
	]
	var choice: Dictionary = RngStreams.weighted_pick(rng, entries, "weight")
	return str(choice.get("id", "common"))
