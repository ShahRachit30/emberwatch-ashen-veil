class_name TouchControls
extends Control

## Multi-touch virtual joystick, drag-to-aim zone, and >=48dp action pad with left-handed mirror support.

signal cast_requested(slot: int)
signal dash_requested
signal potion_requested
signal interact_requested

const JOY_RADIUS := 56.0
const KNOB_RADIUS := 22.0

var move_vec: Vector2 = Vector2.ZERO
var aim_dir: Vector2 = Vector2(1.0, 0.0)
var has_active_aim: bool = false
var left_handed: bool = false

var _move_touch_idx: int = -1
var _aim_touch_idx: int = -1
var _joy_origin: Vector2 = Vector2(120, 560)
var _joy_knob_pos: Vector2 = Vector2(120, 560)
var _aim_anchor: Vector2 = Vector2(960, 520)

var _action_cluster: Control
var _skill_btns: Array[Button] = []
var _dash_btn: Button
var _pot_btn: Button
var _interact_btn: Button


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	_build_buttons()
	apply_layout(left_handed)
	resized.connect(func() -> void: apply_layout(left_handed))


func apply_accessibility(btn_scale: float, btn_opacity: float) -> void:
	var sc: float = clampf(btn_scale, 1.0, 1.45)
	modulate.a = clampf(btn_opacity, 0.35, 1.0)
	if _action_cluster != null:
		_action_cluster.scale = Vector2(sc, sc)
		_action_cluster.pivot_offset = _action_cluster.size
		for c in _action_cluster.get_children():
			if c is Button:
				var b := c as Button
				b.custom_minimum_size = Vector2(maxf(48.0, b.custom_minimum_size.x), maxf(48.0, b.custom_minimum_size.y))


func apply_layout(p_left_handed: bool) -> void:
	left_handed = p_left_handed
	var sz: Vector2 = size if size.x > 100.0 else Vector2(1280, 720)
	if left_handed:
		_joy_origin = Vector2(sz.x - 130.0, sz.y - 135.0)
		_action_cluster.position = Vector2(28.0, sz.y - 256.0)
	else:
		_joy_origin = Vector2(130.0, sz.y - 135.0)
		_action_cluster.position = Vector2(sz.x - 296.0, sz.y - 256.0)
	if _move_touch_idx < 0:
		_joy_knob_pos = _joy_origin
	queue_redraw()


func _build_buttons() -> void:
	_action_cluster = Control.new()
	_action_cluster.custom_minimum_size = Vector2(270, 230)
	_action_cluster.size = Vector2(270, 230)
	_action_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_action_cluster)

	# Primary attack big thumb button (slot 0)
	var atk_btn := _make_pad_btn("ATK", Vector2(194, 152), Vector2(68, 68), func() -> void: cast_requested.emit(0))
	_skill_btns.append(atk_btn)

	# Skills 1..4 arranged cleanly in arc/grid around primary button
	var s_offsets: Array[Vector2] = [
		Vector2(118, 160),
		Vector2(118, 94),
		Vector2(186, 86),
		Vector2(186, 20),
	]
	for i in range(4):
		var slot_idx := i + 1
		var sb := _make_pad_btn("S%d" % slot_idx, s_offsets[i], Vector2(58, 56), func() -> void: cast_requested.emit(slot_idx))
		_skill_btns.append(sb)

	_dash_btn = _make_pad_btn("DASH", Vector2(46, 160), Vector2(62, 56), func() -> void: dash_requested.emit())
	_pot_btn = _make_pad_btn("HEAL", Vector2(46, 94), Vector2(62, 56), func() -> void: potion_requested.emit())
	_interact_btn = _make_pad_btn("ACT", Vector2(118, 20), Vector2(58, 56), func() -> void: interact_requested.emit())


func _make_pad_btn(lbl: String, pos: Vector2, min_sz: Vector2, cb: Callable) -> Button:
	var b := Button.new()
	b.text = lbl
	b.position = pos
	b.size = min_sz
	b.custom_minimum_size = min_sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(cb)
	_action_cluster.add_child(b)
	return b


func sync_cooldowns(skills: Array, cds: Array, mana: float, dash_cd: float) -> void:
	for i in range(mini(_skill_btns.size(), skills.size())):
		var sk: Dictionary = skills[i]
		var cd := float(cds[i]) if i < cds.size() else 0.0
		var tag := "ATK" if i == 0 else "S%d" % i
		_skill_btns[i].text = "%.1fs" % cd if cd > 0.05 else "%s\n%s" % [tag, str(sk["name"]).substr(0, 5)]
		_skill_btns[i].disabled = cd > 0.05 or mana < float(sk.get("mana_cost", 0.0))
	if _dash_btn != null:
		_dash_btn.text = "%.1fs" % dash_cd if dash_cd > 0.05 else "DASH"
		_dash_btn.disabled = dash_cd > 0.05


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var ev: InputEventScreenTouch = event
		var p: Vector2 = ev.position
		if ev.pressed:
			if _is_inside_action_buttons(p):
				return
			var move_side: bool = (p.x >= size.x * 0.5) if left_handed else (p.x < size.x * 0.5)
			if move_side and _move_touch_idx < 0:
				_move_touch_idx = ev.index
				if p.distance_to(_joy_origin) < 150.0:
					_update_joystick(p)
			elif not move_side and _aim_touch_idx < 0:
				_aim_touch_idx = ev.index
				_aim_anchor = p
				has_active_aim = true
		else:
			if ev.index == _move_touch_idx:
				_move_touch_idx = -1
				move_vec = Vector2.ZERO
				_joy_knob_pos = _joy_origin
				queue_redraw()
			elif ev.index == _aim_touch_idx:
				_aim_touch_idx = -1
	elif event is InputEventScreenDrag:
		var evd: InputEventScreenDrag = event
		if evd.index == _move_touch_idx:
			_update_joystick(evd.position)
		elif evd.index == _aim_touch_idx:
			var delta_v: Vector2 = evd.position - _aim_anchor
			if delta_v.length_squared() > 16.0:
				aim_dir = delta_v.normalized()
				has_active_aim = true
				queue_redraw()


func _update_joystick(p: Vector2) -> void:
	var diff: Vector2 = p - _joy_origin
	var clamped: Vector2 = diff.limit_length(JOY_RADIUS)
	_joy_knob_pos = _joy_origin + clamped
	move_vec = clamped / JOY_RADIUS
	if move_vec.length() < 0.12:
		move_vec = Vector2.ZERO
	queue_redraw()


func _is_inside_action_buttons(p: Vector2) -> bool:
	if _action_cluster == null:
		return false
	for c in _action_cluster.get_children():
		if c is Button and (c as Button).get_global_rect().has_point(p):
			return true
	return false


func _draw() -> void:
	draw_circle(_joy_origin, JOY_RADIUS, Color(0.08, 0.08, 0.12, 0.42))
	draw_arc(_joy_origin, JOY_RADIUS, 0.0, TAU, 32, Color(0.88, 0.75, 0.42, 0.55), 2.0)
	draw_circle(_joy_knob_pos, KNOB_RADIUS, Color(0.95, 0.82, 0.48, 0.72))
	if has_active_aim and _aim_touch_idx >= 0:
		draw_arc(_aim_anchor, 22.0, 0.0, TAU, 20, Color(0.98, 0.48, 0.30, 0.55), 2.0)
		draw_line(_aim_anchor, _aim_anchor + aim_dir * 30.0, Color(1.0, 0.78, 0.35, 0.75), 2.5)
