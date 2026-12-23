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
var touch_ctrl: TouchControls

var _built_zones: Dictionary = {}
var _current_zone_id: String = "emberwatch_hub"
var _me_data: Dictionary = {}
var _local_time: float = 0.0
var _client_net: ClientNetState = ClientNetState.new()
var _onboarding: OnboardingManager = OnboardingManager.new()
var _onboarding_loaded: bool = false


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

		touch_ctrl = TouchControls.new()
		touch_ctrl.name = "TouchControls"
		touch_ctrl.left_handed = SettingsService.left_handed
		touch_ctrl.visible = SettingsService.is_touch_controls_enabled()
		touch_ctrl.apply_accessibility(SettingsService.touch_btn_scale, SettingsService.touch_btn_opacity)
		add_child(touch_ctrl)
		# Keep modals layered above touch controls
		move_child(hud, get_child_count() - 1)
		SettingsService.settings_changed.connect(_on_settings_changed)
		SettingsService.replay_tutorial_requested.connect(_on_replay_tutorial)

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
			hud.push_chat("SYSTEM", NetworkManager.last_disconnect_reason)
		NetworkManager.disconnect_net()
		call_deferred("emit_signal", "exit_to_title_requested")
	)
	net_session.start_session(is_dedicated_server)

	if not is_dedicated_server:
		_sync_views()
		AudioBus.set_zone_ambient(_current_zone_id)


func _wire_client_signals() -> void:
	input_ctrl.input_packet_ready.connect(func(mv: Vector2, aim: Vector2, slot: int, dash: bool, inter: bool, pot: bool) -> void:
		var seq: int = _client_net.next_input_seq
		net_session.send_input(mv, aim, slot, dash, inter, pot, seq, _client_net.last_acked_snap_seq)
		if mv.length_squared() > 0.05:
			_advance_onboarding("move")
		if slot == 0:
			_advance_onboarding("attack")
		elif slot >= 1 and slot <= 4:
			_advance_onboarding("skill")
		if dash:
			_advance_onboarding("dodge")
		if inter:
			_advance_onboarding("loot")
		if pot:
			_advance_onboarding("use_potion")
	)
	input_ctrl.open_inventory_requested.connect(_open_inventory_modal)
	input_ctrl.open_quest_requested.connect(_open_quest_modal)
	input_ctrl.open_party_requested.connect(_open_party_modal)
	input_ctrl.open_talents_requested.connect(_open_talents_modal)
	input_ctrl.open_settings_requested.connect(func() -> void: open_settings_requested.emit())
	input_ctrl.open_help_requested.connect(func() -> void: MMOModals.open_help_modal(hud))
	input_ctrl.close_modals_requested.connect(hud.close_modals)
	input_ctrl.focus_chat_requested.connect(func() -> void: hud.chat_input.grab_focus())
	input_ctrl.release_chat_focus_requested.connect(func() -> void: hud.chat_input.release_focus())

	hud.cast_skill_requested.connect(func(slot: int) -> void: input_ctrl.local_cast_request = slot)
	hud.dash_requested.connect(func() -> void: input_ctrl.local_dash_req = true)
	hud.potion_requested.connect(func() -> void: input_ctrl.local_potion_req = true)
	hud.interact_requested.connect(func() -> void: input_ctrl.local_interact_req = true)
	hud.chat_submitted.connect(func(txt: String) -> void: net_session.send_chat(txt))
	hud.inventory_action_requested.connect(func(act: Dictionary) -> void:
		net_session.send_inventory_action(act)
		var ak: String = str(act.get("kind", ""))
		if ak == "move" or ak == "auto_pack" or ak == "rotate":
			_advance_onboarding("place_item")
		elif ak == "equip":
			_advance_onboarding("equip_item")
		elif ak == "use":
			_advance_onboarding("use_potion")
	)
	hud.npc_action_requested.connect(func(act: Dictionary) -> void:
		net_session.send_npc_action(act)
		var nk: String = str(act.get("kind", ""))
		if nk == "accept_quest":
			_advance_onboarding("accept_quest")
		elif nk == "enter_rift":
			_advance_onboarding("enter_rift")
	)
	hud.open_settings_requested.connect(func() -> void: open_settings_requested.emit())
	hud.open_help_requested.connect(func() -> void: MMOModals.open_help_modal(hud))
	hud.skip_tutorial_requested.connect(func() -> void:
		_onboarding.skip()
		_push_onboarding_sync()
		hud.push_chat("SYSTEM", tr("ONBOARD_COMPLETE"))
	)
	hud.exit_to_title_requested.connect(func() -> void: exit_to_title_requested.emit())

	touch_ctrl.cast_requested.connect(func(slot: int) -> void: input_ctrl.local_cast_request = slot)
	touch_ctrl.dash_requested.connect(func() -> void: input_ctrl.local_dash_req = true)
	touch_ctrl.potion_requested.connect(func() -> void: input_ctrl.local_potion_req = true)
	touch_ctrl.interact_requested.connect(func() -> void: input_ctrl.local_interact_req = true)


func _on_settings_changed() -> void:
	if touch_ctrl != null:
		touch_ctrl.visible = SettingsService.is_touch_controls_enabled()
		touch_ctrl.apply_layout(SettingsService.left_handed)
		touch_ctrl.apply_accessibility(SettingsService.touch_btn_scale, SettingsService.touch_btn_opacity)
	if hud != null:
		hud.apply_touch_layout(SettingsService.is_touch_controls_enabled(), SettingsService.left_handed)
	if renderer != null:
		renderer.apply_quality_preset(SettingsService.quality_preset)


func _physics_process(delta: float) -> void:
	_local_time += delta
	net_session.step_server(delta, _me_data)
	if is_dedicated_server:
		return

	var modal_open: bool = hud.has_modal_open()
	var chat_focus: bool = hud.chat_input.has_focus()
	var touch_on: bool = touch_ctrl != null and touch_ctrl.visible and not modal_open and not chat_focus
	if touch_ctrl != null:
		touch_ctrl.visible = SettingsService.is_touch_controls_enabled() and not modal_open
	var touch_mv: Vector2 = touch_ctrl.move_vec if touch_on else Vector2.ZERO
	var my_p_pre: MMOPlayerState = _find_local_player()
	var aim_world: Vector2 = renderer.screen_to_world(get_viewport().get_mouse_position(), get_viewport_rect().size)
	if touch_on and touch_ctrl.has_active_aim and my_p_pre != null:
		aim_world = my_p_pre.pos + touch_ctrl.aim_dir * 140.0
	var active_mv: Vector2 = input_ctrl.read_move_vec(modal_open or chat_focus, touch_mv)
	var zdata: Dictionary = _built_zones.get(_current_zone_id, {})
	var player_cfg: Dictionary = GameSession.data.mmo_balance.get("player", {})
	_client_net.predict_local_step(delta, active_mv, zdata, player_cfg)
	input_ctrl.poll_and_emit(delta, modal_open, chat_focus, aim_world, touch_mv, touch_on)

	var sampled: Dictionary = _client_net.sample_world(float(Time.get_ticks_msec()))
	renderer.apply_sampled_world(sampled, net_session.local_peer_id(), _current_zone_id)

	var my_p: MMOPlayerState = _find_local_player()
	renderer.step_render(delta, _local_time, my_p)
	_sync_views()
	hud.step_perf_overlay(delta, _client_net, renderer)
	if touch_ctrl != null and touch_ctrl.visible and my_p != null:
		var skills: Array = GameSession.data.skills_by_class.get(my_p.class_id, [])
		var cds: Array = _me_data.get("cooldowns", [0, 0, 0, 0, 0])
		touch_ctrl.sync_cooldowns(skills, cds, my_p.mana, float(_me_data.get("dash_cd", 0.0)))


func _unhandled_input(event: InputEvent) -> void:
	if is_dedicated_server:
		return
	input_ctrl.handle_unhandled_key(event, hud.has_modal_open(), hud.chat_input.has_focus())


func _on_snapshot_received(snap: Dictionary) -> void:
	if snap.has("zone_data"):
		var zd: Dictionary = snap["zone_data"]
		var r_zid := str(zd.get("id", snap.get("zone_id", "")))
		if not r_zid.is_empty():
			_built_zones[r_zid] = zd
	var zdata: Dictionary = _built_zones.get(str(snap.get("zone_id", _current_zone_id)), _built_zones.get(_current_zone_id, {}))
	var player_cfg: Dictionary = GameSession.data.mmo_balance.get("player", {})
	var applied: bool = _client_net.ingest_packet(snap, net_session.local_peer_id(), float(Time.get_ticks_msec()), zdata, player_cfg)
	if not applied:
		return
	_current_zone_id = _client_net.current_zone_id
	_me_data = _client_net.me_data
	if not _onboarding_loaded and _me_data.has("onboarding"):
		_onboarding_loaded = true
		_onboarding.load_from_dict(_me_data["onboarding"] as Dictionary)
	if _current_zone_id.begins_with("rift_"):
		_advance_onboarding("enter_rift")
	AudioBus.set_zone_ambient(_current_zone_id)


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
				elif kind == "iframe":
					col = Color(0.45, 0.90, 1.0)
				var pos_v: Variant = ev["pos"]
				var p2: Vector2 = pos_v if pos_v is Vector2 else Vector2(float(pos_v[0]), float(pos_v[1]))
				var pop_sz: int = 14 if kind == "crit" else 11
				renderer.add_popup(p2 + Vector2(-45, -16), str(ev["text"]), col, 0.95 if kind == "crit" else 0.85, pop_sz)
			"vfx":
				renderer.add_vfx(ev)
				var vkind := str(ev.get("kind", ""))
				if vkind == "hit_impact":
					renderer.trigger_shake(int(ev.get("dmg", 4)), bool(ev.get("crit", false)))
				elif vkind == "player_hit":
					renderer.trigger_shake(int(ev.get("dmg", 6)), false)
			"level_up":
				AudioBus.play_sfx("levelup")
				var pos_v: Variant = ev["pos"]
				var p2: Vector2 = pos_v if pos_v is Vector2 else Vector2(float(pos_v[0]), float(pos_v[1]))
				renderer.add_popup(p2 + Vector2(-40, -24), "LEVEL %d!" % int(ev["level"]), Color(1.0, 0.9, 0.35), 1.3, 14)
			"zone_changed":
				_current_zone_id = str(ev["zone_id"])
				AudioBus.set_zone_ambient(_current_zone_id)
				AudioBus.play_sfx("step")
			"open_npc":
				hud.open_npc_modal(str(ev["role"]), str(ev["name"]), _me_data, true)
			"open_rift":
				MMOModals.open_rift_modal(hud, int(ev.get("daily_seed", RiftManager.get_daily_rift_seed())), _me_data)
			"rift_ended":
				MMOModals.open_rift_result_modal(hud, ev)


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
	hud.sync_onboarding(_onboarding, SettingsService.is_touch_controls_enabled())


func _notification(what: int) -> void:
	if is_dedicated_server:
		return
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			AudioServer.set_bus_mute(0, true)
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			AudioServer.set_bus_mute(0, false)
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if hud != null and hud.has_modal_open():
				hud.close_modals()
			else:
				open_settings_requested.emit()


func _exit_tree() -> void:
	if SettingsService.settings_changed.is_connected(_on_settings_changed):
		SettingsService.settings_changed.disconnect(_on_settings_changed)
	if SettingsService.replay_tutorial_requested.is_connected(_on_replay_tutorial):
		SettingsService.replay_tutorial_requested.disconnect(_on_replay_tutorial)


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
	_advance_onboarding("open_bag")


func _advance_onboarding(action_id: String) -> void:
	if _onboarding.record_action(action_id):
		_push_onboarding_sync()
		if not _onboarding.is_active() and hud != null:
			hud.push_chat("SYSTEM", tr("ONBOARD_COMPLETE"))


func _on_replay_tutorial() -> void:
	_onboarding.replay()
	_push_onboarding_sync()


func _push_onboarding_sync() -> void:
	if net_session != null:
		net_session.send_npc_action({"kind": "onboarding_update", "step": _onboarding.step_index, "completed": _onboarding.completed, "skipped": _onboarding.skipped})


func _open_quest_modal() -> void:
	hud.open_npc_modal("quest", "Marshal Vance — Quest Log", _me_data, _is_near_npc("quest"))


func _open_party_modal() -> void:
	hud.open_party_modal(_current_zone_id, renderer.parsed_players, _me_data)


func _open_talents_modal() -> void:
	MMOModals.open_talents_modal(hud, _me_data)
