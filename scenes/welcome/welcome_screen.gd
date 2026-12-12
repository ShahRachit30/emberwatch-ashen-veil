class_name WelcomeScreen
extends Control

## Atmospheric animated 2D pixel-art Welcome Screen featuring the custom gothic title font.

signal continue_requested

var _tiles_tex: Texture2D
var _chars_tex: Texture2D
var _mobs_tex: Texture2D
var _time: float = 0.0
var _embers: Array = []
var _prompt_lbl: Label
var _enter_btn: Button
var _done: bool = false


class BackdropCanvas extends Control:
	var owner_sc: WelcomeScreen

	func _init(sc: WelcomeScreen) -> void:
		owner_sc = sc
		set_anchors_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		draw_rect(Rect2(0, 0, w, h), Color(0.035, 0.035, 0.05, 1.0), true)

		# Subtle pixel-art citadel horizon & tiled floor band
		var floor_y: float = h * 0.64
		if owner_sc._tiles_tex != null:
			var ts: float = 48.0
			var cols: int = int(ceil(w / ts)) + 1
			for x in range(cols):
				# Citadel wall backdrop
				draw_texture_rect_region(owner_sc._tiles_tex, Rect2(x * ts, floor_y - ts, ts, ts), Rect2(0, 16, 16, 16), Color(0.45, 0.43, 0.45, 0.85))
				for y_row in range(3):
					draw_texture_rect_region(owner_sc._tiles_tex, Rect2(x * ts, floor_y + y_row * ts, ts, ts), Rect2(16, 0, 16, 16), Color(0.42, 0.40, 0.44, 0.85))

			# Central portal & braziers
			var cx: float = w * 0.5
			var pulse := 0.82 + sin(owner_sc._time * 4.5) * 0.18
			draw_texture_rect_region(owner_sc._tiles_tex, Rect2(cx - 32, floor_y - 36, 64, 64), Rect2(6 * 16, 16, 16, 16), Color(1, 1, 1, pulse))
			draw_texture_rect_region(owner_sc._tiles_tex, Rect2(cx - 170, floor_y + 10, 48, 48), Rect2(5 * 16, 16, 16, 16))
			draw_texture_rect_region(owner_sc._tiles_tex, Rect2(cx + 122, floor_y + 10, 48, 48), Rect2(5 * 16, 16, 16, 16))

			# Warm torchlight pools
			draw_circle(Vector2(cx - 146, floor_y + 26), 110.0 + sin(owner_sc._time * 8.0) * 6.0, Color(1.0, 0.58, 0.22, 0.10))
			draw_circle(Vector2(cx + 146, floor_y + 26), 110.0 + cos(owner_sc._time * 7.2) * 6.0, Color(1.0, 0.58, 0.22, 0.10))
			draw_circle(Vector2(cx, floor_y - 4), 130.0, Color(0.35, 0.78, 1.0, 0.08))

		# Animated heroes standing guard
		if owner_sc._chars_tex != null:
			var cx: float = w * 0.5
			var frame := int(owner_sc._time * 2.5) % 2
			for idx in range(4):
				var off_x: float = (float(idx) - 1.5) * 90.0
				var spr_x: float = cx + off_x - 36.0
				var spr_y: float = floor_y + 16.0
				var flip := idx >= 2
				var dst := Rect2(spr_x, spr_y, 72, 72) if not flip else Rect2(spr_x + 72, spr_y, -72, 72)
				draw_texture_rect_region(owner_sc._chars_tex, dst, Rect2(frame * 24, idx * 24, 24, 24))

		# Drifting ember sparks
		for e in owner_sc._embers:
			var a := clampf(float(e["life"]) / float(e["max_life"]), 0.0, 1.0)
			draw_rect(Rect2(e["pos"], Vector2(3, 3)), Color(1.0, 0.68, 0.24, a * 0.85), true)

		# Top dark vignette gradient for crisp title contrast
		draw_rect(Rect2(0, 0, w, floor_y - 40), Color(0.02, 0.02, 0.03, 0.55), true)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Engine.max_fps = 60
	_tiles_tex = _load_tex("res://assets/art/rpg_tiles.png")
	_chars_tex = _load_tex("res://assets/art/rpg_characters.png")
	_mobs_tex = _load_tex("res://assets/art/rpg_monsters.png")

	for _i in range(28):
		_embers.append(_make_ember(true))

	var backdrop := BackdropCanvas.new(self)
	add_child(backdrop)

	var center_box := VBoxContainer.new()
	center_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	center_box.offset_left = -460
	center_box.offset_right = 460
	center_box.offset_top = 86
	center_box.offset_bottom = 420
	center_box.add_theme_constant_override("separation", 12)
	add_child(center_box)

	var title_font := DungeonTheme.get_title_font()

	var main_title := Label.new()
	main_title.text = "EMBERWATCH"
	main_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_title.add_theme_font_override("font", title_font)
	main_title.add_theme_font_size_override("font_size", 56)
	main_title.add_theme_color_override("font_color", Color(0.98, 0.86, 0.56, 1.0))
	main_title.add_theme_color_override("font_shadow_color", Color(0.05, 0.03, 0.03, 0.95))
	main_title.add_theme_constant_override("shadow_offset_x", 4)
	main_title.add_theme_constant_override("shadow_offset_y", 4)
	center_box.add_child(main_title)

	var sub_title := Label.new()
	sub_title.text = "ASHEN VEIL"
	sub_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_title.add_theme_font_override("font", title_font)
	sub_title.add_theme_font_size_override("font_size", 28)
	sub_title.add_theme_color_override("font_color", SettingsService.get_accent_color().lightened(0.15))
	sub_title.add_theme_color_override("font_shadow_color", Color(0.05, 0.03, 0.03, 0.95))
	sub_title.add_theme_constant_override("shadow_offset_x", 3)
	sub_title.add_theme_constant_override("shadow_offset_y", 3)
	center_box.add_child(sub_title)

	var tagline := Label.new()
	tagline.text = "Real-Time 2D Action MMORPG  •  Hub Citadel, Boss Raids & LAN Co-op"
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.add_theme_font_size_override("font_size", 15)
	tagline.add_theme_color_override("font_color", Color(0.84, 0.82, 0.76, 0.92))
	center_box.add_child(tagline)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 36)
	center_box.add_child(spacer)

	var btn_wrap := CenterContainer.new()
	_enter_btn = Button.new()
	_enter_btn.text = "ENTER THE CITADEL"
	_enter_btn.custom_minimum_size = Vector2(280, 56)
	_enter_btn.add_theme_font_override("font", title_font)
	_enter_btn.add_theme_font_size_override("font_size", 14)
	_enter_btn.pressed.connect(_proceed)
	btn_wrap.add_child(_enter_btn)
	center_box.add_child(btn_wrap)

	_prompt_lbl = Label.new()
	_prompt_lbl.text = "Press any key or click to begin"
	_prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_lbl.add_theme_font_size_override("font_size", 13)
	_prompt_lbl.add_theme_color_override("font_color", Color(0.74, 0.72, 0.66, 0.85))
	center_box.add_child(_prompt_lbl)

	var ver_lbl := Label.new()
	ver_lbl.text = "v1.0  •  Godot 4"
	ver_lbl.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver_lbl.offset_left = -180
	ver_lbl.offset_top = -34
	ver_lbl.offset_right = -16
	ver_lbl.offset_bottom = -10
	ver_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver_lbl.add_theme_font_size_override("font_size", 12)
	ver_lbl.add_theme_color_override("font_color", Color(0.55, 0.54, 0.52, 0.8))
	add_child(ver_lbl)


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var t: Texture2D = ResourceLoader.load(path)
		if t != null:
			return t
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null:
		return ImageTexture.create_from_image(img)
	return null


func _make_ember(random_y: bool = false) -> Dictionary:
	var max_l := randf_range(2.2, 5.0)
	return {
		"pos": Vector2(randf_range(60.0, 1220.0), randf_range(120.0, 680.0) if random_y else 690.0),
		"vel": Vector2(randf_range(-12.0, 12.0), randf_range(-38.0, -18.0)),
		"life": randf_range(0.5, max_l) if random_y else max_l,
		"max_life": max_l,
	}


func _process(delta: float) -> void:
	_time += delta
	for i in range(_embers.size()):
		var e: Dictionary = _embers[i]
		e["pos"] = e["pos"] + e["vel"] * delta
		e["life"] = float(e["life"]) - delta
		if float(e["life"]) <= 0.0:
			_embers[i] = _make_ember(false)
	if _prompt_lbl != null:
		_prompt_lbl.modulate.a = 0.45 + 0.55 * (0.5 + 0.5 * sin(_time * 3.0))
	queue_redraw()
	for c in get_children():
		if c is BackdropCanvas:
			c.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_proceed()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_proceed()


func _proceed() -> void:
	if _done:
		return
	_done = true
	AudioBus.play_sfx("pickup")
	continue_requested.emit()
