class_name DeathScreen
extends Control

## Pure ASCII Permadeath / Victory summary screen with ASCII tombstone/banner & journal.

signal retry_same_seed_requested(seed_val: int, class_id: String)
signal return_to_title_requested

const TOMBSTONE_ASCII := """     .---------.
    /  R. I. P. \\
   |   TORCH    |
   |  EXTINCT   |
   |____________|"""

const CROWN_ASCII := """   \\  ^  /
    \\/|\\/
   [=====]
   VICTORY"""

var _summary: Dictionary = {}
var _class_id: String = "warden"
var _copy_btn: Button


func setup(summary: Dictionary, class_id: String) -> void:
	_summary = summary
	_class_id = class_id


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Engine.max_fps = 30

	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.035, 0.045, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var is_win := bool(_summary.get("victory", false))
	var art := Label.new()
	art.text = CROWN_ASCII if is_win else TOMBSTONE_ASCII
	art.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	art.add_theme_color_override("font_color", SettingsService.get_accent_color() if not is_win else Color(0.95, 0.90, 0.60, 1.0))
	vbox.add_child(art)

	var title := Label.new()
	title.text = "=== SANCTUM CONQUERED ===" if is_win else "=== YOUR TORCH HAS GONE OUT ==="
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	vbox.add_child(title)

	var cause := Label.new()
	cause.text = str(_summary.get("cause", ""))
	cause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cause.autowrap_mode = TextServer.AUTOWRAP_WORD
	vbox.add_child(cause)

	var stats_panel := PanelContainer.new()
	var stats_lbl := Label.new()
	stats_lbl.text = (
		"SEED   : %d\nCLASS  : %s (LV.%d)\nFLOOR  : %d/10\nTURNS  : %d\n"
		+ "KILLS  : %d\nDMG    : %d DEALT / %d TAKEN\nEMBERS : +%d"
	) % [
		int(_summary.get("seed", 0)),
		str(_summary.get("class_name", "Wanderer")),
		int(_summary.get("level", 1)),
		int(_summary.get("floor", 1)),
		int(_summary.get("turns", 0)),
		int(_summary.get("kills", 0)),
		int(_summary.get("damage_dealt", 0)),
		int(_summary.get("damage_taken", 0)),
		int(_summary.get("embers_earned", 0)),
	]
	stats_panel.add_child(stats_lbl)
	vbox.add_child(stats_panel)

	var j_panel := PanelContainer.new()
	j_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var j_lbl := Label.new()
	j_lbl.text = str(_summary.get("journal", ""))
	j_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	j_panel.add_child(j_lbl)
	vbox.add_child(j_panel)

	_copy_btn = Button.new()
	_copy_btn.text = "[ COPY JOURNAL & SEED ]"
	_copy_btn.custom_minimum_size = Vector2(0, 50)
	_copy_btn.pressed.connect(_on_copy)
	vbox.add_child(_copy_btn)

	var retry_btn := Button.new()
	retry_btn.text = "[ RETRY SEED %d ]" % int(_summary.get("seed", 0))
	retry_btn.custom_minimum_size = Vector2(0, 50)
	retry_btn.pressed.connect(func() -> void:
		retry_same_seed_requested.emit(int(_summary.get("seed", 1)), _class_id)
	)
	vbox.add_child(retry_btn)

	var title_btn := Button.new()
	title_btn.text = "[ RETURN TO TITLE ]"
	title_btn.custom_minimum_size = Vector2(0, 50)
	title_btn.pressed.connect(func() -> void:
		return_to_title_requested.emit()
	)
	vbox.add_child(title_btn)


func _on_copy() -> void:
	DisplayServer.clipboard_set(str(_summary.get("journal", "")))
	_copy_btn.text = "[ COPIED TO CLIPBOARD! ]"
