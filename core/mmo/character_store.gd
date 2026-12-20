class_name CharacterStore
extends RefCounted

## Server-side per-player character store with atomic writes, 3 rotating backups,
## schema migration, and salted SHA-256 identity token verification.

const SCHEMA_VERSION: int = 2
const MAX_BACKUPS: int = 3
const CLIENT_IDENTITY_PATH: String = "user://identity.json"

var store_dir: String = "user://server_characters"
var _auth_cache: Dictionary = {}  # player_id -> {"salt": String, "hash": String, "legacy_unsalted": bool}
var _write_seq: int = 0
var _active_writes: Dictionary = {}  # player_id -> bool (re-entrancy guard)


func configure(dir_path: String) -> void:
	var clean: String = dir_path.strip_edges()
	if not clean.is_empty():
		store_dir = clean
	_ensure_dir_exists()


func _ensure_dir_exists() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(store_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)


func _abs_char_path(player_id: String, suffix: String = "") -> String:
	var base: String = store_dir.path_join("%s.json%s" % [player_id, suffix])
	return ProjectSettings.globalize_path(base)


static func generate_random_hex(byte_count: int) -> String:
	var cr := Crypto.new()
	var buf: PackedByteArray = cr.generate_random_bytes(maxi(1, byte_count))
	return buf.hex_encode()


static func hash_token(salt: String, token: String) -> String:
	if salt.is_empty():
		return token.sha256_text()
	return ("%s:%s" % [salt, token]).sha256_text()


static func verify_token_hash(salt: String, expected_hash: String, token: String, legacy_unsalted: bool = false) -> bool:
	if expected_hash.is_empty() or token.is_empty():
		return false
	if legacy_unsalted and salt.is_empty():
		return token.sha256_text() == expected_hash
	return hash_token(salt, token) == expected_hash


static func load_or_create_client_identity(identity_path: String = CLIENT_IDENTITY_PATH) -> Dictionary:
	if FileAccess.file_exists(identity_path):
		var f := FileAccess.open(identity_path, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				var d: Dictionary = parsed
				var vres: Dictionary = ServerGuard.validate_identity(d.get("player_id", ""), d.get("token", ""))
				if bool(vres.get("ok", false)):
					return {"player_id": str(d["player_id"]), "token": str(d["token"])}

	var player_id: String = "ew_%s" % generate_random_hex(12)
	var token: String = generate_random_hex(24)
	var ident: Dictionary = {
		"schema_version": 1,
		"player_id": player_id,
		"token": token,
	}
	var abs_target: String = ProjectSettings.globalize_path(identity_path)
	DirAccess.make_dir_recursive_absolute(abs_target.get_base_dir())
	var abs_tmp: String = "%s.%s.tmp" % [abs_target, generate_random_hex(4)]
	var wf := FileAccess.open(abs_tmp, FileAccess.WRITE)
	if wf != null:
		wf.store_string(JSON.stringify(ident, "\t"))
		wf.flush()
		wf.close()
		var err: Error = DirAccess.rename_absolute(abs_tmp, abs_target)
		if err != OK:
			var fallback := FileAccess.open(identity_path, FileAccess.WRITE)
			if fallback != null:
				fallback.store_string(JSON.stringify(ident, "\t"))
				fallback.flush()
				fallback.close()
			if FileAccess.file_exists(abs_tmp):
				DirAccess.remove_absolute(abs_tmp)
	return {"player_id": player_id, "token": token}


func authenticate_or_create(player_id: String, token: String) -> Dictionary:
	var id_check: Dictionary = ServerGuard.validate_identity(player_id, token)
	if not bool(id_check.get("ok", false)):
		return {"ok": false, "reason": str(id_check.get("reason", "invalid_identity"))}

	var existing: Dictionary = load_record(player_id)
	if existing.is_empty():
		var salt: String = generate_random_hex(16)
		var thash: String = hash_token(salt, token)
		_auth_cache[player_id] = {"salt": salt, "hash": thash, "legacy_unsalted": false}
		return {"ok": true, "is_new": true, "character": {}}

	var salt_ex: String = str(existing.get("token_salt", ""))
	var hash_ex: String = str(existing.get("token_hash", ""))
	var is_legacy: bool = bool(existing.get("legacy_unsalted", false))
	if not verify_token_hash(salt_ex, hash_ex, token, is_legacy):
		return {"ok": false, "reason": "invalid_token"}

	# Upgrade legacy unsalted token hash to salted on next save
	if is_legacy or salt_ex.is_empty():
		var new_salt: String = generate_random_hex(16)
		_auth_cache[player_id] = {
			"salt": new_salt,
			"hash": hash_token(new_salt, token),
			"legacy_unsalted": false,
		}
	else:
		_auth_cache[player_id] = {"salt": salt_ex, "hash": hash_ex, "legacy_unsalted": false}

	var char_data: Dictionary = (existing.get("character", {}) as Dictionary).duplicate(true)
	return {"ok": true, "is_new": false, "character": char_data}


func load_record(player_id: String) -> Dictionary:
	var id_check: Dictionary = ServerGuard.validate_identity(player_id, "0123456789abcdef")
	if not bool(id_check.get("ok", false)):
		return {}

	var candidates: Array[String] = [
		_abs_char_path(player_id, ""),
		_abs_char_path(player_id, ".bak1"),
		_abs_char_path(player_id, ".bak2"),
		_abs_char_path(player_id, ".bak3"),
	]
	for path in candidates:
		if not FileAccess.file_exists(path):
			continue
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			continue
		var txt: String = f.get_as_text()
		f.close()
		if txt.strip_edges().is_empty():
			continue
		var jp := JSON.new()
		if jp.parse(txt) != OK:
			continue
		var parsed: Variant = jp.data
		if not (parsed is Dictionary):
			continue
		var rec: Dictionary = parsed
		if not rec.has("character") or not (rec["character"] is Dictionary):
			continue
		return migrate_record(rec)
	return {}


static func migrate_record(raw_rec: Dictionary) -> Dictionary:
	var rec: Dictionary = raw_rec.duplicate(true)
	var ver: int = int(rec.get("schema_version", 1))
	if ver < 2:
		if not rec.has("token_salt") or str(rec.get("token_salt", "")).is_empty():
			rec["token_salt"] = ""
			rec["legacy_unsalted"] = true
		else:
			rec["legacy_unsalted"] = false

		var ch: Dictionary = (rec.get("character", {}) as Dictionary).duplicate(true)
		if not ch.has("talents") or not (ch["talents"] is Dictionary):
			ch["talents"] = {}
		if not ch.has("unspent_talents"):
			ch["unspent_talents"] = 0
		if not ch.has("quests") or not (ch["quests"] is Dictionary):
			ch["quests"] = {}
		if not ch.has("weapon_upgrade"):
			ch["weapon_upgrade"] = 0
		if not ch.has("armour_upgrade"):
			ch["armour_upgrade"] = 0
		if not ch.has("gold"):
			ch["gold"] = int(raw_rec.get("gold", 50))
		if not ch.has("player_core") or not (ch["player_core"] is Dictionary):
			ch["player_core"] = {}
		var pc: Dictionary = ch["player_core"]
		if raw_rec.has("legacy_level") and not pc.has("level"):
			pc["level"] = int(raw_rec["legacy_level"])
		ch["player_core"] = pc
		ch["zone_id"] = _sanitize_saved_zone(str(ch.get("zone_id", "emberwatch_hub")))
		rec["character"] = ch
		rec["schema_version"] = SCHEMA_VERSION
	else:
		var ch2: Dictionary = (rec.get("character", {}) as Dictionary).duplicate(true)
		ch2["zone_id"] = _sanitize_saved_zone(str(ch2.get("zone_id", "emberwatch_hub")))
		rec["character"] = ch2
		rec["legacy_unsalted"] = false
	return rec


static func _sanitize_saved_zone(zid: String) -> String:
	if zid.is_empty() or zid.begins_with("rift_"):
		return "emberwatch_hub"
	return zid


static func extract_authoritative_character(ps: MMOPlayerState) -> Dictionary:
	var me: Dictionary = ps.to_me_dict()
	me["zone_id"] = _sanitize_saved_zone(str(me.get("zone_id", "emberwatch_hub")))
	me.erase("rift")
	me.erase("party_id")
	me.erase("ak")
	return me


func save_player_state(ps: MMOPlayerState) -> bool:
	if ps == null or ps.player_id.is_empty():
		return false
	return save_character_dict(ps.player_id, extract_authoritative_character(ps))


func save_character_dict(player_id: String, char_dict: Dictionary, raw_token_for_new: String = "") -> bool:
	var id_check: Dictionary = ServerGuard.validate_identity(player_id, "0123456789abcdef")
	if not bool(id_check.get("ok", false)):
		return false
	if bool(_active_writes.get(player_id, false)):
		return false
	_active_writes[player_id] = true

	_ensure_dir_exists()
	var auth: Dictionary = _auth_cache.get(player_id, {})
	if auth.is_empty():
		var on_disk: Dictionary = load_record(player_id)
		if not on_disk.is_empty():
			auth = {
				"salt": str(on_disk.get("token_salt", "")),
				"hash": str(on_disk.get("token_hash", "")),
				"legacy_unsalted": bool(on_disk.get("legacy_unsalted", false)),
			}
		elif not raw_token_for_new.is_empty():
			var salt: String = generate_random_hex(16)
			auth = {"salt": salt, "hash": hash_token(salt, raw_token_for_new), "legacy_unsalted": false}
		if not auth.is_empty():
			_auth_cache[player_id] = auth

	var clean_char: Dictionary = char_dict.duplicate(true)
	clean_char["zone_id"] = _sanitize_saved_zone(str(clean_char.get("zone_id", "emberwatch_hub")))

	var payload: Dictionary = {
		"schema_version": SCHEMA_VERSION,
		"player_id": player_id,
		"token_salt": str(auth.get("salt", "")),
		"token_hash": str(auth.get("hash", "")),
		"updated_at_unix": int(Time.get_unix_time_from_system()),
		"character": clean_char,
	}

	var ok: bool = _atomic_write_with_backups(player_id, JSON.stringify(payload, "\t"))
	_active_writes.erase(player_id)
	return ok


func _atomic_write_with_backups(player_id: String, json_text: String) -> bool:
	var target: String = _abs_char_path(player_id, "")
	_write_seq += 1
	var tmp_path: String = _abs_char_path(player_id, ".%d.tmp" % _write_seq)

	var wf := FileAccess.open(tmp_path, FileAccess.WRITE)
	if wf == null:
		return false
	wf.store_string(json_text)
	wf.flush()
	wf.close()

	# Rotate backups .bak2 -> .bak3, .bak1 -> .bak2, current -> .bak1
	if FileAccess.file_exists(target):
		var oldest: String = _abs_char_path(player_id, ".bak%d" % MAX_BACKUPS)
		if FileAccess.file_exists(oldest):
			DirAccess.remove_absolute(oldest)
		for idx in range(MAX_BACKUPS - 1, 0, -1):
			var src_b: String = _abs_char_path(player_id, ".bak%d" % idx)
			var dst_b: String = _abs_char_path(player_id, ".bak%d" % (idx + 1))
			if FileAccess.file_exists(src_b):
				DirAccess.rename_absolute(src_b, dst_b)
		var bak1: String = _abs_char_path(player_id, ".bak1")
		DirAccess.rename_absolute(target, bak1)

	var ren_err: Error = DirAccess.rename_absolute(tmp_path, target)
	if ren_err != OK:
		var direct := FileAccess.open(target, FileAccess.WRITE)
		if direct != null:
			direct.store_string(json_text)
			direct.flush()
			direct.close()
			if FileAccess.file_exists(tmp_path):
				DirAccess.remove_absolute(tmp_path)
			return true
		if FileAccess.file_exists(tmp_path):
			DirAccess.remove_absolute(tmp_path)
		return false
	return true
