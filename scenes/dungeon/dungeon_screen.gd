class_name DungeonScreen
extends Control

## Pure ASCII Dungeon Screen: monospace tile grid, torchlight falloff,
## CRT scanline/glitch shader, tap-to-move, long-press combat preview, and ASCII HUD.

signal open_settings_requested
signal run_ended_requested(summary: Dictionary, class_id: String)

const TILE_SIZE := 22
const VIEW_W := 528
const VIEW_H := 594

# Top HUD
var _floor_lbl: Label
var _turn_lbl: Label
var _status_lbl: Label

# Viewport & World
var _vp_container: SubViewportContainer
var _viewport: SubViewport
var _world_root: Node2D
var _ascii_canvas: AsciiMapCanvas
var _camera: Camera2D
var _crt_mat: ShaderMaterial

# Bottom HUD
var _hp_lbl: Label
var _torch_lbl: Label
var _xp_lbl: Label
var _msg_btn: Button
var _msg_expanded_panel: PanelContainer
var _msg_expanded_lbl: Label
var _qs_buttons: Array[Button] = []
var _ability_btn: Button
var _bag_btn: Button
var _ctx_btn: Button
var _bottom_action_row: HBoxContainer

# Preview popup
var _preview_panel: PanelContainer
var _preview_lbl: Label

# Input & path stepping
var _auto_path: Array[Vector2i] = []
var _step_timer: float = 0.0
var _press_active: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _press_time: float = 0.0
var _long_press_fired: bool = false
var _shake_intensity: float = 0.0
var _glitch_timer: float = 0.0
var _invert_timer: float = 0.0
var _hit_stop_timer: float = 0.0
var _flicker_t: float = 0.0


class AsciiMapCanvas extends Node2D:
	var tile_size: int = 22
	var font: Font
	var flicker: float = 0.0

	func _init() -> void:
		font = DungeonTheme.get_mono_font()

	func _draw() -> void:
		if GameSession.world == null:
			return
		var ws := GameSession.world
		var fm := ws.floor_map
		var p := ws.player
		var accent := SettingsService.get_accent_color()
		var max_rad: float = maxf(2.0, float(p.get_vision_radius(GameSession.data.balance)))

		# Determine visible tile window around player for fast drawing
		var half_cols: int = int(VIEW_W / (tile_size * 2)) + 3
		var half_rows: int = int(VIEW_H / (tile_size * 2)) + 3
		var min_x: int = maxi(0, p.pos.x - half_cols)
		var max_x: int = mini(fm.width - 1, p.pos.x + half_cols)
		var min_y: int = maxi(0, p.pos.y - half_rows)
		var max_y: int = mini(fm.height - 1, p.pos.y + half_rows)

		# Index visible monsters by position for O(1) lookup
		var mon_at: Dictionary = {}
		for m in ws.monsters:
			if m.is_alive() and fm.is_visible(m.pos):
				mon_at[m.pos] = m

		# Soft warm torch glow behind player
		var p_center := Vector2(p.pos.x * tile_size + tile_size * 0.5, p.pos.y * tile_size + tile_size * 0.5)
		draw_circle(p_center, max_rad * tile_size * (0.45 + flicker * 0.04), Color(1.0, 0.72, 0.30, 0.055))
		draw_circle(p_center, tile_size * 1.4, Color(1.0, 0.80, 0.42, 0.08))

		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var pos := Vector2i(x, y)
				if not fm.is_explored(pos):
					continue
				var vis := fm.is_visible(pos)
				var glyph := "."
				var col := Color(0.24, 0.24, 0.27, 1.0)
				var draw_box := false

				var light_factor := 0.34
				if vis:
					var dist: float = (Vector2(pos) - Vector2(p.pos)).length()
					light_factor = clampf(1.05 - (dist / (max_rad + 1.5)) * 0.62 + flicker * 0.04, 0.42, 1.0)

				# 1. Actor / Loot priority
				if pos == p.pos:
					glyph = "@"
					col = Color(1.0, 0.96, 0.78, 1.0)
				elif mon_at.has(pos):
					var m: Monster = mon_at[pos]
					glyph = m.glyph
					col = accent.lightened(0.15) if (m.is_elite or m.ai_behaviour == "boss") else accent
					draw_box = m.is_elite or m.ai_behaviour == "boss"
				elif not fm.get_items_at(pos).is_empty() and vis:
					glyph = "*"
					col = Color(0.95, 0.88, 0.48, 1.0) * light_factor
				else:
					var kind := fm.get_tile(pos)
					match kind:
						TileTypes.Kind.WALL:
							glyph = "#"
							col = Color(0.68, 0.66, 0.58, 1.0) * light_factor
						TileTypes.Kind.FLOOR:
							glyph = "·"
							col = Color(0.45, 0.44, 0.40, 1.0) * light_factor
						TileTypes.Kind.DOOR_CLOSED:
							glyph = "+"
							col = Color(0.88, 0.78, 0.54, 1.0) * light_factor
						TileTypes.Kind.DOOR_OPEN:
							glyph = "/"
							col = Color(0.54, 0.50, 0.42, 1.0) * light_factor
						TileTypes.Kind.STAIRS_DOWN:
							glyph = ">"
							col = Color(0.96, 0.95, 0.88, 1.0) * maxf(0.55, light_factor)
						TileTypes.Kind.SHRINE:
							glyph = "&"
							var used := fm.is_feature_used(pos)
							col = (Color(0.32, 0.42, 0.38, 1.0) if used else Color(0.55, 0.92, 0.78, 1.0)) * light_factor
						TileTypes.Kind.TRAP:
							if fm.is_feature_used(pos):
								glyph = "^"
								col = accent * light_factor
							else:
								glyph = "·"
								col = Color(0.45, 0.44, 0.40, 1.0) * light_factor
						TileTypes.Kind.CHEST:
							if fm.is_feature_used(pos):
								glyph = "·"
								col = Color(0.42, 0.41, 0.38, 1.0) * light_factor
							else:
								glyph = "="
								col = Color(0.94, 0.82, 0.42, 1.0) * light_factor

				col.a = 1.0
				var cell_rect := Rect2(x * tile_size, y * tile_size, tile_size, tile_size)
				if draw_box:
					draw_rect(cell_rect.grow(-1.0), Color(accent.r, accent.g, accent.b, 0.25), true)
					draw_rect(cell_rect.grow(-1.0), accent, false, 1.0)

				var draw_pos := Vector2(x * tile_size + 5, y * tile_size + 17)
				draw_string(font, draw_pos, glyph, HORIZONTAL_ALIGNMENT_LEFT, tile_size, 18, col)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Engine.max_fps = 60
	_build_ui()
	SettingsService.settings_changed.connect(_apply_visual_settings)
	_apply_visual_settings()
	_full_sync()


func _exit_tree() -> void:
	if SettingsService.settings_changed.is_connected(_apply_visual_settings):
		SettingsService.settings_changed.disconnect(_apply_visual_settings)


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.04, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var main_vbox := VBoxContainer.new()
	main_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	main_vbox.add_theme_constant_override("separation", 4)
	add_child(main_vbox)

	# 1. Top ASCII Strip
	var top_panel := PanelContainer.new()
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_panel.add_child(top_row)

	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_floor_lbl = Label.new()
	_floor_lbl.add_theme_font_size_override("font_size", 14)
	_turn_lbl = Label.new()
	_turn_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl = Label.new()
	_status_lbl.add_theme_font_size_override("font_size", 12)
	info_col.add_child(_floor_lbl)
	info_col.add_child(_turn_lbl)
	info_col.add_child(_status_lbl)
	top_row.add_child(info_col)

	var set_btn := Button.new()
	set_btn.text = "[SET]"
	set_btn.custom_minimum_size = Vector2(64, 48)
	set_btn.pressed.connect(func() -> void: open_settings_requested.emit())
	top_row.add_child(set_btn)
	main_vbox.add_child(top_panel)

	# 2. Centre ASCII Dungeon Viewport (~65% height)
	var vp_frame := PanelContainer.new()
	vp_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vp_container = SubViewportContainer.new()
	_vp_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_vp_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vp_container.stretch = true
	_crt_mat = ShaderMaterial.new()
	_crt_mat.shader = load("res://shaders/ascii_crt.gdshader")
	_vp_container.material = null if SettingsService.reduce_flashing else _crt_mat
	_vp_container.gui_input.connect(_on_viewport_gui_input)
	vp_frame.add_child(_vp_container)

	_viewport = SubViewport.new()
	_viewport.size = Vector2i(VIEW_W, VIEW_H)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp_container.add_child(_viewport)

	var vp_bg := ColorRect.new()
	vp_bg.color = Color(0.025, 0.025, 0.032, 1.0)
	vp_bg.size = Vector2(4096, 4096)
	vp_bg.position = Vector2(-1024, -1024)
	_viewport.add_child(vp_bg)

	_world_root = Node2D.new()
	_viewport.add_child(_world_root)

	_ascii_canvas = AsciiMapCanvas.new()
	_world_root.add_child(_ascii_canvas)

	_camera = Camera2D.new()
	_camera.enabled = true
	_world_root.add_child(_camera)

	main_vbox.add_child(vp_frame)

	# 3. Collapsible ASCII Message Bar
	_msg_btn = Button.new()
	_msg_btn.custom_minimum_size = Vector2(0, 36)
	_msg_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_msg_btn.clip_text = true
	_msg_btn.pressed.connect(_toggle_message_log)
	main_vbox.add_child(_msg_btn)

	# 4. Bottom ASCII HUD Strip
	var bot_panel := PanelContainer.new()
	var bot_vbox := VBoxContainer.new()
	bot_vbox.add_theme_constant_override("separation", 6)
	bot_panel.add_child(bot_vbox)

	var bars_col := VBoxContainer.new()
	bars_col.add_theme_constant_override("separation", 2)
	_hp_lbl = Label.new()
	_hp_lbl.add_theme_font_size_override("font_size", 13)
	_torch_lbl = Label.new()
	_torch_lbl.add_theme_font_size_override("font_size", 13)
	_xp_lbl = Label.new()
	_xp_lbl.add_theme_font_size_override("font_size", 12)
	bars_col.add_child(_hp_lbl)
	var sub_bars := HBoxContainer.new()
	sub_bars.add_theme_constant_override("separation", 10)
	_torch_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xp_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_bars.add_child(_torch_lbl)
	sub_bars.add_child(_xp_lbl)
	bars_col.add_child(sub_bars)
	bot_vbox.add_child(bars_col)

	_bottom_action_row = HBoxContainer.new()
	_bottom_action_row.add_theme_constant_override("separation", 4)
	for i in range(4):
		var qb := Button.new()
		qb.custom_minimum_size = Vector2(48, 50)
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qb.add_theme_font_size_override("font_size", 12)
		qb.pressed.connect(_on_quick_slot.bind(i))
		_bottom_action_row.add_child(qb)
		_qs_buttons.append(qb)

	_ability_btn = Button.new()
	_ability_btn.custom_minimum_size = Vector2(68, 50)
	_ability_btn.add_theme_font_size_override("font_size", 12)
	_ability_btn.pressed.connect(_on_ability_pressed)
	_bottom_action_row.add_child(_ability_btn)

	_bag_btn = Button.new()
	_bag_btn.custom_minimum_size = Vector2(64, 50)
	_bag_btn.add_theme_font_size_override("font_size", 12)
	_bag_btn.pressed.connect(_on_open_bag)
	_bottom_action_row.add_child(_bag_btn)

	_ctx_btn = Button.new()
	_ctx_btn.custom_minimum_size = Vector2(68, 50)
	_ctx_btn.add_theme_font_size_override("font_size", 12)
	_ctx_btn.pressed.connect(_on_contextual_pressed)
	_bottom_action_row.add_child(_ctx_btn)

	bot_vbox.add_child(_bottom_action_row)
	main_vbox.add_child(bot_panel)

	# Expanded ASCII Message Log overlay
	_msg_expanded_panel = PanelContainer.new()
	_msg_expanded_panel.visible = false
	_msg_expanded_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_msg_expanded_panel.offset_top = -320
	_msg_expanded_panel.offset_bottom = -140
	_msg_expanded_panel.offset_left = 10
	_msg_expanded_panel.offset_right = -10
	var mvbox := VBoxContainer.new()
	_msg_expanded_panel.add_child(mvbox)
	_msg_expanded_lbl = Label.new()
	_msg_expanded_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_msg_expanded_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_msg_expanded_lbl.add_theme_font_size_override("font_size", 13)
	mvbox.add_child(_msg_expanded_lbl)
	var mclose := Button.new()
	mclose.text = "[ CLOSE LOG ]"
	mclose.custom_minimum_size = Vector2(0, 44)
	mclose.pressed.connect(func() -> void: _msg_expanded_panel.visible = false)
	mvbox.add_child(mclose)
	add_child(_msg_expanded_panel)

	# Long-press ASCII Combat Preview popup
	_preview_panel = PanelContainer.new()
	_preview_panel.visible = false
	_preview_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_preview_panel.offset_top = 86
	_preview_panel.offset_left = 16
	_preview_panel.offset_right = -16
	var pv_box := VBoxContainer.new()
	_preview_panel.add_child(pv_box)
	_preview_lbl = Label.new()
	_preview_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_preview_lbl.add_theme_font_size_override("font_size", 13)
	pv_box.add_child(_preview_lbl)
	var pv_close := Button.new()
	pv_close.text = "[ DISMISS ]"
	pv_close.custom_minimum_size = Vector2(0, 44)
	pv_close.pressed.connect(func() -> void: _preview_panel.visible = false)
	pv_box.add_child(pv_close)
	add_child(_preview_panel)


func _apply_visual_settings() -> void:
	if _crt_mat != null:
		_crt_mat.set_shader_parameter("scanline_strength", 0.14 if SettingsService.dither_enabled else 0.0)
	if _bottom_action_row != null and _qs_buttons.size() == 4:
		var order: Array[Control] = []
		if SettingsService.left_handed:
			order = [_ctx_btn, _bag_btn, _ability_btn, _qs_buttons[0], _qs_buttons[1], _qs_buttons[2], _qs_buttons[3]]
		else:
			order = [_qs_buttons[0], _qs_buttons[1], _qs_buttons[2], _qs_buttons[3], _ability_btn, _bag_btn, _ctx_btn]
		for i in range(order.size()):
			_bottom_action_row.move_child(order[i], i)
	if _ascii_canvas != null:
		_ascii_canvas.queue_redraw()


func _process(delta: float) -> void:
	if GameSession.world == null:
		return

	if _hit_stop_timer > 0.0:
		_hit_stop_timer -= delta
		return

	_flicker_t += delta
	_ascii_canvas.flicker = sin(_flicker_t * 9.0) * 0.5 + cos(_flicker_t * 15.0) * 0.5
	if int(_flicker_t * 8.0) != int((_flicker_t - delta) * 8.0):
		_ascii_canvas.queue_redraw()

	var ws := GameSession.world
	if _shake_intensity > 0.1:
		_shake_intensity = lerpf(_shake_intensity, 0.0, delta * 12.0)
		_camera.offset = Vector2(randf_range(-_shake_intensity, _shake_intensity), randf_range(-_shake_intensity, _shake_intensity))
	else:
		_camera.offset = Vector2.ZERO

	if _glitch_timer > 0.0:
		_glitch_timer = maxf(0.0, _glitch_timer - delta)
		_crt_mat.set_shader_parameter("glitch_amount", _glitch_timer * 4.0)
	else:
		_crt_mat.set_shader_parameter("glitch_amount", 0.0)

	if _invert_timer > 0.0:
		_invert_timer = maxf(0.0, _invert_timer - delta)
		_crt_mat.set_shader_parameter("invert_flash", 1.0 if _invert_timer > 0.0 else 0.0)
	else:
		_crt_mat.set_shader_parameter("invert_flash", 0.0)

	if _press_active and not _long_press_fired:
		_press_time += delta
		if _press_time >= 0.35:
			_long_press_fired = true
			_show_inspect_at(_screen_to_tile(_press_pos))

	if not _auto_path.is_empty() and ws.player.pending_perk_choices.is_empty() and not ws.run_ended:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.085
			for m in ws.monsters:
				if m.is_alive() and ws.floor_map.is_visible(m.pos):
					_auto_path.clear()
					return
			var next_tile: Vector2i = _auto_path.pop_front()
			var dir := next_tile - ws.player.pos
			if abs(dir.x) <= 1 and abs(dir.y) <= 1:
				_submit(GameCommands.move_step(dir))
			else:
				_auto_path.clear()


func _unhandled_input(event: InputEvent) -> void:
	if GameSession.world == null or GameSession.world.run_ended:
		return
	if not GameSession.world.player.pending_perk_choices.is_empty():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var dir := Vector2i.ZERO
		match event.keycode:
			KEY_W, KEY_UP: dir = Vector2i(0, -1)
			KEY_S, KEY_DOWN: dir = Vector2i(0, 1)
			KEY_A, KEY_LEFT: dir = Vector2i(-1, 0)
			KEY_D, KEY_RIGHT: dir = Vector2i(1, 0)
			KEY_SPACE:
				_auto_path.clear()
				_submit(GameCommands.wait())
				return
			KEY_G:
				_auto_path.clear()
				_submit(GameCommands.pickup())
				return
			KEY_PERIOD, KEY_ENTER:
				_auto_path.clear()
				_submit(GameCommands.descend())
				return
			KEY_I:
				_on_open_bag()
				return
			KEY_Q:
				_on_ability_pressed()
				return
			KEY_1: _on_quick_slot(0); return
			KEY_2: _on_quick_slot(1); return
			KEY_3: _on_quick_slot(2); return
			KEY_4: _on_quick_slot(3); return
		if dir != Vector2i.ZERO:
			_auto_path.clear()
			_submit(GameCommands.move_step(dir))


func _on_viewport_gui_input(event: InputEvent) -> void:
	if GameSession.world == null or GameSession.world.run_ended:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_show_inspect_at(_screen_to_tile(event.position))
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press_active = true
				_press_pos = event.position
				_press_time = 0.0
				_long_press_fired = false
			else:
				if _press_active and not _long_press_fired:
					var drag_delta: Vector2 = event.position - _press_pos
					if drag_delta.length() > 32.0:
						_auto_path.clear()
						_submit(GameCommands.move_step(_vector_to_dir8(drag_delta)))
					else:
						_handle_tile_tap(_screen_to_tile(event.position))
				_press_active = false


func _screen_to_tile(local_pos: Vector2) -> Vector2i:
	var csize := _vp_container.size
	if csize.x <= 0 or csize.y <= 0:
		return GameSession.world.player.pos
	var vp_pos := Vector2(local_pos.x * float(VIEW_W) / csize.x, local_pos.y * float(VIEW_H) / csize.y)
	var cam_center := _camera.get_screen_center_position()
	var world_pos := cam_center + (vp_pos - Vector2(VIEW_W * 0.5, VIEW_H * 0.5))
	return Vector2i(floori(world_pos.x / TILE_SIZE), floori(world_pos.y / TILE_SIZE))


func _vector_to_dir8(v: Vector2) -> Vector2i:
	var n := v.normalized()
	var dx := 1 if n.x > 0.38 else (-1 if n.x < -0.38 else 0)
	var dy := 1 if n.y > 0.38 else (-1 if n.y < -0.38 else 0)
	return Vector2i(dx, dy)


func _handle_tile_tap(tile: Vector2i) -> void:
	_preview_panel.visible = false
	_auto_path.clear()
	var ws := GameSession.world
	var p := ws.player
	if not ws.floor_map.in_bounds(tile):
		return

	var mon := ws.get_monster_at(tile)
	if mon != null and ws.floor_map.is_visible(tile):
		var cheb: int = maxi(abs(tile.x - p.pos.x), abs(tile.y - p.pos.y))
		if cheb <= p.get_attack_range():
			_submit(GameCommands.attack(tile))
		else:
			_show_inspect_at(tile)
		return

	if tile == p.pos:
		_on_contextual_pressed()
		return

	var adj_dist: int = maxi(abs(tile.x - p.pos.x), abs(tile.y - p.pos.y))
	var kind := ws.floor_map.get_tile(tile)
	if adj_dist <= 1:
		if (kind == TileTypes.Kind.DOOR_CLOSED or kind == TileTypes.Kind.SHRINE or kind == TileTypes.Kind.CHEST) and not ws.floor_map.is_feature_used(tile):
			_submit(GameCommands.interact(tile))
			return
		if ws.floor_map.is_walkable(tile):
			_submit(GameCommands.move_step(tile - p.pos))
			return

	if ws.floor_map.is_explored(tile) and ws.floor_map.is_walkable(tile):
		var blocked := ws.get_blocked_positions(p.id)
		var path := GridPathfinding.find_path(ws.floor_map, p.pos, tile, blocked, true, 300)
		if not path.is_empty():
			_auto_path = path
			_step_timer = 0.0


func _show_inspect_at(tile: Vector2i) -> void:
	var ws := GameSession.world
	var mon := ws.get_monster_at(tile)
	if mon != null and ws.floor_map.is_visible(tile):
		var pv := GameSession.get_combat_preview(mon)
		var st_arr: Array[String] = []
		for s in mon.statuses:
			st_arr.append(s.display_label())
		var st_str := "NONE" if st_arr.is_empty() else ", ".join(st_arr)
		_preview_lbl.text = (
			"+--- [%s] %s (%s) ---+\n"
			+ "HP : %s %d/%d\n"
			+ "ARM: %d  |  EVA: %d  |  SPD: %d\n"
			+ "PREVIEW -> HIT:%d%%  CRIT:%d%%\n"
			+ "DAMAGE  -> %d-%d (CRIT UP TO %d)\n"
			+ "STATUS  -> %s"
		) % [
			mon.glyph,
			mon.actor_name.to_upper(),
			mon.ai_behaviour.replace("_", " "),
			DungeonTheme.ascii_bar(mon.hp, mon.get_max_hp(), 10),
			mon.hp,
			mon.get_max_hp(),
			int(round(mon.stats.get_stat("armour", 0))),
			int(round(mon.stats.get_stat("evasion", 0))),
			mon.get_speed(),
			int(pv.get("hit_chance", 80)),
			int(pv.get("crit_chance", 5)),
			int(pv.get("min_dmg", 1)),
			int(pv.get("max_dmg", 1)),
			int(pv.get("crit_max_dmg", 1)),
			st_str,
		]
		_preview_panel.visible = true
		return
	var pile := ws.floor_map.get_items_at(tile)
	if not pile.is_empty() and ws.floor_map.is_visible(tile):
		var top: ItemInstance = pile[pile.size() - 1]
		_preview_lbl.text = "+--- [*] %s ---+\n%s" % [top.get_display_name(), top.describe_stats()]
		_preview_panel.visible = true


func _submit(cmd: Dictionary) -> void:
	var events := GameSession.submit_command(cmd)
	_play_events(events)
	_full_sync()


func _play_events(events: Array) -> void:
	for ev in events:
		var etype := str(ev.get("type", ""))
		match etype:
			GameEvents.ENTITY_MOVED:
				if bool(ev.get("is_player", false)):
					AudioBus.play_sfx("step")
			GameEvents.DAMAGE_DEALT:
				var dmg: int = int(ev.get("damage", 0))
				var is_crit: bool = bool(ev.get("crit", false))
				var is_p: bool = bool(ev.get("is_player", false))
				var pos: Vector2i = ev.get("pos", GameSession.world.player.pos)
				_spawn_popup(pos, ("!" if is_crit else "-") + str(dmg), is_p or is_crit)
				if is_p:
					AudioBus.play_sfx("hurt")
					AudioBus.vibrate(40)
					_shake_intensity = clampf(float(dmg) * 0.6, 2.0, 10.0)
					_glitch_timer = 0.14
				else:
					AudioBus.play_sfx("crit" if is_crit else "hit")
					AudioBus.vibrate(30 if is_crit else 15)
					_shake_intensity = clampf(float(dmg) * (0.5 if is_crit else 0.25), 1.5, 7.0)
					if is_crit:
						_hit_stop_timer = 0.065
						_invert_timer = 0.055
			GameEvents.ATTACK_MISSED:
				var pos: Vector2i = ev.get("pos", GameSession.world.player.pos)
				_spawn_popup(pos, "MISS", false)
			GameEvents.ITEM_PICKED_UP:
				AudioBus.play_sfx("pickup")
			GameEvents.LEVEL_UP:
				AudioBus.play_sfx("levelup")
				_show_perk_overlay(int(ev.get("level", 2)), ev.get("choices", []))
			GameEvents.GAME_OVER:
				_auto_path.clear()
				AudioBus.play_sfx("death" if not bool(ev.get("victory", false)) else "levelup")
				run_ended_requested.emit(GameSession.last_run_summary, GameSession.world.player.class_id)
				return

	if GameSession.world != null and not GameSession.world.run_ended and not GameSession.world.player.pending_perk_choices.is_empty():
		_show_perk_overlay(GameSession.world.player.level, GameSession.world.player.pending_perk_choices)


func _spawn_popup(tile_pos: Vector2i, text: String, highlight: bool) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.z_index = 20
	lbl.add_theme_font_size_override("font_size", 14)
	if highlight:
		lbl.add_theme_color_override("font_color", SettingsService.get_accent_color())
	else:
		lbl.add_theme_color_override("font_color", Color(0.95, 0.94, 0.88, 1.0))
	lbl.position = Vector2(tile_pos.x * TILE_SIZE, tile_pos.y * TILE_SIZE - 6)
	_world_root.add_child(lbl)
	var tw := create_tween()
	tw.tween_property(lbl, "position:y", lbl.position.y - 18.0, 0.55)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.55)
	tw.tween_callback(lbl.queue_free)


func _show_perk_overlay(level: int, choices: Array) -> void:
	for c in get_children():
		if c is PerkOverlay:
			return
	var ov := PerkOverlay.new()
	ov.setup(level, choices)
	ov.perk_chosen.connect(func(pid: String) -> void:
		_submit(GameCommands.choose_perk(pid))
	)
	add_child(ov)


func _full_sync() -> void:
	var ws := GameSession.world
	if ws == null:
		return
	var fm := ws.floor_map
	var p := ws.player
	var theme := GameSession.data.get_theme_for_depth(ws.floor_index)

	_camera.position = Vector2(p.pos.x * TILE_SIZE + TILE_SIZE * 0.5, p.pos.y * TILE_SIZE + TILE_SIZE * 0.5)
	_ascii_canvas.queue_redraw()

	_floor_lbl.text = "[F%d/10: %s]  SEED:%d" % [ws.floor_index, str(theme.get("name", "Crypt")).to_upper(), ws.run_seed]
	_turn_lbl.text = "TURN:%04d | LV:%d @%s | KILLS:%d" % [ws.turn_count, p.level, p.actor_name.to_upper(), p.kills]
	var st_list: Array[String] = []
	for s in p.statuses:
		st_list.append("[%s]" % s.display_label())
	_status_lbl.text = "STATUS: " + (" ".join(st_list) if not st_list.is_empty() else "[HEALTHY]")

	_hp_lbl.text = "HP    %s %d/%d" % [DungeonTheme.ascii_bar(p.hp, p.get_max_hp(), 18), p.hp, p.get_max_hp()]
	_torch_lbl.text = "TRCH %s %d" % [DungeonTheme.ascii_bar(p.torch_fuel, p.max_torch_fuel, 8), p.torch_fuel]
	_xp_lbl.text = "XP %s %d/%d" % [DungeonTheme.ascii_bar(p.xp, p.xp_to_next, 6), p.xp, p.xp_to_next]

	for i in range(4):
		var q: ItemInstance = p.quick_slots[i]
		_qs_buttons[i].text = "[%d:%s]" % [i + 1, q.base_name.substr(0, 4).to_upper()] if q != null else "[%d:--]" % (i + 1)
		_qs_buttons[i].disabled = (q == null)

	var ab_name := str(p.ability.get("name", "SKL")).substr(0, 4).to_upper()
	_ability_btn.text = "[Q:%s]\n(%d)" % [ab_name, p.ability_cooldown] if p.ability_cooldown > 0 else "[Q:%s]" % ab_name
	_ability_btn.disabled = p.ability_cooldown > 0

	_bag_btn.text = "[I:BAG]\n(%d)" % p.inventory.items_by_uid.size()

	if not fm.get_items_at(p.pos).is_empty():
		_ctx_btn.text = "[TAKE]"
	elif p.pos == fm.stairs_pos:
		_ctx_btn.text = "[DOWN]"
	else:
		_ctx_btn.text = "[WAIT]"

	if not ws.message_log.is_empty():
		_msg_btn.text = " > " + ws.message_log[ws.message_log.size() - 1]
		var start_idx: int = maxi(0, ws.message_log.size() - 10)
		var recent: Array[String] = []
		for i in range(start_idx, ws.message_log.size()):
			recent.append(" > " + ws.message_log[i])
		_msg_expanded_lbl.text = "\n".join(recent)


func _toggle_message_log() -> void:
	_msg_expanded_panel.visible = not _msg_expanded_panel.visible


func _on_quick_slot(idx: int) -> void:
	if GameSession.world == null:
		return
	var q: ItemInstance = GameSession.world.player.quick_slots[idx]
	if q != null:
		_submit(GameCommands.use_item(q.uid))


func _on_ability_pressed() -> void:
	if GameSession.world == null:
		return
	_submit(GameCommands.use_ability(Vector2i(-1, -1)))


func _on_open_bag() -> void:
	var inv_ov: InventoryOverlay = load("res://scenes/inventory/inventory_overlay.tscn").instantiate()
	inv_ov.item_used_in_dungeon.connect(_full_sync)
	inv_ov.closed.connect(_full_sync)
	add_child(inv_ov)


func _on_contextual_pressed() -> void:
	if GameSession.world == null:
		return
	var ws := GameSession.world
	if not ws.floor_map.get_items_at(ws.player.pos).is_empty():
		_submit(GameCommands.pickup())
	elif ws.player.pos == ws.floor_map.stairs_pos:
		_submit(GameCommands.descend())
	else:
		_submit(GameCommands.wait())
