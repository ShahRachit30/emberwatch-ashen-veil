extends Node

## Manages Godot 4 ENetMultiplayerPeer host/join lifecycle for local/LAN 2D MMORPG play.

signal connection_succeeded
signal connection_failed(reason: String)
signal server_disconnected
signal peer_connected_id(peer_id: int)
signal peer_disconnected_id(peer_id: int)

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 16

var is_hosting: bool = false
var is_connected_client: bool = false
var host_port: int = DEFAULT_PORT
var join_address: String = "127.0.0.1"
var spawn_ai_allies: bool = true

var local_player_name: String = "Wanderer"
var local_class_id: String = "warden"
var load_saved_character: bool = false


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
		connection_failed.emit("Could not connect to %s:%d" % [join_address, host_port])
	)
	multiplayer.server_disconnected.connect(func() -> void:
		is_connected_client = false
		multiplayer.multiplayer_peer = null
		server_disconnected.emit()
	)


func host_world(port: int = DEFAULT_PORT, ai_allies: bool = true) -> int:
	disconnect_net()
	host_port = port
	spawn_ai_allies = ai_allies
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_hosting = true
	is_connected_client = false
	return OK


func join_world(address: String, port: int = DEFAULT_PORT) -> int:
	disconnect_net()
	join_address = address.strip_edges()
	if join_address.is_empty():
		join_address = "127.0.0.1"
	host_port = port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(join_address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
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
