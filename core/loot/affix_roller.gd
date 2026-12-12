class_name AffixRoller
extends RefCounted

## Deterministically rolls affixes for equipment and elite monsters.


static func roll_item_affixes(
	rng: RandomNumberGenerator,
	item_tags: Array[String],
	depth: int,
	count: int,
	all_affixes: Array
) -> Array:
	if count <= 0:
		return []
	var candidates: Array = []
	for af in all_affixes:
		var min_d: int = int(af.get("min_depth", 1))
		var max_d: int = int(af.get("max_depth", 10))
		if depth < min_d or depth > max_d:
			continue
		var af_tags: Array = af.get("tags", [])
		var matches: bool = false
		for t in af_tags:
			if item_tags.has(str(t)):
				matches = true
				break
		if matches:
			candidates.append(af)

	var picked: Array = []
	var used_ids: Dictionary = {}
	var has_prefix := false
	var has_suffix := false

	for _i in range(count):
		var filtered: Array = []
		for c in candidates:
			var cid := str(c["id"])
			if used_ids.has(cid):
				continue
			var kind := str(c.get("kind", "prefix"))
			if count <= 2:
				if kind == "prefix" and has_prefix:
					continue
				if kind == "suffix" and has_suffix:
					continue
			filtered.append(c)
		if filtered.is_empty():
			break
		var choice: Variant = RngStreams.weighted_pick(rng, filtered, "weight")
		if choice == null:
			break
		var ch: Dictionary = choice
		picked.append(ch.duplicate(true))
		used_ids[str(ch["id"])] = true
		if str(ch.get("kind", "prefix")) == "prefix":
			has_prefix = true
		else:
			has_suffix = true
	return picked


static func roll_monster_affixes(rng: RandomNumberGenerator, depth: int, count: int, all_affixes: Array) -> Array:
	if count <= 0:
		return []
	var pool: Array = []
	for af in all_affixes:
		var min_d: int = int(af.get("min_depth", 1))
		var max_d: int = int(af.get("max_depth", 10))
		if depth >= min_d and depth <= max_d and str(af.get("kind", "")) == "prefix":
			pool.append(af)
	var picked: Array = []
	var used: Dictionary = {}
	for _i in range(count):
		var avail: Array = []
		for p in pool:
			if not used.has(str(p["id"])):
				avail.append(p)
		if avail.is_empty():
			break
		var choice: Variant = RngStreams.weighted_pick(rng, avail, "weight")
		if choice == null:
			break
		picked.append((choice as Dictionary).duplicate(true))
		used[str(choice["id"])] = true
	return picked
