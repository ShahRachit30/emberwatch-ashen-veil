class_name ServerGuard
extends RefCounted

## Input validation, sanitization, and token-bucket per-peer rate limiting for MMO RPCs.

const PROTOCOL_VERSION: int = 2
const ALLOWED_INV_KINDS := ["equip", "unequip", "rotate", "move", "auto_pack", "use"]
const ALLOWED_EQ_SLOTS := ["weapon", "armour", "trinket_1", "trinket_2"]
const ALLOWED_NPC_KINDS := [
	"accept_quest", "turnin_quest", "buy_potion",
	"upgrade_weapon", "upgrade_armour", "sell_bag", "switch_class",
	"enter_rift", "leave_rift", "join_party", "leave_party",
	"socket_gem", "choose_talent", "onboarding_update"
]

var _rate_cfg: Dictionary = {}
var _buckets: Dictionary = {} # peer_id -> {channel -> {"tokens": float, "last": float}}
var _ip_hello_buckets: Dictionary = {} # ip -> {"tokens": float, "last": float}
var _violations: Dictionary = {} # peer_id -> int
var _max_violations: int = 25


func configure(mmo_balance: Dictionary) -> void:
	_rate_cfg = mmo_balance.get("rate_limits", {}).duplicate(true)
	_max_violations = int(_rate_cfg.get("max_violations_before_kick", 25))


func clear_peer(peer_id: int) -> void:
	_buckets.erase(peer_id)
	_violations.erase(peer_id)


func consume_rate(peer_id: int, channel: String, now_sec: float) -> bool:
	if not _rate_cfg.has(channel):
		return true
	var cfg: Dictionary = _rate_cfg[channel]
	var cap: float = maxf(1.0, float(cfg.get("capacity", 10.0)))
	var refill: float = maxf(0.1, float(cfg.get("refill_per_sec", 5.0)))
	var cost: float = maxf(0.1, float(cfg.get("cost", 1.0)))

	if not _buckets.has(peer_id):
		_buckets[peer_id] = {}
	var peer_buckets: Dictionary = _buckets[peer_id]
	if not peer_buckets.has(channel):
		peer_buckets[channel] = {"tokens": cap, "last": now_sec}

	var b: Dictionary = peer_buckets[channel]
	var dt: float = maxf(0.0, now_sec - float(b["last"]))
	var tokens: float = minf(cap, float(b["tokens"]) + dt * refill)
	b["last"] = now_sec
	if tokens < cost:
		b["tokens"] = tokens
		_violations[peer_id] = int(_violations.get(peer_id, 0)) + 1
		return false
	b["tokens"] = tokens - cost
	return true


func consume_hello_rate(peer_id: int, peer_ip: String, now_sec: float) -> bool:
	if not consume_rate(peer_id, "hello", now_sec):
		return false
	if peer_ip.is_empty():
		return true
	var cfg: Dictionary = _rate_cfg.get("hello_ip", {"capacity": 8.0, "refill_per_sec": 0.5, "cost": 1.0})
	var cap: float = maxf(1.0, float(cfg.get("capacity", 8.0)))
	var refill: float = maxf(0.05, float(cfg.get("refill_per_sec", 0.5)))
	var cost: float = maxf(0.1, float(cfg.get("cost", 1.0)))
	if not _ip_hello_buckets.has(peer_ip):
		if _ip_hello_buckets.size() >= 512:
			_ip_hello_buckets.clear()
		_ip_hello_buckets[peer_ip] = {"tokens": cap, "last": now_sec}
	var b: Dictionary = _ip_hello_buckets[peer_ip]
	var dt: float = maxf(0.0, now_sec - float(b["last"]))
	var tokens: float = minf(cap, float(b["tokens"]) + dt * refill)
	b["last"] = now_sec
	if tokens < cost:
		b["tokens"] = tokens
		_violations[peer_id] = int(_violations.get(peer_id, 0)) + 1
		return false
	b["tokens"] = tokens - cost
	return true


func record_violation(peer_id: int) -> void:
	_violations[peer_id] = int(_violations.get(peer_id, 0)) + 1


func get_violations(peer_id: int) -> int:
	return int(_violations.get(peer_id, 0))


func should_kick(peer_id: int) -> bool:
	return peer_id != 1 and get_violations(peer_id) >= _max_violations


static func format_hello_rejection(reason_code: String, expected_proto: int = PROTOCOL_VERSION) -> String:
	match reason_code:
		"protocol_mismatch":
			return "Protocol version mismatch (server requires v%d). Please update your client." % expected_proto
		"server_full":
			return "Server is currently full. Please try again shortly."
		"invalid_token":
			return "Character identity check failed (secret token mismatch)."
		"hello_rate_limited":
			return "Too many login attempts from your address. Please wait a moment."
		"kicked_rate_limit":
			return "Disconnected by server: rate limit exceeded."
		"invalid_class_id":
			return "Selected hero class is not supported by this server."
		"duplicate_registration":
			return "Already registered on this connection."
		_:
			return "Connection rejected by server (%s)." % reason_code


static func sanitize_player_name(raw_name: Variant, peer_id: int, max_len: int = 16) -> String:
	if not (raw_name is String):
		return "Hero_%d" % peer_id
	var bounded: String = (raw_name as String).substr(0, maxi(64, max_len * 4))
	var trimmed: String = bounded.strip_edges()
	var out: String = ""
	var prev_space: bool = false
	for i in range(trimmed.length()):
		var code: int = trimmed.unicode_at(i)
		var is_upper: bool = code >= 65 and code <= 90
		var is_lower: bool = code >= 97 and code <= 122
		var is_digit: bool = code >= 48 and code <= 57
		var is_sep: bool = code == 45 or code == 95 # '-' or '_'
		var is_space: bool = code == 32
		if is_upper or is_lower or is_digit or is_sep:
			out += char(code)
			prev_space = false
		elif is_space and not out.is_empty() and not prev_space:
			out += " "
			prev_space = true
		if out.length() >= max_len:
			break
	out = out.strip_edges()
	if out.is_empty():
		return "Hero_%d" % peer_id
	return out


static func _is_safe_token_chars(s: String) -> bool:
	for i in range(s.length()):
		var c: int = s.unicode_at(i)
		var is_upper: bool = c >= 65 and c <= 90
		var is_lower: bool = c >= 97 and c <= 122
		var is_digit: bool = c >= 48 and c <= 57
		var is_sep: bool = c == 45 or c == 95
		if not (is_upper or is_lower or is_digit or is_sep):
			return false
	return true


static func validate_identity(player_id: Variant, token: Variant) -> Dictionary:
	if not (player_id is String) or not (token is String):
		return {"ok": false, "reason": "invalid_identity_type"}
	var pid: String = str(player_id)
	var tok: String = str(token)
	if pid.length() < 8 or pid.length() > 64 or not _is_safe_token_chars(pid):
		return {"ok": false, "reason": "invalid_player_id_format"}
	if tok.length() < 16 or tok.length() > 128 or not _is_safe_token_chars(tok):
		return {"ok": false, "reason": "invalid_token_format"}
	return {"ok": true, "player_id": pid, "token": tok}


static func validate_hello(
	players: Dictionary,
	peer_id: int,
	raw_name: Variant,
	class_id: Variant,
	data: GameData,
	max_len: int = 16,
	raw_player_id: Variant = "",
	raw_token: Variant = "",
	require_identity: bool = false
) -> Dictionary:
	if players.has(peer_id):
		return {"ok": false, "reason": "duplicate_registration"}
	if not (class_id is String) or not data.classes.has(str(class_id)):
		return {"ok": false, "reason": "invalid_class_id"}
	var has_ident_input: bool = not (raw_player_id is String and str(raw_player_id).is_empty() and raw_token is String and str(raw_token).is_empty())
	var clean_pid: String = ""
	var clean_tok: String = ""
	if require_identity or has_ident_input:
		var id_res: Dictionary = validate_identity(raw_player_id, raw_token)
		if not bool(id_res.get("ok", false)):
			return id_res
		clean_pid = str(id_res["player_id"])
		clean_tok = str(id_res["token"])
	var clean_name: String = sanitize_player_name(raw_name, peer_id, max_len)
	return {"ok": true, "name": clean_name, "class_id": str(class_id), "player_id": clean_pid, "token": clean_tok}


static func is_finite_vec2(v: Variant) -> bool:
	if not (v is Vector2):
		return false
	var vec: Vector2 = v
	return is_finite(vec.x) and is_finite(vec.y)


static func validate_input(
	move_vec: Variant,
	aim_pos: Variant,
	cast_slot: Variant,
	player_pos: Vector2,
	max_aim_dist: float
) -> Dictionary:
	if not is_finite_vec2(move_vec) or not is_finite_vec2(aim_pos):
		return {"ok": false, "reason": "non_finite_vector"}
	if not (cast_slot is int):
		return {"ok": false, "reason": "invalid_cast_slot_type"}
	var slot_i: int = int(cast_slot)
	if slot_i < -1 or slot_i > 4:
		return {"ok": false, "reason": "cast_slot_out_of_range"}

	var mv: Vector2 = (move_vec as Vector2).limit_length(1.0)
	var ap: Vector2 = aim_pos as Vector2
	var delta: Vector2 = ap - player_pos
	if delta.length() > max_aim_dist:
		ap = player_pos + delta.limit_length(max_aim_dist)

	return {"ok": true, "move_vec": mv, "aim_pos": ap, "cast_slot": slot_i}


static func _as_valid_int(val: Variant) -> Dictionary:
	if val is int:
		return {"ok": true, "val": int(val)}
	if val is float:
		var f: float = float(val)
		if is_finite(f) and f == floor(f) and absf(f) < 1e9:
			return {"ok": true, "val": int(f)}
	return {"ok": false, "val": 0}


static func validate_inventory_action(act: Variant, core: Player) -> Dictionary:
	if not (act is Dictionary):
		return {"ok": false, "reason": "not_a_dict"}
	var d: Dictionary = act
	var kind_v: Variant = d.get("kind", null)
	if not (kind_v is String):
		return {"ok": false, "reason": "missing_kind"}
	var kind: String = str(kind_v)
	if not ALLOWED_INV_KINDS.has(kind):
		return {"ok": false, "reason": "unknown_kind"}

	match kind:
		"auto_pack":
			return {"ok": true, "kind": kind}
		"equip":
			var uid_res := _as_valid_int(d.get("uid", null))
			if not bool(uid_res["ok"]):
				return {"ok": false, "reason": "invalid_uid"}
			var uid: int = int(uid_res["val"])
			if not core.inventory.items_by_uid.has(uid):
				return {"ok": false, "reason": "item_not_in_bag"}
			var it: ItemInstance = core.inventory.items_by_uid[uid]
			if it.slot != "weapon" and it.slot != "armour" and it.slot != "trinket":
				return {"ok": false, "reason": "item_not_equippable"}
			var req_slot_v: Variant = d.get("slot", "")
			if not (req_slot_v is String):
				return {"ok": false, "reason": "invalid_slot_type"}
			var req_slot: String = str(req_slot_v)
			if not req_slot.is_empty():
				if not ALLOWED_EQ_SLOTS.has(req_slot):
					return {"ok": false, "reason": "invalid_target_slot"}
				if it.slot == "trinket" and req_slot != "trinket_1" and req_slot != "trinket_2":
					return {"ok": false, "reason": "slot_mismatch"}
				if it.slot != "trinket" and req_slot != it.slot:
					return {"ok": false, "reason": "slot_mismatch"}
			return {"ok": true, "kind": kind, "uid": uid, "slot": req_slot}
		"unequip":
			var slot_v: Variant = d.get("slot", null)
			if not (slot_v is String) or not ALLOWED_EQ_SLOTS.has(str(slot_v)):
				return {"ok": false, "reason": "invalid_slot"}
			var slot_s: String = str(slot_v)
			var prev: ItemInstance = core.equipment.get(slot_s, null)
			if prev == null:
				return {"ok": false, "reason": "slot_empty"}
			var fit := core.inventory.find_first_fit(prev)
			if not bool(fit.get("ok", false)):
				return {"ok": false, "reason": "bag_full"}
			return {"ok": true, "kind": kind, "slot": slot_s}
		"rotate":
			var uid_res := _as_valid_int(d.get("uid", null))
			if not bool(uid_res["ok"]):
				return {"ok": false, "reason": "invalid_uid"}
			var uid: int = int(uid_res["val"])
			if not core.inventory.items_by_uid.has(uid):
				return {"ok": false, "reason": "item_not_in_bag"}
			return {"ok": true, "kind": kind, "uid": uid}
		"move":
			var uid_res := _as_valid_int(d.get("uid", null))
			var x_res := _as_valid_int(d.get("x", null))
			var y_res := _as_valid_int(d.get("y", null))
			if not bool(uid_res["ok"]) or not bool(x_res["ok"]) or not bool(y_res["ok"]):
				return {"ok": false, "reason": "invalid_move_coords"}
			var uid: int = int(uid_res["val"])
			var gx: int = int(x_res["val"])
			var gy: int = int(y_res["val"])
			if gx < 0 or gx >= InventoryGrid.WIDTH or gy < 0 or gy >= InventoryGrid.HEIGHT:
				return {"ok": false, "reason": "coords_out_of_bounds"}
			if not core.inventory.items_by_uid.has(uid):
				return {"ok": false, "reason": "item_not_in_bag"}
			var it: ItemInstance = core.inventory.items_by_uid[uid]
			var rot_v: Variant = d.get("rot", it.rotation)
			var rot_res := _as_valid_int(rot_v)
			if not bool(rot_res["ok"]):
				return {"ok": false, "reason": "invalid_rotation"}
			var rot: int = posmod(int(rot_res["val"]), 4)
			if not core.inventory.can_place(it, Vector2i(gx, gy), rot, uid):
				return {"ok": false, "reason": "placement_blocked"}
			return {"ok": true, "kind": kind, "uid": uid, "x": gx, "y": gy, "rot": rot}
		"use":
			var uid_res := _as_valid_int(d.get("uid", null))
			if not bool(uid_res["ok"]):
				return {"ok": false, "reason": "invalid_uid"}
			var uid: int = int(uid_res["val"])
			if not core.inventory.items_by_uid.has(uid):
				return {"ok": false, "reason": "item_not_in_bag"}
			var it: ItemInstance = core.inventory.items_by_uid[uid]
			if it.category != "consumable":
				return {"ok": false, "reason": "not_consumable"}
			return {"ok": true, "kind": kind, "uid": uid}
	return {"ok": false, "reason": "unreachable"}


static func validate_npc_action(
	act: Variant,
	ps: MMOPlayerState,
	zones: Dictionary,
	data: GameData,
	npc_range_px: float
) -> Dictionary:
	if not (act is Dictionary):
		return {"ok": false, "reason": "not_a_dict"}
	if ps == null or not ps.alive:
		return {"ok": false, "reason": "player_dead"}
	var d: Dictionary = act
	var kind_v: Variant = d.get("kind", null)
	if not (kind_v is String):
		return {"ok": false, "reason": "missing_kind"}
	var kind: String = str(kind_v)
	if not ALLOWED_NPC_KINDS.has(kind):
		return {"ok": false, "reason": "unknown_kind"}

	var required_role := "vendor"
	if kind == "accept_quest" or kind == "turnin_quest":
		required_role = "quest"
		var qid_v: Variant = d.get("quest_id", null)
		if not (qid_v is String) or not data.quests.has(str(qid_v)):
			return {"ok": false, "reason": "invalid_quest_id"}
	elif kind == "switch_class":
		required_role = "trainer"
		var cid_v: Variant = d.get("class_id", null)
		if not (cid_v is String) or not data.classes.has(str(cid_v)):
			return {"ok": false, "reason": "invalid_class_id"}
	elif kind == "join_party":
		var pc_v: Variant = d.get("party_code", "")
		if not (pc_v is String) or str(pc_v).strip_edges().is_empty():
			return {"ok": false, "reason": "invalid_party_code"}
		return {"ok": true, "kind": kind, "raw": d}
	elif kind == "leave_party" or kind == "leave_rift":
		return {"ok": true, "kind": kind, "raw": d}
	elif kind == "choose_talent":
		var tid_v: Variant = d.get("talent_id", null)
		if not (tid_v is String) or not StatusSystem.TALENT_DEFS.has(str(tid_v)):
			return {"ok": false, "reason": "invalid_talent_id"}
		return {"ok": true, "kind": kind, "raw": d}
	elif kind == "onboarding_update":
		var st_res := _as_valid_int(d.get("step", 0))
		if not bool(st_res["ok"]):
			return {"ok": false, "reason": "invalid_onboarding_step"}
		if d.has("completed") and not (d["completed"] is bool):
			return {"ok": false, "reason": "invalid_onboarding_completed"}
		if d.has("skipped") and not (d["skipped"] is bool):
			return {"ok": false, "reason": "invalid_onboarding_skipped"}
		return {"ok": true, "kind": kind, "raw": d}
	elif kind == "socket_gem":
		required_role = "vendor"
		var sl_v: Variant = d.get("slot", null)
		var gem_v: Variant = d.get("gem_id", null)
		if not (sl_v is String) or not (str(sl_v) in ["weapon", "armour"]):
			return {"ok": false, "reason": "invalid_socket_slot"}
		if not (gem_v is String) or not (str(gem_v) in ["ruby_shard", "onyx_ward", "sapphire_spark"]):
			return {"ok": false, "reason": "invalid_gem_id"}
	elif kind == "enter_rift":
		if d.has("seed") and not bool(_as_valid_int(d["seed"])["ok"]):
			return {"ok": false, "reason": "invalid_rift_seed"}
		if d.has("floors") and not bool(_as_valid_int(d["floors"])["ok"]):
			return {"ok": false, "reason": "invalid_rift_floors"}
		if d.has("daily") and not (d["daily"] is bool):
			return {"ok": false, "reason": "invalid_rift_daily"}
		var zid_r: String = ps.zone_id
		if not zones.has(zid_r):
			return {"ok": false, "reason": "invalid_zone"}
		var r_def: Dictionary = zones[zid_r].get("def", {})
		var p_pos: Vector2 = ps.pos
		var near_rift := false
		for pt_v in r_def.get("portals", []):
			var pt: Dictionary = pt_v
			if str(pt.get("type", "")) == "rift":
				var pp: Array = pt.get("pos", [0, 0])
				var pw := Vector2((float(pp[0]) + 0.5) * MMOZoneBuilder.TILE_PX, (float(pp[1]) + 0.5) * MMOZoneBuilder.TILE_PX)
				if (pw - p_pos).length() <= npc_range_px:
					near_rift = true
					break
		if not near_rift:
			return {"ok": false, "reason": "rift_portal_out_of_range"}
		return {"ok": true, "kind": kind, "raw": d}

	# Verify zone has matching NPC within interaction range
	var zid: String = ps.zone_id
	if not zones.has(zid):
		return {"ok": false, "reason": "invalid_zone"}
	var zdef: Dictionary = zones[zid].get("def", {})
	var ppos: Vector2 = ps.pos
	var found_near := false
	for npc in zdef.get("npcs", []):
		if str(npc.get("role", "")) != required_role:
			continue
		var np: Array = npc.get("pos", [0, 0])
		var n_world := Vector2((float(np[0]) + 0.5) * MMOZoneBuilder.TILE_PX, (float(np[1]) + 0.5) * MMOZoneBuilder.TILE_PX)
		if (n_world - ppos).length() <= npc_range_px:
			found_near = true
			break
	if not found_near:
		return {"ok": false, "reason": "npc_out_of_range"}

	return {"ok": true, "kind": kind, "raw": d}
