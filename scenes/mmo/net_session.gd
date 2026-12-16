class_name NetSession
extends Node

## Owns the authoritative MMOServerWorld instance and all ENet/Multiplayer @rpc endpoints.

signal snapshot_received(snap: Dictionary)
signal events_received(events: Array)
signal disconnected_from_server

var is_dedicated_server: bool = false
var server_world: MMOServerWorld = null
var _net_sync_accum: float = 0.0
var _autosave_accum: float = 0.0


func start_session(dedicated: bool) -> void:
	is_dedicated_server = dedicated
	if NetworkManager.is_authority():
		server_world = MMOServerWorld.new()
		server_world.initialize(GameSession.data, 4242, NetworkManager.spawn_ai_allies)
		NetworkManager.peer_connected_id.connect(_on_server_peer_joined)
		NetworkManager.peer_disconnected_id.connect(_on_server_peer_left)
		if is_dedicated_server:
			print("[DEDICATED SERVER] Hosting Emberwatch: Ashen Veil on port %d" % NetworkManager.host_port)
		else:
			var saved: Dictionary = SaveService.load_mmo_character() if NetworkManager.load_saved_character else {}
			server_world.register_player(1, NetworkManager.local_player_name, NetworkManager.local_class_id, saved)
			rpc_reliable_snapshot(server_world.build_full_snapshot("emberwatch_hub", 1))
			events_received.emit([{"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "Hosting Emberwatch: Ashen Veil on port %d." % NetworkManager.host_port}])
	else:
		NetworkManager.server_disconnected.connect(func() -> void:
			disconnected_from_server.emit()
		)
		rpc_client_hello.rpc_id(1, NetworkManager.local_player_name, NetworkManager.local_class_id)


func local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()


func step_server(delta: float, cached_me_data: Dictionary) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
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
	var tick_dt: float = 1.0 / maxf(5.0, float(GameSession.data.mmo_balance.get("server", {}).get("tick_rate_hz", 20)))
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

	if not is_dedicated_server:
		_autosave_accum += delta
		var autosave_dt: float = float(GameSession.data.mmo_balance.get("server", {}).get("autosave_interval_sec", 12.0))
		if _autosave_accum >= autosave_dt and not cached_me_data.is_empty():
			_autosave_accum = 0.0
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
		multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)
	server_world.unregister_player(peer_id)


func _send_reliable_snap(peer_id: int, snap: Dictionary) -> void:
	if peer_id == 1:
		if not is_dedicated_server:
			rpc_reliable_snapshot(snap)
	else:
		rpc_reliable_snapshot.rpc_id(peer_id, snap)


@rpc("any_peer", "call_local", "reliable")
func rpc_client_hello(p_name: String, class_id: String) -> void:
	if not NetworkManager.is_authority() or server_world == null:
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not server_world.handle_hello_rpc(sender_id, p_name, class_id):
		_kick_if_abusive(sender_id)
		return
	var snap: Dictionary = server_world.build_full_snapshot("emberwatch_hub", sender_id)
	_send_reliable_snap(sender_id, snap)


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
