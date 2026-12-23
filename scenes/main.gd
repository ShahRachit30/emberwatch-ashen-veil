extends Control

## Root scene controller switching between Welcome, Lobby, 2D MMORPG World,
## Settings, Classic Roguelike, and Headless Dedicated Server (--server).

const MMO_WORLD_SCENE: PackedScene = preload("res://scenes/mmo/mmo_world_scene.tscn")

var _current_screen: Node = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var all_args: PackedStringArray = OS.get_cmdline_args()
	if args.has("--smoke-ws-client") or all_args.has("--smoke-ws-client"):
		_start_ws_smoke_client(args, all_args)
		return
	if args.has("--smoke-classic") or all_args.has("--smoke-classic"):
		call_deferred("_run_classic_ui_smoke")
		return
	var is_server := args.has("--server") or all_args.has("--server")
	if is_server:
		_start_dedicated_server(args, all_args)
		return

	SettingsService.settings_changed.connect(_apply_theme)
	_apply_theme()
	_show_welcome()
	if args.has("--capture-media") or all_args.has("--capture-media"):
		var cap := MediaCapture.new(self)
		add_child(cap)


func _parse_port(user_args: PackedStringArray, all_args: PackedStringArray, fallback: int) -> int:
	var port: int = fallback
	for list_raw in [user_args, all_args]:
		var list: PackedStringArray = list_raw
		for a_idx in range(list.size()):
			var a: String = list[a_idx]
			if a.begins_with("--port="):
				var p_str: String = a.substr(7)
				if p_str.is_valid_int():
					port = clampi(int(p_str), 1024, 65535)
	return port


func _start_ws_smoke_client(user_args: PackedStringArray, all_args: PackedStringArray) -> void:
	var port: int = _parse_port(user_args, all_args, 17799)
	var bot := WsSmokeClient.new()
	add_child(bot)
	bot.start(port)


func _parse_int_opt(user_args: PackedStringArray, all_args: PackedStringArray, prefix: String, env_key: String, fallback: int) -> int:
	for a in user_args:
		if a.begins_with(prefix) and a.substr(prefix.length()).is_valid_int():
			return int(a.substr(prefix.length()))
	for a in all_args:
		if a.begins_with(prefix) and a.substr(prefix.length()).is_valid_int():
			return int(a.substr(prefix.length()))
	if not env_key.is_empty() and OS.has_environment(env_key):
		var ev: String = OS.get_environment(env_key).strip_edges()
		if ev.is_valid_int():
			return int(ev)
	return fallback


func _parse_str_opt(user_args: PackedStringArray, all_args: PackedStringArray, prefix: String, env_key: String, fallback: String) -> String:
	for a in user_args:
		if a.begins_with(prefix):
			return a.substr(prefix.length()).strip_edges()
	for a in all_args:
		if a.begins_with(prefix):
			return a.substr(prefix.length()).strip_edges()
	if not env_key.is_empty() and OS.has_environment(env_key):
		var ev: String = OS.get_environment(env_key).strip_edges()
		if not ev.is_empty():
			return ev
	return fallback


func _start_dedicated_server(user_args: PackedStringArray, all_args: PackedStringArray) -> void:
	var srv_cfg: Dictionary = GameSession.data.mmo_balance.get("server", {})
	var port: int = clampi(_parse_int_opt(user_args, all_args, "--port=", "PORT", int(srv_cfg.get("default_port", NetworkManager.DEFAULT_PORT))), 1024, 65535)
	var max_cl: int = clampi(_parse_int_opt(user_args, all_args, "--max-clients=", "MAX_CLIENTS", int(srv_cfg.get("max_clients", 16))), 1, 64)
	var tick_hz: int = clampi(_parse_int_opt(user_args, all_args, "--tick-rate=", "TICK_RATE_HZ", int(srv_cfg.get("tick_rate_hz", 20))), 5, 60)
	var h_port: int = _parse_int_opt(user_args, all_args, "--health-port=", "HEALTH_PORT", int(srv_cfg.get("health_port", 8080)))
	var c_dir: String = _parse_str_opt(user_args, all_args, "--char-store=", "CHAR_STORE_DIR", "")
	var ai_allies: bool = not (user_args.has("--no-ai-allies") or all_args.has("--no-ai-allies"))
	var use_ws: bool = user_args.has("--ws") or all_args.has("--ws") or user_args.has("--websocket") or all_args.has("--websocket") or OS.get_environment("USE_WEBSOCKET") == "1"

	NetworkManager.max_clients_limit = max_cl
	NetworkManager.tick_rate_override = tick_hz
	NetworkManager.health_port = maxi(0, h_port)
	NetworkManager.char_store_dir_override = c_dir

	var err := NetworkManager.host_world(port, ai_allies, use_ws)
	if err != OK:
		push_error("Dedicated server failed to bind port %d (err %d)" % [port, err])
		get_tree().quit(1)
		return

	print("[DEDICATED SERVER] Transport: %s on port %d" % ["WebSocket" if use_ws else "ENet", port])
	var world_sc: MMOWorldScene = MMO_WORLD_SCENE.instantiate()
	world_sc.is_dedicated_server = true
	add_child(world_sc)
	_current_screen = world_sc


func _apply_theme() -> void:
	theme = DungeonTheme.build(SettingsService.get_accent_color(), SettingsService.ui_scale, SettingsService.high_contrast_hud)


func _clear_screen() -> void:
	if _current_screen != null:
		_current_screen.queue_free()
		_current_screen = null


func _show_welcome() -> void:
	_clear_screen()
	var ws: WelcomeScreen = load("res://scenes/welcome/welcome_screen.tscn").instantiate()
	ws.continue_requested.connect(_show_title)
	add_child(ws)
	_current_screen = ws


func _show_title() -> void:
	_clear_screen()
	var ts: TitleScreen = load("res://scenes/title/title_screen.tscn").instantiate()
	ts.enter_mmo_world_requested.connect(_show_mmo_world)
	ts.enter_classic_roguelike_requested.connect(_show_classic_dungeon)
	ts.open_settings_requested.connect(_open_settings)
	add_child(ts)
	_current_screen = ts


func _show_classic_dungeon(class_id: String, seed_val: int = 0) -> void:
	_clear_screen()
	GameSession.start_new_run(seed_val, class_id)
	var ds: DungeonScreen = load("res://scenes/dungeon/dungeon_screen.tscn").instantiate()
	ds.open_settings_requested.connect(_open_settings)
	ds.run_ended_requested.connect(_show_classic_death)
	add_child(ds)
	_current_screen = ds


func _show_classic_death(summary: Dictionary, class_id: String) -> void:
	_clear_screen()
	var dth: DeathScreen = load("res://scenes/death/death_screen.tscn").instantiate()
	dth.setup(summary, class_id)
	dth.retry_same_seed_requested.connect(func(s: int, cid: String) -> void: _show_classic_dungeon(cid, s))
	dth.return_to_title_requested.connect(_show_title)
	add_child(dth)
	_current_screen = dth


func _show_mmo_world() -> void:
	_clear_screen()
	var world_sc: MMOWorldScene = MMO_WORLD_SCENE.instantiate()
	world_sc.open_settings_requested.connect(_open_settings)
	world_sc.exit_to_title_requested.connect(_show_title)
	add_child(world_sc)
	_current_screen = world_sc


func _open_settings() -> void:
	var so: SettingsOverlay = load("res://scenes/settings/settings_overlay.tscn").instantiate()
	add_child(so)


func _run_classic_ui_smoke() -> void:
	_show_classic_dungeon("warden", 1337)
	await get_tree().process_frame
	if not (_current_screen is DungeonScreen):
		push_error("[CLASSIC_SMOKE] Failed to mount DungeonScreen")
		get_tree().quit(1)
		return
	var summary := {
		"seed": 1337,
		"depth_reached": 2,
		"turns": 15,
		"kills": 2,
		"level": 2,
		"victory": false,
		"killed_by": "Crypt Rat",
		"cause_of_death": "Slain on Floor 2",
	}
	_show_classic_death(summary, "warden")
	await get_tree().process_frame
	if not (_current_screen is DeathScreen):
		push_error("[CLASSIC_SMOKE] Failed to mount DeathScreen")
		get_tree().quit(1)
		return
	_show_title()
	await get_tree().process_frame
	if not (_current_screen is TitleScreen):
		push_error("[CLASSIC_SMOKE] Failed to return to TitleScreen")
		get_tree().quit(1)
		return
	print("CLASSIC_UI_SMOKE_PASSED")
	get_tree().quit(0)
