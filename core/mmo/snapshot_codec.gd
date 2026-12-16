class_name SnapshotCodec
extends RefCounted

## Delta-snapshot encoder and decoder with quantised integer positions and baseline diffing.

const ENTITY_LIST_KEYS := ["players", "monsters", "projectiles", "telegraphs", "loot_bags"]


static func compute_delta(prev_snap: Dictionary, curr_snap: Dictionary, seq: int, base_seq: int) -> Dictionary:
	var out: Dictionary = {
		"full": 0,
		"q": seq,
		"b": base_seq,
		"t": int(curr_snap.get("t", 0)),
		"zone_id": str(curr_snap.get("zone_id", "")),
	}

	for key in ENTITY_LIST_KEYS:
		var prev_arr: Array = prev_snap.get(key, [])
		var curr_arr: Array = curr_snap.get(key, [])
		var diff: Dictionary = _diff_entity_array(prev_arr, curr_arr)
		if not (diff["u"] as Array).is_empty() or not (diff["r"] as Array).is_empty():
			out[key] = diff

	var prev_me: Dictionary = prev_snap.get("me", {})
	var curr_me: Dictionary = curr_snap.get("me", {})
	var me_delta: Dictionary = _diff_me(prev_me, curr_me)
	if not me_delta.is_empty():
		out["me_delta"] = me_delta

	return out


static func _diff_entity_array(prev_arr: Array, curr_arr: Array) -> Dictionary:
	var prev_by_id: Dictionary = {}
	for e_v in prev_arr:
		var e: Dictionary = e_v
		prev_by_id[int(e.get("i", e.get("id", 0)))] = e

	var updates: Array = []
	var seen_ids: Dictionary = {}
	for c_v in curr_arr:
		var c: Dictionary = c_v
		var eid: int = int(c.get("i", c.get("id", 0)))
		seen_ids[eid] = true
		if not prev_by_id.has(eid):
			updates.append(c.duplicate(true))
		else:
			var p: Dictionary = prev_by_id[eid]
			var patch: Dictionary = {"i": eid}
			var changed := false
			for fk in c.keys():
				var new_val: Variant = c[fk]
				if not p.has(fk) or p[fk] != new_val:
					patch[fk] = new_val
					changed = true
			if changed:
				updates.append(patch)

	var removed: Array = []
	for pid_v in prev_by_id.keys():
		if not seen_ids.has(int(pid_v)):
			removed.append(int(pid_v))

	return {"u": updates, "r": removed}


static func _diff_me(prev_me: Dictionary, curr_me: Dictionary) -> Dictionary:
	if curr_me.is_empty():
		return {}
	if prev_me.is_empty():
		return curr_me.duplicate(true)
	var patch: Dictionary = {}
	for k in curr_me.keys():
		var nv: Variant = curr_me[k]
		if not prev_me.has(k) or prev_me[k] != nv:
			patch[k] = nv
	return patch


static func apply_packet(current_state: Dictionary, pkt: Dictionary) -> Dictionary:
	if int(pkt.get("full", 1)) == 1 or current_state.is_empty():
		return pkt.duplicate(true)

	if str(pkt.get("zone_id", "")) != str(current_state.get("zone_id", "")):
		return current_state

	var next_state: Dictionary = {
		"full": 1,
		"q": int(pkt.get("q", current_state.get("q", 0))),
		"t": int(pkt.get("t", current_state.get("t", 0))),
		"zone_id": str(pkt.get("zone_id", current_state.get("zone_id", ""))),
	}

	for key in ENTITY_LIST_KEYS:
		var prev_arr: Array = current_state.get(key, [])
		if not pkt.has(key):
			next_state[key] = prev_arr.duplicate(true)
			continue
		var diff: Dictionary = pkt[key]
		next_state[key] = _apply_entity_diff(prev_arr, diff)

	var me_merged: Dictionary = (current_state.get("me", {}) as Dictionary).duplicate(true)
	if pkt.has("me_delta"):
		var md: Dictionary = pkt["me_delta"]
		for k in md.keys():
			me_merged[k] = md[k]
	elif pkt.has("me"):
		me_merged = (pkt["me"] as Dictionary).duplicate(true)
	next_state["me"] = me_merged
	return next_state


static func _apply_entity_diff(prev_arr: Array, diff: Dictionary) -> Array:
	var by_id: Dictionary = {}
	for e_v in prev_arr:
		var e: Dictionary = e_v
		var eid: int = int(e.get("i", e.get("id", 0)))
		by_id[eid] = e.duplicate(true)

	for rem_v in diff.get("r", []):
		by_id.erase(int(rem_v))

	for u_v in diff.get("u", []):
		var u: Dictionary = u_v
		var eid: int = int(u.get("i", u.get("id", 0)))
		if by_id.has(eid):
			var merged: Dictionary = by_id[eid]
			for fk in u.keys():
				merged[fk] = u[fk]
		else:
			by_id[eid] = u.duplicate(true)

	var res: Array = []
	for k in by_id.keys():
		res.append(by_id[k])
	res.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("i", 0)) < int(b.get("i", 0))
	)
	return res
