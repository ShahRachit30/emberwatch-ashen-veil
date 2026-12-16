class_name SettingsOverlay
extends Control

## Centered Settings modal overlay for Emberwatch: Ashen Veil (including SFX & Music volume mixer).

signal closed

var _sfx_btn: CheckButton
var _drone_btn: CheckButton
var _sfx_slider: HSlider
var _music_slider: HSlider
var _haptics_btn: CheckButton
var _left_handed_btn: CheckButton
var _touch_opt: OptionButton
var _quality_opt: OptionButton
var _accent_opt: OptionButton


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.02, 0.02, 0.03, 0.72)
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dimmer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -320
	panel.offset_right = 320
	panel.offset_top = -310
	panel.offset_bottom = 310
	add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var title := Label.new()
	title.text = "SETTINGS & MIXER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", DungeonTheme.get_title_font())
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.62, 1.0))
	vbox.add_child(title)

	_sfx_btn = _make_toggle("Sound Effects Enabled", SettingsService.sfx_enabled)
	_drone_btn = _make_toggle("Per-Zone Ambient Music/Drone", SettingsService.drone_enabled)
	_haptics_btn = _make_toggle("Haptic Feedback (Mobile)", SettingsService.haptics_enabled)
	_left_handed_btn = _make_toggle("Left-Handed Touch Layout", SettingsService.left_handed)

	for b in [_sfx_btn, _drone_btn]:
		vbox.add_child(b)

	_sfx_slider = _make_slider_row(vbox, "SFX Volume", SettingsService.sfx_volume)
	_music_slider = _make_slider_row(vbox, "Music / Ambient Volume", SettingsService.music_volume)

	vbox.add_child(_haptics_btn)
	vbox.add_child(_left_handed_btn)

	_touch_opt = _make_option_row(vbox, "Touch Controls", ["Auto (Touch Devices)", "Always On", "Off"],
		0 if SettingsService.touch_controls_mode == "auto" else (1 if SettingsService.touch_controls_mode == "on" else 2))
	_quality_opt = _make_option_row(vbox, "Graphics Quality", ["Low (No Lights, 0.65x)", "Medium (0.85x)", "High (Full Lights, 1.0x)"],
		0 if SettingsService.quality_preset == "low" else (1 if SettingsService.quality_preset == "medium" else 2))
	_accent_opt = _make_option_row(vbox, "Accent Palette (Colour-Blind)", ["Crimson", "Amber (Safe)", "Cyan (Safe)"],
		0 if SettingsService.accent_mode == "crimson" else (1 if SettingsService.accent_mode == "amber" else 2))
	_accent_opt.item_selected.connect(_on_accent_changed)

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
	cb.custom_minimum_size = Vector2(0, 48)
	return cb


func _make_slider_row(parent: VBoxContainer, label_txt: String, initial: float) -> HSlider:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 48)
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = initial
	sl.custom_minimum_size = Vector2(200, 40)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(sl)
	parent.add_child(row)
	return sl


func _make_option_row(parent: VBoxContainer, label_txt: String, items: Array, selected_idx: int) -> OptionButton:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(210, 48)
	for i in range(items.size()):
		opt.add_item(str(items[i]), i)
	opt.select(selected_idx)
	row.add_child(opt)
	parent.add_child(row)
	return opt


func _on_accent_changed(idx: int) -> void:
	SettingsService.accent_mode = "crimson" if idx == 0 else ("amber" if idx == 1 else "cyan")
	SettingsService.save_settings()


func _on_close() -> void:
	SettingsService.sfx_enabled = _sfx_btn.button_pressed
	SettingsService.drone_enabled = _drone_btn.button_pressed
	SettingsService.sfx_volume = _sfx_slider.value
	SettingsService.music_volume = _music_slider.value
	SettingsService.haptics_enabled = _haptics_btn.button_pressed
	SettingsService.left_handed = _left_handed_btn.button_pressed
	var tidx: int = _touch_opt.selected
	SettingsService.touch_controls_mode = "auto" if tidx == 0 else ("on" if tidx == 1 else "off")
	var qidx: int = _quality_opt.selected
	SettingsService.quality_preset = "low" if qidx == 0 else ("medium" if qidx == 1 else "high")
	SettingsService.save_settings()
	closed.emit()
	queue_free()
