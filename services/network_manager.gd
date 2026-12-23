extends Node

## Manages Godot 4 ENetMultiplayerPeer (desktop/Android) and WebSocketMultiplayerPeer (web/URL) lifecycle.

signal connection_succeeded
signal connection_failed(reason: String)
signal server_disconnected
signal peer_connected_id(peer_id: int)
signal peer_disconnected_id(peer_id: int)
signal reconnect_status_changed(msg: String)

enum TransportKind { ENET, WEBSOCKET }

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 16
const RECONNECT_BACKOFF_SEC: Array[float] = [1.0, 2.0, 4.0, 8.0, 15.0]
const NON_RETRYABLE_REASONS := ["protocol_mismatch", "server_full", "invalid_token", "kicked_rate_limit"]

var transport_kind: int = TransportKind.WEBSOCKET if OS.has_feature("web") else TransportKind.ENET
var is_hosting: bool = false
var is_connected_client: bool = false
var host_port: int = DEFAULT_PORT
var max_clients_limit: int = MAX_CLIENTS
var tick_rate_override: int = 0
var health_port: int = 0
var char_store_dir_override: String = ""
var join_address: String = "127.0.0.1"
var server_url: String = "ws://127.0.0.1:7777"
var spawn_ai_allies: bool = true

var local_player_name: String = "Wanderer"
var local_class_id: String = "warden"
var load_saved_character: bool = false
var last_disconnect_reason: String = ""
var auto_reconnect_enabled: bool = false

var _last_join_target: String = ""
var _last_join_port: int = DEFAULT_PORT
var _last_join_ws: bool = false
var _intentional_disconnect: bool = false
var _non_retryable_reject: bool = false
var _reconnect_attempts: int = 0
var _reconnect_timer: float = -1.0


func _ready() -> void:
	multiplayer.peer_connected.connect(func(id: int) -> void: peer_connected_id.emit(id))
	multiplayer.peer_disconnected.connect(func(id: int) -> void: peer_disconnected_id.emit(id))
	multiplayer.connected_to_server.connect(func() -> void:
		is_connected_client = true
		_reconnect_attempts = 0
		_reconnect_timer = -1.0
		_non_retryable_reject = false
		last_disconnect_reason = ""
		connection_succeeded.emit()
	)
	multiplayer.connection_failed.connect(func() -> void:
		is_connected_client = false
		multiplayer.multiplayer_peer = null
		var target := server_url if transport_kind == TransportKind.WEBSOCKET else "%s:%d" % [join_address, host_port]
		var msg := "Cannot reach server at %s." % target
		last_disconnect_reason = msg
		connection_failed.emit(msg)
		schedule_reconnect_if_eligible()
	)
	multiplayer.server_disconnected.connect(func() -> void:
		is_connected_client = false
		multiplayer.multiplayer_peer = null
		if last_disconnect_reason.is_empty():
			last_disconnect_reason = "Disconnected from server (connection lost or server restarted)."
		schedule_reconnect_if_eligible()
		server_disconnected.emit()
	)


func _process(delta: float) -> void:
	if _reconnect_timer < 0.0:
		return
	_reconnect_timer -= delta
	if _reconnect_timer <= 0.0:
		_reconnect_timer = -1.0
		var attempt_num: int = _reconnect_attempts
		reconnect_status_changed.emit("Reconnecting (attempt %d/%d)..." % [attempt_num, RECONNECT_BACKOFF_SEC.size()])
		join_world(_last_join_target, _last_join_port, _last_join_ws, true)


func is_web_platform() -> bool:
	return OS.has_feature("web")


func host_world(port: int = DEFAULT_PORT, ai_allies: bool = true, use_websocket: bool = false) -> int:
	disconnect_net()
	if is_web_platform():
		return ERR_UNAVAILABLE
	host_port = port
	spawn_ai_allies = ai_allies
	transport_kind = TransportKind.WEBSOCKET if use_websocket else TransportKind.ENET

	var err: int = ERR_UNCONFIGURED
	if use_websocket:
		var ws := WebSocketMultiplayerPeer.new()
		err = ws.create_server(port)
		if err != OK:
			return err
		multiplayer.multiplayer_peer = ws
	else:
		var enet := ENetMultiplayerPeer.new()
		err = enet.create_server(port, maxi(1, max_clients_limit))
		if err != OK:
			return err
		multiplayer.multiplayer_peer = enet

	is_hosting = true
	is_connected_client = false
	_intentional_disconnect = false
	cancel_reconnect()
	return OK


func join_world(address_or_url: String, port: int = DEFAULT_PORT, force_websocket: bool = false, is_reconnect_retry: bool = false) -> int:
	disconnect_net(false)
	_intentional_disconnect = false
	if not is_reconnect_retry:
		_reconnect_attempts = 0
		_non_retryable_reject = false
		last_disconnect_reason = ""
	_last_join_target = address_or_url
	_last_join_port = port
	_last_join_ws = force_websocket
	var clean: String = address_or_url.strip_edges()
	var wants_ws: bool = force_websocket or is_web_platform() or clean.begins_with("ws://") or clean.begins_with("wss://")

	if wants_ws:
		transport_kind = TransportKind.WEBSOCKET
		var url: String = clean
		if url.is_empty():
			url = "ws://127.0.0.1:%d" % port
		elif not url.begins_with("ws://") and not url.begins_with("wss://"):
			url = "ws://%s:%d" % [url, port]
		server_url = url
		var ws := WebSocketMultiplayerPeer.new()
		var err: int = ws.create_client(url)
		if err != OK:
			return err
		multiplayer.multiplayer_peer = ws
	else:
		transport_kind = TransportKind.ENET
		join_address = clean if not clean.is_empty() else "127.0.0.1"
		host_port = port
		var enet := ENetMultiplayerPeer.new()
		var err: int = enet.create_client(join_address, port)
		if err != OK:
			return err
		multiplayer.multiplayer_peer = enet

	is_hosting = false
	is_connected_client = false
	return OK


func disconnect_net(intentional: bool = true) -> void:
	if intentional:
		_intentional_disconnect = true
		cancel_reconnect()
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	is_hosting = false
	is_connected_client = false


func mark_non_retryable_reject(reason_code: String, readable_msg: String) -> void:
	last_disconnect_reason = readable_msg
	if reason_code in NON_RETRYABLE_REASONS:
		_non_retryable_reject = true
		cancel_reconnect()


func cancel_reconnect() -> void:
	_reconnect_timer = -1.0
	_reconnect_attempts = 0


func next_reconnect_delay_sec(attempt_idx: int) -> float:
	if attempt_idx < 0 or attempt_idx >= RECONNECT_BACKOFF_SEC.size():
		return -1.0
	return RECONNECT_BACKOFF_SEC[attempt_idx]


func schedule_reconnect_if_eligible() -> bool:
	if not auto_reconnect_enabled or _intentional_disconnect or _non_retryable_reject or is_hosting:
		return false
	if _reconnect_attempts >= RECONNECT_BACKOFF_SEC.size():
		reconnect_status_changed.emit("%s (Reconnect failed after %d tries.)" % [last_disconnect_reason, RECONNECT_BACKOFF_SEC.size()])
		return false
	var delay: float = next_reconnect_delay_sec(_reconnect_attempts)
	_reconnect_attempts += 1
	_reconnect_timer = delay
	reconnect_status_changed.emit("%s Reconnecting in %ds (%d/%d)..." % [last_disconnect_reason, int(delay), _reconnect_attempts, RECONNECT_BACKOFF_SEC.size()])
	return true


func is_authority() -> bool:
	if multiplayer.multiplayer_peer == null:
		return true
	return multiplayer.is_server()
