class_name SettingsOverlay
extends Control

## Centered Settings modal overlay for Emberwatch: Ashen Veil.

signal closed

var _sfx_btn: CheckButton
var _drone_btn: CheckButton
var _haptics_btn: CheckButton
var _accent_opt: OptionButton


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.02, 0.02, 0.03, 0.72)
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dimmer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -210
	panel.offset_bottom = 210
	add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", DungeonTheme.get_title_font())
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.62, 1.0))
	vbox.add_child(title)

	_sfx_btn = _make_toggle("Sound Effects", SettingsService.sfx_enabled)
	_drone_btn = _make_toggle("Ambient Realm Drone", SettingsService.drone_enabled)
	_haptics_btn = _make_toggle("Haptic Feedback (Mobile)", SettingsService.haptics_enabled)

	for b in [_sfx_btn, _drone_btn, _haptics_btn]:
		vbox.add_child(b)

	var acc_row := HBoxContainer.new()
	var acc_lbl := Label.new()
	acc_lbl.text = "Accent Palette (Colour-Blind)"
	acc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	acc_row.add_child(acc_lbl)
	_accent_opt = OptionButton.new()
	_accent_opt.custom_minimum_size = Vector2(160, 44)
	_accent_opt.add_item("Crimson", 0)
	_accent_opt.add_item("Amber (Safe)", 1)
	_accent_opt.add_item("Cyan (Safe)", 2)
	var idx := 0 if SettingsService.accent_mode == "crimson" else (1 if SettingsService.accent_mode == "amber" else 2)
	_accent_opt.select(idx)
	_accent_opt.item_selected.connect(_on_accent_changed)
	acc_row.add_child(_accent_opt)
	vbox.add_child(acc_row)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	var close_btn := Button.new()
	close_btn.text = "SAVE & CLOSE"
	close_btn.custom_minimum_size = Vector2(0, 48)
	close_btn.pressed.connect(_on_close)
	vbox.add_child(close_btn)


func _make_toggle(label_txt: String, initial: bool) -> CheckButton:
	var cb := CheckButton.new()
	cb.text = label_txt
	cb.button_pressed = initial
	cb.custom_minimum_size = Vector2(0, 44)
	return cb


func _on_accent_changed(idx: int) -> void:
	SettingsService.accent_mode = "crimson" if idx == 0 else ("amber" if idx == 1 else "cyan")
	SettingsService.save_settings()


func _on_close() -> void:
	SettingsService.sfx_enabled = _sfx_btn.button_pressed
	SettingsService.drone_enabled = _drone_btn.button_pressed
	SettingsService.haptics_enabled = _haptics_btn.button_pressed
	SettingsService.save_settings()
	closed.emit()
	queue_free()
