class_name InputController
extends Node

## Captures keyboard/mouse gameplay inputs and forwards throttled input packets.

signal input_packet_ready(move_vec: Vector2, aim_pos: Vector2, cast_slot: int, dash: bool, interact: bool, potion: bool)
signal open_inventory_requested
signal open_quest_requested
signal open_party_requested
signal open_talents_requested
signal open_settings_requested
signal open_help_requested
signal close_modals_requested
signal focus_chat_requested
signal release_chat_focus_requested

var local_cast_request: int = -1
var local_dash_req: bool = false
var local_interact_req: bool = false
var local_potion_req: bool = false
var current_move_vec: Vector2 = Vector2.ZERO
var _input_send_accum: float = 0.0


func read_move_vec(blocked: bool, touch_move: Vector2 = Vector2.ZERO) -> Vector2:
	var mv := Vector2.ZERO
	if not blocked:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): mv.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): mv.y += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): mv.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): mv.x += 1.0
		if touch_move.length_squared() > 0.01:
			mv += touch_move
		mv = mv.limit_length(1.0)
	current_move_vec = mv
	return mv


func poll_and_emit(delta: float, modal_open: bool, chat_has_focus: bool, aim_world: Vector2, touch_move: Vector2 = Vector2.ZERO, touch_ui_active: bool = false) -> void:
	var blocked: bool = modal_open or chat_has_focus
	var move_vec := read_move_vec(blocked, touch_move)
	if not blocked and not touch_ui_active:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and local_cast_request < 0:
			local_cast_request = 0

	_input_send_accum += delta
	if _input_send_accum >= 0.05 or local_cast_request >= 0 or local_dash_req or local_interact_req or local_potion_req:
		_input_send_accum = 0.0
		input_packet_ready.emit(move_vec, aim_world, local_cast_request, local_dash_req, local_interact_req, local_potion_req)
		local_cast_request = -1
		local_dash_req = false
		local_interact_req = false
		local_potion_req = false


func handle_unhandled_key(event: InputEvent, modal_open: bool, chat_has_focus: bool) -> void:
	if not (event is InputEventKey):
		return
	var kev: InputEventKey = event
	if not kev.pressed or kev.echo:
		return
	if chat_has_focus:
		if kev.keycode == KEY_ESCAPE:
			release_chat_focus_requested.emit()
		return
	if modal_open:
		if kev.keycode == KEY_ESCAPE:
			close_modals_requested.emit()
		return
	match kev.keycode:
		KEY_1: local_cast_request = 1
		KEY_2: local_cast_request = 2
		KEY_3: local_cast_request = 3
		KEY_4: local_cast_request = 4
		KEY_SPACE: local_dash_req = true
		KEY_Q: local_potion_req = true
		KEY_F, KEY_E: local_interact_req = true
		KEY_I: open_inventory_requested.emit()
		KEY_L: open_quest_requested.emit()
		KEY_P: open_party_requested.emit()
		KEY_T: open_talents_requested.emit()
		KEY_F1: open_help_requested.emit()
		KEY_ENTER: focus_chat_requested.emit()
		KEY_ESCAPE: open_settings_requested.emit()
