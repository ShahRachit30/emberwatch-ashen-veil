class_name TitleScreen
extends Control

## 2D Action MMORPG Title & Host/Join Server Lobby.

signal enter_mmo_world_requested
signal enter_classic_roguelike_requested(class_id: String, custom_seed: int)
signal open_settings_requested

var _name_input: LineEdit
var _ip_input: LineEdit
var _port_input: LineEdit
var _ws_url_input: LineEdit
var _transport_toggle: CheckButton
var _enet_row: HBoxContainer
var _ai_allies_chk: CheckButton
var _selected_class: String = "warden"
var _class_buttons: Dictionary = {}
var _sprite_preview: TextureRect
var _class_info: Label
var _status_lbl: Label
var _continue_btn: Button
var _char_tex: Texture2D
var _anim_t: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Engine.max_fps = 60
	_char_tex = _load_tex("res://assets/art/rpg_characters.png")
	_build_ui()
	NetworkManager.connection_succeeded.connect(_on_client_connected)
	NetworkManager.connection_failed.connect(_on_client_failed)
	NetworkManager.reconnect_status_changed.connect(_on_reconnect_status)
	_refresh()
	if not NetworkManager.last_disconnect_reason.is_empty() and _status_lbl != null:
		_status_lbl.text = NetworkManager.last_disconnect_reason
		NetworkManager.last_disconnect_reason = ""


func _exit_tree() -> void:
	if NetworkManager.connection_succeeded.is_connected(_on_client_connected):
		NetworkManager.connection_succeeded.disconnect(_on_client_connected)
	if NetworkManager.connection_failed.is_connected(_on_client_failed):
		NetworkManager.connection_failed.disconnect(_on_client_failed)
	if NetworkManager.reconnect_status_changed.is_connected(_on_reconnect_status):
		NetworkManager.reconnect_status_changed.disconnect(_on_reconnect_status)


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var t: Texture2D = ResourceLoader.load(path)
		if t != null:
			return t
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null:
		return ImageTexture.create_from_image(img)
	return null


func _process(delta: float) -> void:
	_anim_t += delta * 4.0
	if _sprite_preview != null and _char_tex != null:
		var row := _class_row(_selected_class)
		var frame := int(_anim_t) % 4
		var at := AtlasTexture.new()
		at.atlas = _char_tex
		at.region = Rect2(frame * 24, row * 24, 24, 24)
		_sprite_preview.texture = at


func _class_row(cid: String) -> int:
	match cid:
		"rogue": return 1
		"arcanist": return 2
		"berserker": return 3
		_: return 0


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.06, 0.08, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 16)
	margin.add_child(root_vbox)

	# Header
	var hdr := Label.new()
	hdr.text = tr("GAME_TITLE")
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_override("font", DungeonTheme.get_title_font())
	hdr.add_theme_font_size_override("font_size", 28)
	hdr.add_theme_color_override("font_color", Color(0.96, 0.86, 0.62, 1.0))
	hdr.add_theme_color_override("font_shadow_color", Color(0.04, 0.03, 0.03, 0.95))
	hdr.add_theme_constant_override("shadow_offset_x", 3)
	hdr.add_theme_constant_override("shadow_offset_y", 3)
	root_vbox.add_child(hdr)

	var sub := Label.new()
	sub.text = "Real-Time 2D Action MMORPG  •  Hub Citadel, Hunting Grounds, World Bosses & LAN Co-op"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 15)
	root_vbox.add_child(sub)

	# Two-column body
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 20)
	root_vbox.add_child(cols)

	# Left Column: Character & Class
	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	left_panel.add_child(lv)

	var name_row := HBoxContainer.new()
	var nl := Label.new()
	nl.text = "Character Name:"
	nl.custom_minimum_size = Vector2(130, 0)
	name_row.add_child(nl)
	_name_input = LineEdit.new()
	_name_input.text = "Alden"
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.custom_minimum_size = Vector2(0, 42)
	name_row.add_child(_name_input)
	lv.add_child(name_row)

	var cls_btns := HBoxContainer.new()
	cls_btns.add_theme_constant_override("separation", 8)
	for cls in GameSession.data.classes_list:
		var cid := str(cls["id"])
		var b := Button.new()
		b.text = str(cls["name"])
		b.custom_minimum_size = Vector2(0, 48)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(_on_select_class.bind(cid))
		cls_btns.add_child(b)
		_class_buttons[cid] = b
	lv.add_child(cls_btns)

	var prev_row := HBoxContainer.new()
	prev_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prev_row.add_theme_constant_override("separation", 16)
	var spr_box := PanelContainer.new()
	spr_box.custom_minimum_size = Vector2(136, 136)
	_sprite_preview = TextureRect.new()
	_sprite_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sprite_preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	spr_box.add_child(_sprite_preview)
	prev_row.add_child(spr_box)

	_class_info = Label.new()
	_class_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_class_info.autowrap_mode = TextServer.AUTOWRAP_WORD
	_class_info.add_theme_font_size_override("font_size", 13)
	prev_row.add_child(_class_info)
	lv.add_child(prev_row)
	cols.add_child(left_panel)

	# Right Column: Host & Join Multiplayer
	var right_panel := PanelContainer.new()
	right_panel.custom_minimum_size = Vector2(440, 0)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 12)
	right_panel.add_child(rv)

	var host_hdr := Label.new()
	host_hdr.text = "HOST REALM (SOLO OR LAN SERVER)"
	host_hdr.add_theme_font_size_override("font_size", 16)
	host_hdr.add_theme_color_override("font_color", Color(0.95, 0.85, 0.58, 1.0))
	rv.add_child(host_hdr)

	_ai_allies_chk = CheckButton.new()
	_ai_allies_chk.text = "Spawn Roaming AI Adventurers"
	_ai_allies_chk.button_pressed = true
	_ai_allies_chk.custom_minimum_size = Vector2(0, 48)
	rv.add_child(_ai_allies_chk)

	_continue_btn = Button.new()
	_continue_btn.text = tr("BTN_HOST_CONTINUE")
	_continue_btn.custom_minimum_size = Vector2(0, 48)
	_continue_btn.pressed.connect(_on_host.bind(true))
	rv.add_child(_continue_btn)

	var host_btn := Button.new()
	host_btn.text = tr("BTN_HOST_NEW")
	host_btn.custom_minimum_size = Vector2(0, 50)
	host_btn.pressed.connect(_on_host.bind(false))
	rv.add_child(host_btn)

	var sep := HSeparator.new()
	rv.add_child(sep)

	var join_hdr := Label.new()
	join_hdr.text = "JOIN MULTIPLAYER SERVER"
	join_hdr.add_theme_font_size_override("font_size", 16)
	rv.add_child(join_hdr)

	_transport_toggle = CheckButton.new()
	_transport_toggle.text = "Use WebSocket Server URL (Web / Relay)"
	_transport_toggle.button_pressed = NetworkManager.is_web_platform()
	_transport_toggle.disabled = NetworkManager.is_web_platform()
	_transport_toggle.toggled.connect(func(_on: bool) -> void: _refresh_transport_ui())
	rv.add_child(_transport_toggle)

	_enet_row = HBoxContainer.new()
	_enet_row.add_theme_constant_override("separation", 8)
	_ip_input = LineEdit.new()
	_ip_input.text = "127.0.0.1"
	_ip_input.placeholder_text = "Server IP"
	_ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_input.custom_minimum_size = Vector2(0, 42)
	_enet_row.add_child(_ip_input)
	_port_input = LineEdit.new()
	_port_input.text = "7777"
	_port_input.custom_minimum_size = Vector2(88, 42)
	_enet_row.add_child(_port_input)
	rv.add_child(_enet_row)

	_ws_url_input = LineEdit.new()
	_ws_url_input.text = NetworkManager.server_url
	_ws_url_input.placeholder_text = "Server URL (e.g. wss://your-server.example/ws or ws://127.0.0.1:7777)"
	_ws_url_input.custom_minimum_size = Vector2(0, 42)
	rv.add_child(_ws_url_input)
	_refresh_transport_ui()

	var join_btn := Button.new()
	join_btn.text = tr("BTN_JOIN_SERVER")
	join_btn.custom_minimum_size = Vector2(0, 48)
	join_btn.pressed.connect(_on_join)
	rv.add_child(join_btn)

	_status_lbl = Label.new()
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_status_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status_lbl.add_theme_color_override("font_color", Color(0.85, 0.78, 0.55, 1.0))
	rv.add_child(_status_lbl)

	var set_btn := Button.new()
	set_btn.text = tr("BTN_SETTINGS")
	set_btn.custom_minimum_size = Vector2(0, 48)
	set_btn.pressed.connect(func() -> void: open_settings_requested.emit())
	rv.add_child(set_btn)

	var classic_btn := Button.new()
	classic_btn.text = tr("BTN_CLASSIC_MODE")
	classic_btn.custom_minimum_size = Vector2(0, 48)
	classic_btn.pressed.connect(func() -> void:
		AudioBus.play_sfx("step")
		enter_classic_roguelike_requested.emit(_selected_class, 0)
	)
	rv.add_child(classic_btn)
	cols.add_child(right_panel)


func _refresh() -> void:
	_continue_btn.visible = SaveService.has_mmo_character()
	for cid in _class_buttons.keys():
		var b: Button = _class_buttons[cid]
		var cname := str(GameSession.data.classes[cid]["name"])
		b.text = ("> " + cname) if cid == _selected_class else cname

	var cls: Dictionary = GameSession.data.classes.get(_selected_class, {})
	var skills: Array = GameSession.data.skills_by_class.get(_selected_class, [])
	var skill_lines: Array[String] = []
	for s in skills:
		var key := "LMB" if int(s["slot"]) == 0 else str(s["slot"])
		skill_lines.append("  [%s] %s — %s" % [key, str(s["name"]), str(s["desc"])])

	_class_info.text = "%s\n%s\n\nSkills:\n%s" % [
		str(cls.get("name", "")).to_upper(),
		str(cls.get("description", "")),
		"\n".join(skill_lines),
	]


func _refresh_transport_ui() -> void:
	var use_ws: bool = NetworkManager.is_web_platform() or (_transport_toggle != null and _transport_toggle.button_pressed)
	if _enet_row != null:
		_enet_row.visible = not use_ws
	if _ws_url_input != null:
		_ws_url_input.visible = use_ws


func _on_select_class(cid: String) -> void:
	_selected_class = cid
	AudioBus.play_sfx("step")
	_refresh()


func _on_host(load_saved: bool) -> void:
	NetworkManager.auto_reconnect_enabled = false
	NetworkManager.cancel_reconnect()
	NetworkManager.local_player_name = _name_input.text.strip_edges()
	NetworkManager.local_class_id = _selected_class
	NetworkManager.load_saved_character = load_saved
	var port: int = int(_port_input.text) if _port_input.text.is_valid_int() else 7777
	var use_ws: bool = _transport_toggle != null and _transport_toggle.button_pressed
	var err := NetworkManager.host_world(port, _ai_allies_chk.button_pressed, use_ws)
	if err != OK:
		_status_lbl.text = "Failed to host on port %d (code %d). Try another port or join." % [port, err]
		return
	AudioBus.play_sfx("pickup")
	enter_mmo_world_requested.emit()


func _on_join() -> void:
	NetworkManager.auto_reconnect_enabled = true
	NetworkManager.local_player_name = _name_input.text.strip_edges()
	NetworkManager.local_class_id = _selected_class
	NetworkManager.load_saved_character = false
	var port: int = int(_port_input.text) if _port_input.text.is_valid_int() else 7777
	var use_ws: bool = NetworkManager.is_web_platform() or (_transport_toggle != null and _transport_toggle.button_pressed)
	var target: String = _ws_url_input.text if use_ws else _ip_input.text
	var err := NetworkManager.join_world(target, port, use_ws)
	if err != OK:
		_status_lbl.text = "Error creating client (code %d)." % err
		return
	_status_lbl.text = "Connecting to %s..." % (target if use_ws else "%s:%d" % [target, port])


func _on_client_connected() -> void:
	AudioBus.play_sfx("pickup")
	enter_mmo_world_requested.emit()


func _on_client_failed(reason: String) -> void:
	_status_lbl.text = reason


func _on_reconnect_status(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg
