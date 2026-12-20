class_name WsSmokeClient
extends Node

## Driven by `--smoke-ws-client` to test live WebSocket handshake, full snapshot, delta snapshot, and clean disconnect.

var _world_scene: MMOWorldScene = null
var _got_full: bool = false
var _got_delta: bool = false
var _elapsed: float = 0.0
var _sent_move: bool = false


func start(port: int) -> void:
	NetworkManager.local_player_name = "SmokeBot"
	NetworkManager.local_class_id = "warden"
	NetworkManager.connection_failed.connect(
		func(reason: String) -> void:
			push_error("[WS_SMOKE] Connection failed: " + reason)
			get_tree().quit(1)
	)
	NetworkManager.connection_succeeded.connect(_on_connected)
	var err := NetworkManager.join_world("ws://127.0.0.1:%d" % port, port, true)
	if err != OK:
		push_error("[WS_SMOKE] join_world failed with code %d" % err)
		get_tree().quit(1)


func _on_connected() -> void:
	_world_scene = load("res://scenes/mmo/mmo_world_scene.tscn").instantiate()
	_world_scene.is_dedicated_server = false
	get_parent().add_child(_world_scene)
	_world_scene.net_session.snapshot_received.connect(_on_snapshot)


func _on_snapshot(snap: Dictionary) -> void:
	var is_full: bool = int(snap.get("full", 1)) == 1
	if is_full:
		_got_full = true
	elif _got_full:
		_got_delta = true


func _process(delta: float) -> void:
	_elapsed += delta
	if _got_full and not _sent_move and _world_scene != null:
		_sent_move = true
		_world_scene.net_session.send_input(Vector2(1.0, 0.0), Vector2(120.0, 0.0), -1, false, false, false, 1, 1)
	if _got_full and _got_delta:
		print("WS_SMOKE_PASSED (full + delta received over WebSocket)")
		NetworkManager.disconnect_net()
		get_tree().quit(0)
		return
	if _elapsed > 15.0:
		push_error("[WS_SMOKE] Timed out (got_full=%s, got_delta=%s)" % [_got_full, _got_delta])
		NetworkManager.disconnect_net()
		get_tree().quit(1)
