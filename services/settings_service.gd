extends Node

## Manages user preferences (audio, haptics, colour-blind accent, UI scale, left-handed mode).

const SETTINGS_PATH := "user://settings.json"

signal settings_changed

var sfx_enabled: bool = true
var drone_enabled: bool = true
var haptics_enabled: bool = true
var accent_mode: String = "crimson" # crimson, amber, cyan (colour-blind safe)
var ui_scale: float = 1.0
var left_handed: bool = false
var hard_mode_unidentified: bool = false
var dither_enabled: bool = true
var touch_controls_mode: String = "auto" # auto, on, off
var quality_preset: String = "high" # low, medium, high
var sfx_volume: float = 0.85
var music_volume: float = 0.70


func is_touch_controls_enabled() -> bool:
	if touch_controls_mode == "on":
		return true
	if touch_controls_mode == "off":
		return false
	return DisplayServer.is_touchscreen_available()


func _ready() -> void:
	load_settings()


func get_accent_color() -> Color:
	match accent_mode:
		"amber":
			return Color(0.95, 0.65, 0.12, 1.0)
		"cyan":
			return Color(0.22, 0.78, 0.96, 1.0)
		_:
			return Color(0.90, 0.22, 0.22, 1.0)


func save_settings() -> void:
	var payload := {
		"version": 1,
		"sfx_enabled": sfx_enabled,
		"drone_enabled": drone_enabled,
		"haptics_enabled": haptics_enabled,
		"accent_mode": accent_mode,
		"ui_scale": ui_scale,
		"left_handed": left_handed,
		"hard_mode_unidentified": hard_mode_unidentified,
		"dither_enabled": dither_enabled,
		"touch_controls_mode": touch_controls_mode,
		"quality_preset": quality_preset,
		"sfx_volume": sfx_volume,
		"music_volume": music_volume,
	}
	var tmp := SETTINGS_PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload, "\t"))
		f.flush()
		f.close()
		DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(SETTINGS_PATH))
	settings_changed.emit()


func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var txt := FileAccess.get_file_as_string(SETTINGS_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed
	sfx_enabled = bool(d.get("sfx_enabled", true))
	drone_enabled = bool(d.get("drone_enabled", true))
	haptics_enabled = bool(d.get("haptics_enabled", true))
	accent_mode = str(d.get("accent_mode", "crimson"))
	ui_scale = clampf(float(d.get("ui_scale", 1.0)), 0.85, 1.25)
	left_handed = bool(d.get("left_handed", false))
	hard_mode_unidentified = bool(d.get("hard_mode_unidentified", false))
	dither_enabled = bool(d.get("dither_enabled", true))
	var tc := str(d.get("touch_controls_mode", "auto"))
	touch_controls_mode = tc if tc in ["auto", "on", "off"] else "auto"
	var qp := str(d.get("quality_preset", "high"))
	quality_preset = qp if qp in ["low", "medium", "high"] else "high"
	sfx_volume = clampf(float(d.get("sfx_volume", 0.85)), 0.0, 1.0)
	music_volume = clampf(float(d.get("music_volume", 0.70)), 0.0, 1.0)
