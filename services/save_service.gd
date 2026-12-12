extends Node

## Atomic JSON save service for active run state and meta-progression profile.

const RUN_SAVE_PATH := "user://active_run.json"
const PROFILE_SAVE_PATH := "user://profile.json"
const MMO_CHAR_PATH := "user://mmo_character.json"
const SCHEMA_VERSION := 1


func has_mmo_character() -> bool:
	return FileAccess.file_exists(MMO_CHAR_PATH)


func save_mmo_character(me_data: Dictionary) -> bool:
	if me_data.is_empty():
		return false
	var payload := {
		"version": SCHEMA_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"character": me_data,
	}
	return _atomic_write_json(MMO_CHAR_PATH, payload)


func load_mmo_character() -> Dictionary:
	if not FileAccess.file_exists(MMO_CHAR_PATH):
		return {}
	var txt := FileAccess.get_file_as_string(MMO_CHAR_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return {}
	return (parsed as Dictionary).get("character", {})


func has_active_run() -> bool:
	return FileAccess.file_exists(RUN_SAVE_PATH)


func save_run(ws: WorldState) -> bool:
	if ws == null or ws.run_ended:
		clear_active_run()
		return true
	var payload := {
		"version": SCHEMA_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"world": ws.to_dict(),
	}
	return _atomic_write_json(RUN_SAVE_PATH, payload)


func load_run() -> WorldState:
	if not FileAccess.file_exists(RUN_SAVE_PATH):
		return null
	var txt := FileAccess.get_file_as_string(RUN_SAVE_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return null
	var d := _migrate_run(parsed as Dictionary)
	if not d.has("world"):
		return null
	return WorldState.from_dict(d["world"])


func clear_active_run() -> void:
	if FileAccess.file_exists(RUN_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(RUN_SAVE_PATH))


func load_profile() -> Dictionary:
	if not FileAccess.file_exists(PROFILE_SAVE_PATH):
		return _default_profile()
	var txt := FileAccess.get_file_as_string(PROFILE_SAVE_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return _default_profile()
	return _migrate_profile(parsed as Dictionary)


func save_profile(profile: Dictionary) -> bool:
	profile["version"] = SCHEMA_VERSION
	return _atomic_write_json(PROFILE_SAVE_PATH, profile)


func _default_profile() -> Dictionary:
	return {
		"version": SCHEMA_VERSION,
		"embers": 0,
		"unlocked_classes": ["warden", "rogue"],
		"total_runs": 0,
		"victories": 0,
		"best_depth": 0,
		"total_kills": 0,
		"journal_entries": [],
	}


func _migrate_run(d: Dictionary) -> Dictionary:
	var ver: int = int(d.get("version", 1))
	if ver < SCHEMA_VERSION:
		d["version"] = SCHEMA_VERSION
	return d


func _migrate_profile(d: Dictionary) -> Dictionary:
	var def := _default_profile()
	for k in def.keys():
		if not d.has(k):
			d[k] = def[k]
	d["version"] = SCHEMA_VERSION
	return d


func _atomic_write_json(user_path: String, payload: Dictionary) -> bool:
	var tmp_path := user_path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		push_error("SaveService: failed to open %s" % tmp_path)
		return false
	f.store_string(JSON.stringify(payload))
	f.flush()
	f.close()
	var abs_tmp := ProjectSettings.globalize_path(tmp_path)
	var abs_dst := ProjectSettings.globalize_path(user_path)
	var err := DirAccess.rename_absolute(abs_tmp, abs_dst)
	if err != OK:
		# Fallback if destination locked on some platforms
		var f2 := FileAccess.open(user_path, FileAccess.WRITE)
		if f2 == null:
			return false
		f2.store_string(JSON.stringify(payload))
		f2.flush()
		f2.close()
	return true
