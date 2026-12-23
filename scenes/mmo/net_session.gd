class_name NetSession
extends Node

## Owns the authoritative MMOServerWorld instance and all ENet/Multiplayer @rpc endpoints.

signal snapshot_received(snap: Dictionary)
signal events_received(events: Array)
signal disconnected_from_server

var is_dedicated_server: bool = false
var server_world: MMOServerWorld = null
var health_endpoint: HealthEndpoint = null
var _net_sync_accum: float = 0.0
var _autosave_accum: float = 0.0
var _shutdown_flushed: bool = false


func start_session(dedicated: bool) -> void:
	is_dedicated_server = dedicated
	_shutdown_flushed = false
	if NetworkManager.is_authority():
		if get_tree() != null:
			get_tree().set_auto_accept_quit(false)
		server_world = MMOServerWorld.new()
		server_world.initialize(GameSession.data, 4242, NetworkManager.spawn_ai_allies)
		server_world.max_clients_override = NetworkManager.max_clients_limit
		server_world.enable_character_store(NetworkManager.char_store_dir_override)
		NetworkManager.peer_connected_id.connect(_on_server_peer_joined)
		NetworkManager.peer_disconnected_id.connect(_on_server_peer_left)
		if is_dedicated_server:
			if NetworkManager.health_port > 0:
				health_endpoint = HealthEndpoint.new()
				var herr: int = health_endpoint.start(NetworkManager.health_port)
				if herr == OK:
					print("[DEDICATED SERVER] Health endpoint listening on :%d/healthz" % NetworkManager.health_port)
				else:
					push_warning("[DEDICATED SERVER] Could not bind health port %d (err=%d)" % [NetworkManager.health_port, herr])
			print("[DEDICATED SERVER] Hosting Emberwatch: Ashen Veil on port %d (store: %s)" % [NetworkManager.host_port, server_world.character_store.store_dir])
		else:
			var ident: Dictionary = CharacterStore.load_or_create_client_identity()
			var saved: Dictionary = {}
			if NetworkManager.load_saved_character:
				var auth_res: Dictionary = server_world.character_store.authenticate_or_create(str(ident["player_id"]), str(ident["token"]))
				if bool(auth_res.get("ok", false)) and not bool(auth_res.get("is_new", true)):
					saved = (auth_res.get("character", {}) as Dictionary).duplicate(true)
				else:
					saved = SaveService.load_mmo_character()
			else:
				server_world.character_store.authenticate_or_create(str(ident["player_id"]), str(ident["token"]))
			var ps: MMOPlayerState = server_world.register_player(1, NetworkManager.local_player_name, NetworkManager.local_class_id, saved)
			ps.player_id = str(ident["player_id"])
			server_world.save_player_by_peer(1)
			rpc_reliable_snapshot(server_world.build_full_snapshot("emberwatch_hub", 1))
			events_received.emit([{"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "Hosting Emberwatch: Ashen Veil on port %d." % NetworkManager.host_port}])
	else:
		if not NetworkManager.server_disconnected.is_connected(_on_network_server_disconnected):
			NetworkManager.server_disconnected.connect(_on_network_server_disconnected)
		var ident: Dictionary = CharacterStore.load_or_create_client_identity()
		rpc_client_hello.rpc_id(1, NetworkManager.local_player_name, NetworkManager.local_class_id, str(ident["player_id"]), str(ident["token"]), ServerGuard.PROTOCOL_VERSION)


func _on_network_server_disconnected() -> void:
	if NetworkManager.last_disconnect_reason.is_empty():
		NetworkManager.last_disconnect_reason = "Disconnected from server (connection lost or server restarted)."
	disconnected_from_server.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		flush_server_saves()
		if get_tree() != null:
			get_tree().quit(0)


func _exit_tree() -> void:
	flush_server_saves()
	if NetworkManager.peer_connected_id.is_connected(_on_server_peer_joined):
		NetworkManager.peer_connected_id.disconnect(_on_server_peer_joined)
	if NetworkManager.peer_disconnected_id.is_connected(_on_server_peer_left):
		NetworkManager.peer_disconnected_id.disconnect(_on_server_peer_left)
	if NetworkManager.server_disconnected.is_connected(_on_network_server_disconnected):
		NetworkManager.server_disconnected.disconnect(_on_network_server_disconnected)


func flush_server_saves() -> void:
	if health_endpoint != null:
		health_endpoint.stop()
	if _shutdown_flushed or server_world == null or not NetworkManager.is_authority():
		return
	_shutdown_flushed = true
	var saved_cnt: int = server_world.save_all_players()
	if is_dedicated_server:
		print("[DEDICATED SERVER] Flushed %d character save(s) on shutdown." % saved_cnt)


func local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()


func step_server(delta: float, cached_me_data: Dictionary) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
	if health_endpoint != null:
		var expected_proto: int = int(GameSession.data.mmo_balance.get("server", {}).get("protocol_version", ServerGuard.PROTOCOL_VERSION))
		health_endpoint.poll(server_world, server_world.max_clients_override if server_world.max_clients_override > 0 else 16, expected_proto)
	var evs: Array = server_world.step(delta)
	if not evs.is_empty():
		for ev_v in evs:
			var ev: Dictionary = ev_v
			if str(ev.get("type", "")) == "zone_changed":
				var z_pid: int = int(ev.get("peer_id", 1))
				var z_id: String = str(ev.get("zone_id", "emberwatch_hub"))
				_send_reliable_snap(z_pid, server_world.build_full_snapshot(z_id, z_pid))
		if multiplayer.multiplayer_peer != null and multiplayer.get_peers().size() > 0:
			rpc_receive_events.rpc(evs)
		elif not is_dedicated_server:
			rpc_receive_events(evs)

	_net_sync_accum += delta
	var default_hz: float = float(GameSession.data.mmo_balance.get("server", {}).get("tick_rate_hz", 20))
	var eff_hz: float = float(NetworkManager.tick_rate_override) if NetworkManager.tick_rate_override > 0 else default_hz
	var tick_dt: float = 1.0 / maxf(5.0, eff_hz)
	if _net_sync_accum >= tick_dt:
		_net_sync_accum = 0.0
		for pid_v in server_world.players.keys():
			var pid: int = int(pid_v)
			if is_dedicated_server and pid == 1:
				continue
			var snap: Dictionary = server_world.build_delta_snapshot(pid)
			if snap.is_empty():
				continue
			if int(snap.get("full", 0)) == 1:
				_send_reliable_snap(pid, snap)
			elif pid == 1:
				rpc_zone_snapshot(snap)
			else:
				rpc_zone_snapshot.rpc_id(pid, snap)

	_autosave_accum += delta
	var autosave_dt: float = maxf(2.0, float(GameSession.data.mmo_balance.get("server", {}).get("autosave_interval_sec", 12.0)))
	if _autosave_accum >= autosave_dt:
		_autosave_accum = 0.0
		server_world.save_all_players()
		if not is_dedicated_server and not cached_me_data.is_empty():
			SaveService.save_mmo_character(cached_me_data)


func send_input(move_vec: Vector2, aim_pos: Vector2, cast_slot: int, dash: bool, interact: bool, potion: bool, seq: int = 0, ack_seq: int = 0) -> void:
	if NetworkManager.is_authority():
		rpc_submit_input(move_vec, aim_pos, cast_slot, dash, interact, potion, seq, ack_seq)
	elif NetworkManager.is_connected_client:
		rpc_submit_input.rpc_id(1, move_vec, aim_pos, cast_slot, dash, interact, potion, seq, ack_seq)


func send_chat(text: String) -> void:
	if NetworkManager.is_authority():
		rpc_send_chat(text)
	elif NetworkManager.is_connected_client:
		rpc_send_chat.rpc_id(1, text)


func send_inventory_action(act: Dictionary) -> void:
	if NetworkManager.is_authority():
		rpc_inventory_action(act)
	elif NetworkManager.is_connected_client:
		rpc_inventory_action.rpc_id(1, act)


func send_npc_action(act: Dictionary) -> void:
	if NetworkManager.is_authority():
		rpc_npc_action(act)
	elif NetworkManager.is_connected_client:
		rpc_npc_action.rpc_id(1, act)


func _on_server_peer_joined(_pid: int) -> void:
	pass


func _on_server_peer_left(pid: int) -> void:
	if server_world != null:
		server_world.unregister_player(pid)


func _kick_if_abusive(peer_id: int) -> void:
	if server_world == null or not server_world.guard.should_kick(peer_id):
		return
	if multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(peer_id):
		print("[SERVER] Disconnecting abusive peer %d" % peer_id)
		rpc_hello_rejected.rpc_id(peer_id, "kicked_rate_limit", ServerGuard.format_hello_rejection("kicked_rate_limit"))
		multiplayer.multiplayer_peer.disconnect_peer(peer_id, false)
	server_world.unregister_player(peer_id)


func _send_reliable_snap(peer_id: int, snap: Dictionary) -> void:
	if peer_id == 1:
		if not is_dedicated_server:
			rpc_reliable_snapshot(snap)
	else:
		rpc_reliable_snapshot.rpc_id(peer_id, snap)


func _get_peer_ip(peer_id: int) -> String:
	if peer_id <= 1 or multiplayer.multiplayer_peer == null:
		return ""
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		var ep := (multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(peer_id)
		if ep != null:
			return str(ep.get_remote_address())
	elif multiplayer.multiplayer_peer is WebSocketMultiplayerPeer:
		var wp := (multiplayer.multiplayer_peer as WebSocketMultiplayerPeer).get_peer(peer_id)
		if wp != null:
			return str(wp.get_connected_host())
	return ""


@rpc("any_peer", "call_local", "reliable")
func rpc_client_hello(
	p_name: String, class_id: String, player_id: String = "", auth_token: String = "", client_proto: int = 0
) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	var peer_ip: String = _get_peer_ip(sender_id)
	if not server_world.handle_hello_rpc(sender_id, p_name, class_id, player_id, auth_token, peer_ip, client_proto):
		var err_code: String = server_world.last_hello_error
		var expected_proto: int = int(GameSession.data.mmo_balance.get("server", {}).get("protocol_version", ServerGuard.PROTOCOL_VERSION))
		var msg: String = ServerGuard.format_hello_rejection(err_code, expected_proto)
		if sender_id > 1 and multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(sender_id):
			rpc_hello_rejected.rpc_id(sender_id, err_code, msg)
		if err_code in ["invalid_token", "protocol_mismatch", "server_full"] and sender_id > 1 and multiplayer.multiplayer_peer != null:
			if multiplayer.get_peers().has(sender_id):
				multiplayer.multiplayer_peer.disconnect_peer(sender_id, false)
		else:
			_kick_if_abusive(sender_id)
		return
	for old_pid in server_world.last_kicked_peers:
		if old_pid > 1 and multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(old_pid):
			rpc_hello_rejected.rpc_id(old_pid, "session_replaced", "Logged in from another connection.")
			multiplayer.multiplayer_peer.disconnect_peer(old_pid, false)
	server_world.last_kicked_peers.clear()
	var snap: Dictionary = server_world.build_full_snapshot("emberwatch_hub", sender_id)
	_send_reliable_snap(sender_id, snap)


@rpc("authority", "call_local", "reliable")
func rpc_hello_rejected(reason_code: String, message: String) -> void:
	if is_dedicated_server:
		return
	NetworkManager.mark_non_retryable_reject(reason_code, message)
	NetworkManager.disconnect_net(reason_code in NetworkManager.NON_RETRYABLE_REASONS)
	disconnected_from_server.emit()


@rpc("any_peer", "call_local", "unreliable_ordered")
func rpc_submit_input(move_vec: Vector2, aim_pos: Vector2, cast_slot: int, dash: bool, interact: bool, potion: bool, input_seq: int = 0, ack_seq: int = 0) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not server_world.handle_input_rpc(sender_id, move_vec, aim_pos, cast_slot, dash, interact, potion, input_seq, ack_seq):
		_kick_if_abusive(sender_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_send_chat(text: String) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	var clean: String = server_world.handle_chat_rpc(sender_id, text)
	if clean.is_empty():
		_kick_if_abusive(sender_id)
		return
	var p_name: String = "Player"
	if server_world.players.has(sender_id):
		p_name = (server_world.players[sender_id] as MMOPlayerState).player_name
	var ev: Array = [{"type": "chat", "zone_id": "all", "sender": p_name, "text": clean}]
	if multiplayer.multiplayer_peer != null and multiplayer.get_peers().size() > 0:
		rpc_receive_events.rpc(ev)
	elif not is_dedicated_server:
		rpc_receive_events(ev)


@rpc("any_peer", "call_local", "reliable")
func rpc_inventory_action(act: Dictionary) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not server_world.handle_inventory_action(sender_id, act, true):
		_kick_if_abusive(sender_id)
		return
	var ps: MMOPlayerState = server_world.players.get(sender_id, null)
	var zid: String = ps.zone_id if ps != null else "emberwatch_hub"
	_send_reliable_snap(sender_id, server_world.build_full_snapshot(zid, sender_id))


@rpc("any_peer", "call_local", "reliable")
func rpc_npc_action(act: Dictionary) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not server_world.handle_npc_action(sender_id, act, true, true):
		_kick_if_abusive(sender_id)
		return
	var ps: MMOPlayerState = server_world.players.get(sender_id, null)
	var zid: String = ps.zone_id if ps != null else "emberwatch_hub"
	_send_reliable_snap(sender_id, server_world.build_full_snapshot(zid, sender_id))


@rpc("authority", "call_local", "reliable")
func rpc_reliable_snapshot(snap: Dictionary) -> void:
	rpc_zone_snapshot(snap)


@rpc("authority", "call_local", "unreliable_ordered")
func rpc_zone_snapshot(snap: Dictionary) -> void:
	if is_dedicated_server:
		return
	snapshot_received.emit(snap)


@rpc("authority", "call_local", "reliable")
func rpc_receive_events(events: Array) -> void:
	if is_dedicated_server:
		return
	events_received.emit(events)
