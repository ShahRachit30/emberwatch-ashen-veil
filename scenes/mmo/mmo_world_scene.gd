class_name MMOWorldScene
extends Control

## Coordinator scene wiring NetSession, WorldRenderer, InputController, and MMOHud.

signal exit_to_title_requested
signal open_settings_requested

const TILE_PX := MMOZoneBuilder.TILE_PX

var is_dedicated_server: bool = false
var net_session: NetSession
var renderer: WorldRenderer
var input_ctrl: InputController
var hud: MMOHud

var _built_zones: Dictionary = {}
var _current_zone_id: String = "emberwatch_hub"
var _me_data: Dictionary = {}
var _local_time: float = 0.0
var _client_net: ClientNetState = ClientNetState.new()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_client_net.configure(GameSession.data.mmo_balance)
	for zdef_v in GameSession.data.zones_list:
		var zdef: Dictionary = zdef_v
		_built_zones[str(zdef["id"])] = MMOZoneBuilder.build_zone(zdef)

	if not is_dedicated_server:
		Engine.max_fps = 60
		renderer = WorldRenderer.new()
		renderer.name = "WorldRenderer"
		add_child(renderer)
		renderer.setup(_built_zones)

		hud = MMOHud.new()
		hud.name = "MMOHud"
		add_child(hud)
		hud.setup(_built_zones)

		input_ctrl = InputController.new()
		input_ctrl.name = "InputController"
		add_child(input_ctrl)
		_wire_client_signals()

	net_session = NetSession.new()
	net_session.name = "NetSession"
	add_child(net_session)
	net_session.snapshot_received.connect(_on_snapshot_received)
	net_session.events_received.connect(_on_events_received)
	net_session.disconnected_from_server.connect(func() -> void:
		if hud != null:
			hud.push_chat("SYSTEM", "Disconnected from server.")
	)
	net_session.start_session(is_dedicated_server)

	if not is_dedicated_server:
		_sync_views()


func _wire_client_signals() -> void:
	input_ctrl.input_packet_ready.connect(func(mv: Vector2, aim: Vector2, slot: int, dash: bool, inter: bool, pot: bool) -> void:
		var seq: int = _client_net.next_input_seq
		net_session.send_input(mv, aim, slot, dash, inter, pot, seq, _client_net.last_acked_snap_seq)
	)
	input_ctrl.open_inventory_requested.connect(_open_inventory_modal)
	input_ctrl.open_quest_requested.connect(_open_quest_modal)
	input_ctrl.open_party_requested.connect(_open_party_modal)
	input_ctrl.open_settings_requested.connect(func() -> void: open_settings_requested.emit())
	input_ctrl.close_modals_requested.connect(hud.close_modals)
	input_ctrl.focus_chat_requested.connect(func() -> void: hud.chat_input.grab_focus())
	input_ctrl.release_chat_focus_requested.connect(func() -> void: hud.chat_input.release_focus())

	hud.cast_skill_requested.connect(func(slot: int) -> void: input_ctrl.local_cast_request = slot)
	hud.dash_requested.connect(func() -> void: input_ctrl.local_dash_req = true)
	hud.potion_requested.connect(func() -> void: input_ctrl.local_potion_req = true)
	hud.interact_requested.connect(func() -> void: input_ctrl.local_interact_req = true)
	hud.chat_submitted.connect(func(txt: String) -> void: net_session.send_chat(txt))
	hud.inventory_action_requested.connect(func(act: Dictionary) -> void: net_session.send_inventory_action(act))
	hud.npc_action_requested.connect(func(act: Dictionary) -> void: net_session.send_npc_action(act))
	hud.open_settings_requested.connect(func() -> void: open_settings_requested.emit())
	hud.exit_to_title_requested.connect(func() -> void: exit_to_title_requested.emit())


func _physics_process(delta: float) -> void:
	_local_time += delta
	net_session.step_server(delta, _me_data)
	if is_dedicated_server:
		return

	var modal_open: bool = hud.has_modal_open()
	var chat_focus: bool = hud.chat_input.has_focus()
	var aim_world: Vector2 = renderer.screen_to_world(get_viewport().get_mouse_position(), get_viewport_rect().size)
	var active_mv: Vector2 = input_ctrl.read_move_vec(modal_open or chat_focus)
	var zdata: Dictionary = _built_zones.get(_current_zone_id, {})
	var player_cfg: Dictionary = GameSession.data.mmo_balance.get("player", {})
	_client_net.predict_local_step(delta, active_mv, zdata, player_cfg)
	input_ctrl.poll_and_emit(delta, modal_open, chat_focus, aim_world)

	var sampled: Dictionary = _client_net.sample_world(float(Time.get_ticks_msec()))
	renderer.apply_sampled_world(sampled, net_session.local_peer_id(), _current_zone_id)

	var my_p: MMOPlayerState = _find_local_player()
	renderer.step_render(delta, _local_time, my_p)
	_sync_views()


func _unhandled_input(event: InputEvent) -> void:
	if is_dedicated_server:
		return
	input_ctrl.handle_unhandled_key(event, hud.has_modal_open(), hud.chat_input.has_focus())


func _on_snapshot_received(snap: Dictionary) -> void:
	var zdata: Dictionary = _built_zones.get(_current_zone_id, {})
	var player_cfg: Dictionary = GameSession.data.mmo_balance.get("player", {})
	var applied: bool = _client_net.ingest_packet(snap, net_session.local_peer_id(), float(Time.get_ticks_msec()), zdata, player_cfg)
	if not applied:
		return
	_current_zone_id = _client_net.current_zone_id
	_me_data = _client_net.me_data


func _on_events_received(events: Array) -> void:
	if is_dedicated_server or hud == null or renderer == null:
		return
	var my_id: int = net_session.local_peer_id()
	for ev_v in events:
		var ev: Dictionary = ev_v
		var etype := str(ev.get("type", ""))
		var ez := str(ev.get("zone_id", "all"))
		if ev.has("peer_id") and int(ev["peer_id"]) != my_id:
			continue
		if ez != "all" and ez != _current_zone_id and etype != "chat":
			continue
		match etype:
			"chat":
				hud.push_chat(str(ev.get("sender", "SYS")), str(ev.get("text", "")))
			"combat_text":
				var kind := str(ev.get("kind", "dmg"))
				var col := Color(0.96, 0.95, 0.88)
				if kind == "crit":
					col = Color(1.0, 0.82, 0.22)
					AudioBus.play_sfx("crit")
				elif kind == "dmg":
					AudioBus.play_sfx("hit")
				elif kind == "player_hurt":
					col = Color(1.0, 0.25, 0.25)
					AudioBus.play_sfx("hurt")
				elif kind == "heal":
					col = Color(0.35, 0.92, 0.48)
				elif kind == "xp":
					col = Color(0.68, 0.78, 1.0)
				elif kind == "loot":
					col = Color(1.0, 0.88, 0.40)
					AudioBus.play_sfx("pickup")
				var pos_v: Variant = ev["pos"]
				var p2: Vector2 = pos_v if pos_v is Vector2 else Vector2(float(pos_v[0]), float(pos_v[1]))
				renderer.add_popup(p2 + Vector2(-40, -14), str(ev["text"]), col, 0.85)
			"vfx":
				renderer.add_vfx(ev)
			"level_up":
				AudioBus.play_sfx("levelup")
				var pos_v: Variant = ev["pos"]
				var p2: Vector2 = pos_v if pos_v is Vector2 else Vector2(float(pos_v[0]), float(pos_v[1]))
				renderer.add_popup(p2 + Vector2(-40, -24), "LEVEL %d!" % int(ev["level"]), Color(1.0, 0.9, 0.35), 1.3)
			"zone_changed":
				_current_zone_id = str(ev["zone_id"])
				AudioBus.play_sfx("step")
			"open_npc":
				hud.open_npc_modal(str(ev["role"]), str(ev["name"]), _me_data, true)


func _find_local_player() -> MMOPlayerState:
	if renderer == null:
		return null
	var my_id: int = net_session.local_peer_id()
	for p in renderer.parsed_players:
		if p.peer_id == my_id:
			return p
	return null


func _sync_views() -> void:
	if hud == null or renderer == null:
		return
	hud.sync_state(_current_zone_id, net_session.local_peer_id(), _find_local_player(), renderer.parsed_players, renderer.parsed_monsters, _me_data)


func _is_near_npc(role: String) -> bool:
	var my_p: MMOPlayerState = _find_local_player()
	if my_p == null:
		return false
	var zdef: Dictionary = _built_zones.get(_current_zone_id, {}).get("def", {})
	var npc_range: float = float(GameSession.data.mmo_balance.get("server", {}).get("npc_interact_range_px", 72.0))
	for npc_v in zdef.get("npcs", []):
		var npc: Dictionary = npc_v
		if str(npc.get("role", "")) != role:
			continue
		var np: Array = npc.get("pos", [0, 0])
		var npos := Vector2((float(np[0]) + 0.5) * TILE_PX, (float(np[1]) + 0.5) * TILE_PX)
		if (npos - my_p.pos).length() <= npc_range:
			return true
	return false


func _open_inventory_modal() -> void:
	hud.open_inventory_modal(_me_data)


func _open_quest_modal() -> void:
	hud.open_npc_modal("quest", "Marshal Vance — Quest Log", _me_data, _is_near_npc("quest"))


func _open_party_modal() -> void:
	hud.open_party_modal(_current_zone_id, renderer.parsed_players, _me_data)
