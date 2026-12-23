extends Node

## Manages Godot 4 ENetMultiplayerPeer (desktop/Android) and WebSocketMultiplayerPeer (web/URL) lifecycle.

signal connection_succeeded
signal connection_failed(reason: String)
signal server_disconnected
signal peer_connected_id(peer_id: int)
signal peer_disconnected_id(peer_id: int)

enum TransportKind { ENET, WEBSOCKET }

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 16

var transport_kind: int = TransportKind.WEBSOCKET if OS.has_feature("web") else TransportKind.ENET
var is_hosting: bool = false
var is_connected_client: bool = false
var host_port: int = DEFAULT_PORT
var join_address: String = "127.0.0.1"
var server_url: String = "ws://127.0.0.1:7777"
var spawn_ai_allies: bool = true

var local_player_name: String = "Wanderer"
var local_class_id: String = "warden"
var load_saved_character: bool = false
var last_disconnect_reason: String = ""


func _ready() -> void:
	multiplayer.peer_connected.connect(func(id: int) -> void: peer_connected_id.emit(id))
	multiplayer.peer_disconnected.connect(func(id: int) -> void: peer_disconnected_id.emit(id))
	multiplayer.connected_to_server.connect(func() -> void:
		is_connected_client = true
		connection_succeeded.emit()
	)
	multiplayer.connection_failed.connect(func() -> void:
		is_connected_client = false
		multiplayer.multiplayer_peer = null
		var target := server_url if transport_kind == TransportKind.WEBSOCKET else "%s:%d" % [join_address, host_port]
		connection_failed.emit("Could not connect to %s" % target)
	)
	multiplayer.server_disconnected.connect(func() -> void:
		is_connected_client = false
		multiplayer.multiplayer_peer = null
		if last_disconnect_reason.is_empty():
			last_disconnect_reason = "Disconnected from server (connection lost or server restarted)."
		server_disconnected.emit()
	)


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
		err = enet.create_server(port, MAX_CLIENTS)
		if err != OK:
			return err
		multiplayer.multiplayer_peer = enet

	is_hosting = true
	is_connected_client = false
	return OK


func join_world(address_or_url: String, port: int = DEFAULT_PORT, force_websocket: bool = false) -> int:
	disconnect_net()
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


func disconnect_net() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	is_hosting = false
	is_connected_client = false


func is_authority() -> bool:
	if multiplayer.multiplayer_peer == null:
		return true
	return multiplayer.is_server()
