extends Node

## Manages user preferences (audio, haptics, colour-blind accent, UI scale, left-handed mode).

const SETTINGS_PATH := "user://settings.json"

signal settings_changed
signal replay_tutorial_requested

var sfx_enabled: bool = true
var drone_enabled: bool = true
var haptics_enabled: bool = true
var accent_mode: String = "crimson" # crimson, amber, cyan (colour-blind safe)
var color_palette: String = "default" # default, deuteranopia, protanopia, tritanopia
var reduce_flashing: bool = false
var reduce_screen_shake: bool = false
var high_contrast_hud: bool = false
var ui_scale: float = 1.0 # 1.0, 1.25, 1.5, 2.0
var damage_number_scale: float = 1.0 # 0.85, 1.0, 1.35, 1.75
var touch_btn_scale: float = 1.0 # 1.0, 1.25, 1.45
var touch_btn_opacity: float = 0.85
var language: String = "en" # en, es
var debug_overlay_enabled: bool = false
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


func get_accessibility_palette() -> Dictionary:
	return AccessibilityPalette.for_mode(color_palette)


func get_accent_color() -> Color:
	if color_palette != "default":
		return get_accessibility_palette().get("accent", Color(0.95, 0.65, 0.12, 1.0))
	match accent_mode:
		"amber":
			return Color(0.95, 0.65, 0.12, 1.0)
		"cyan":
			return Color(0.22, 0.78, 0.96, 1.0)
		_:
			return Color(0.90, 0.22, 0.22, 1.0)


func save_settings() -> void:
	TranslationServer.set_locale(language)
	var payload := {
		"version": 2,
		"sfx_enabled": sfx_enabled,
		"drone_enabled": drone_enabled,
		"haptics_enabled": haptics_enabled,
		"accent_mode": accent_mode,
		"color_palette": color_palette,
		"reduce_flashing": reduce_flashing,
		"reduce_screen_shake": reduce_screen_shake,
		"high_contrast_hud": high_contrast_hud,
		"ui_scale": ui_scale,
		"damage_number_scale": damage_number_scale,
		"touch_btn_scale": touch_btn_scale,
		"touch_btn_opacity": touch_btn_opacity,
		"language": language,
		"debug_overlay_enabled": debug_overlay_enabled,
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
	var pal: String = str(d.get("color_palette", "default"))
	color_palette = pal if pal in AccessibilityPalette.PALETTES else "default"
	reduce_flashing = bool(d.get("reduce_flashing", false))
	reduce_screen_shake = bool(d.get("reduce_screen_shake", false))
	high_contrast_hud = bool(d.get("high_contrast_hud", false))
	ui_scale = clampf(float(d.get("ui_scale", 1.0)), 1.0, 2.0)
	damage_number_scale = clampf(float(d.get("damage_number_scale", 1.0)), 0.85, 1.75)
	touch_btn_scale = clampf(float(d.get("touch_btn_scale", 1.0)), 1.0, 1.45)
	touch_btn_opacity = clampf(float(d.get("touch_btn_opacity", 0.85)), 0.35, 1.0)
	var lang: String = str(d.get("language", "en"))
	language = lang if lang in ["en", "es"] else "en"
	TranslationServer.set_locale(language)
	debug_overlay_enabled = bool(d.get("debug_overlay_enabled", false))
	left_handed = bool(d.get("left_handed", false))
	hard_mode_unidentified = bool(d.get("hard_mode_unidentified", false))
	dither_enabled = bool(d.get("dither_enabled", true))
	var tc := str(d.get("touch_controls_mode", "auto"))
	touch_controls_mode = tc if tc in ["auto", "on", "off"] else "auto"
	var qp := str(d.get("quality_preset", "high"))
	quality_preset = qp if qp in ["low", "medium", "high"] else "high"
	sfx_volume = clampf(float(d.get("sfx_volume", 0.85)), 0.0, 1.0)
	music_volume = clampf(float(d.get("music_volume", 0.70)), 0.0, 1.0)
