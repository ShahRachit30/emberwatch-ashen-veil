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
var _palette_opt: OptionButton
var _reduce_flash_btn: CheckButton
var _reduce_shake_btn: CheckButton
var _high_contrast_btn: CheckButton
var _ui_scale_opt: OptionButton
var _dmg_scale_opt: OptionButton
var _touch_scale_opt: OptionButton
var _touch_opacity_sl: HSlider
var _lang_opt: OptionButton
var _debug_overlay_btn: CheckButton


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.02, 0.02, 0.03, 0.72)
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dimmer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -350
	panel.offset_right = 350
	panel.offset_top = -325
	panel.offset_bottom = 325
	add_child(panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var outer_vb := VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 8)
	margin.add_child(outer_vb)

	var title := Label.new()
	title.text = tr("SETTINGS_TITLE")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", DungeonTheme.get_title_font())
	title.add_theme_font_size_override("font_size", 21)
	title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.62, 1.0))
	outer_vb.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer_vb.add_child(scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	scroll.add_child(vbox)

	_sfx_btn = _make_toggle(tr("SETTINGS_SFX"), SettingsService.sfx_enabled)
	_drone_btn = _make_toggle(tr("SETTINGS_DRONE"), SettingsService.drone_enabled)
	_haptics_btn = _make_toggle(tr("SETTINGS_HAPTICS"), SettingsService.haptics_enabled)
	_left_handed_btn = _make_toggle(tr("SETTINGS_LEFT_HANDED"), SettingsService.left_handed)
	_reduce_flash_btn = _make_toggle(tr("SETTINGS_REDUCE_FLASH"), SettingsService.reduce_flashing)
	_reduce_shake_btn = _make_toggle(tr("SETTINGS_REDUCE_SHAKE"), SettingsService.reduce_screen_shake)
	_high_contrast_btn = _make_toggle(tr("SETTINGS_HIGH_CONTRAST"), SettingsService.high_contrast_hud)
	_debug_overlay_btn = _make_toggle("On-Screen Perf Debug Overlay", SettingsService.debug_overlay_enabled)

	for b in [_sfx_btn, _drone_btn]:
		vbox.add_child(b)

	_sfx_slider = _make_slider_row(vbox, tr("SETTINGS_SFX_VOL"), SettingsService.sfx_volume)
	_music_slider = _make_slider_row(vbox, tr("SETTINGS_MUSIC_VOL"), SettingsService.music_volume)

	for b2 in [_haptics_btn, _left_handed_btn, _reduce_flash_btn, _reduce_shake_btn, _high_contrast_btn, _debug_overlay_btn]:
		vbox.add_child(b2)

	_touch_opt = _make_option_row(vbox, tr("SETTINGS_TOUCH_CTRL"), ["Auto", "Always On", "Off"],
		0 if SettingsService.touch_controls_mode == "auto" else (1 if SettingsService.touch_controls_mode == "on" else 2))
	_quality_opt = _make_option_row(vbox, tr("SETTINGS_QUALITY"), ["Low", "Medium", "High"],
		0 if SettingsService.quality_preset == "low" else (1 if SettingsService.quality_preset == "medium" else 2))
	var pal_idx: int = AccessibilityPalette.PALETTES.find(SettingsService.color_palette)
	_palette_opt = _make_option_row(vbox, tr("SETTINGS_PALETTE"), ["Standard", "Deuteranopia Safe", "Protanopia Safe", "Tritanopia Safe"],
		maxi(0, pal_idx))
	_ui_scale_opt = _make_option_row(vbox, tr("SETTINGS_UI_SCALE"), ["100%", "125%", "150%", "200%"],
		0 if SettingsService.ui_scale < 1.15 else (1 if SettingsService.ui_scale < 1.38 else (2 if SettingsService.ui_scale < 1.75 else 3)))
	_dmg_scale_opt = _make_option_row(vbox, tr("SETTINGS_DMG_SCALE"), ["Small (85%)", "Normal (100%)", "Large (135%)", "XL (175%)"],
		0 if SettingsService.damage_number_scale < 0.92 else (1 if SettingsService.damage_number_scale < 1.18 else (2 if SettingsService.damage_number_scale < 1.55 else 3)))
	_touch_scale_opt = _make_option_row(vbox, tr("SETTINGS_TOUCH_SIZE"), ["Standard (100%)", "Large (125%)", "Extra Large (145%)"],
		0 if SettingsService.touch_btn_scale < 1.12 else (1 if SettingsService.touch_btn_scale < 1.35 else 2))
	_touch_opacity_sl = _make_slider_row(vbox, tr("SETTINGS_TOUCH_OPACITY"), SettingsService.touch_btn_opacity)
	_lang_opt = _make_option_row(vbox, tr("SETTINGS_LANGUAGE"), ["English", "Espanol (needs review)"],
		0 if SettingsService.language == "en" else 1)

	var replay_btn := Button.new()
	replay_btn.text = tr("BTN_REPLAY_TUTORIAL")
	replay_btn.custom_minimum_size = Vector2(0, 48)
	replay_btn.pressed.connect(func() -> void:
		SettingsService.replay_tutorial_requested.emit()
		_on_close()
	)
	outer_vb.add_child(replay_btn)

	var close_btn := Button.new()
	close_btn.text = tr("BTN_SAVE_CLOSE")
	close_btn.custom_minimum_size = Vector2(0, 48)
	close_btn.pressed.connect(_on_close)
	outer_vb.add_child(close_btn)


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


func _on_close() -> void:
	SettingsService.sfx_enabled = _sfx_btn.button_pressed
	SettingsService.drone_enabled = _drone_btn.button_pressed
	SettingsService.sfx_volume = _sfx_slider.value
	SettingsService.music_volume = _music_slider.value
	SettingsService.haptics_enabled = _haptics_btn.button_pressed
	SettingsService.left_handed = _left_handed_btn.button_pressed
	SettingsService.reduce_flashing = _reduce_flash_btn.button_pressed
	SettingsService.reduce_screen_shake = _reduce_shake_btn.button_pressed
	SettingsService.high_contrast_hud = _high_contrast_btn.button_pressed
	SettingsService.debug_overlay_enabled = _debug_overlay_btn.button_pressed
	var tidx: int = _touch_opt.selected
	SettingsService.touch_controls_mode = "auto" if tidx == 0 else ("on" if tidx == 1 else "off")
	var qidx: int = _quality_opt.selected
	SettingsService.quality_preset = "low" if qidx == 0 else ("medium" if qidx == 1 else "high")
	SettingsService.color_palette = AccessibilityPalette.PALETTES[clampi(_palette_opt.selected, 0, AccessibilityPalette.PALETTES.size() - 1)]
	SettingsService.ui_scale = AccessibilityPalette.TEXT_SCALES[clampi(_ui_scale_opt.selected, 0, AccessibilityPalette.TEXT_SCALES.size() - 1)]
	SettingsService.damage_number_scale = AccessibilityPalette.DMG_SCALES[clampi(_dmg_scale_opt.selected, 0, AccessibilityPalette.DMG_SCALES.size() - 1)]
	SettingsService.touch_btn_scale = [1.0, 1.25, 1.45][clampi(_touch_scale_opt.selected, 0, 2)]
	SettingsService.touch_btn_opacity = clampf(_touch_opacity_sl.value, 0.35, 1.0)
	SettingsService.language = "en" if _lang_opt.selected == 0 else "es"
	SettingsService.save_settings()
	closed.emit()
	queue_free()
