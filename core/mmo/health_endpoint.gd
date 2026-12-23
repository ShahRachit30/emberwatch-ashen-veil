class_name HealthEndpoint
extends RefCounted

## Lightweight non-blocking HTTP /healthz and /status endpoint backed by TCPServer.
## Exposes only uptime, protocol version, and aggregate player counts (no PII or secrets).

var _server: TCPServer = TCPServer.new()
var _listening: bool = false
var _start_msec: int = 0
var _bind_port: int = 8080


func start(port: int, bind_host: String = "0.0.0.0") -> int:
	stop()
	var err: int = _server.listen(port, bind_host)
	if err != OK:
		return err
	_listening = true
	_bind_port = port
	_start_msec = Time.get_ticks_msec()
	return OK


func stop() -> void:
	if _listening:
		_server.stop()
	_listening = false


func is_listening() -> bool:
	return _listening and _server.is_listening()


func poll(world: MMOServerWorld, max_players: int, expected_proto: int) -> void:
	if not is_listening():
		return
	var handled: int = 0
	while _server.is_connection_available() and handled < 8:
		handled += 1
		var peer: StreamPeerTCP = _server.take_connection()
		if peer == null:
			continue
		_handle_peer(peer, world, max_players, expected_proto)


func _handle_peer(peer: StreamPeerTCP, world: MMOServerWorld, max_players: int, expected_proto: int) -> void:
	peer.poll()
	# Allow brief read if localhost HTTP client just wrote headers
	var wait_tries: int = 0
	while peer.get_available_bytes() == 0 and wait_tries < 5:
		OS.delay_msec(1)
		peer.poll()
		wait_tries += 1

	var avail: int = mini(2048, peer.get_available_bytes())
	var req_text: String = ""
	if avail > 0:
		var got: Array = peer.get_data(avail)
		if int(got[0]) == OK:
			req_text = (got[1] as PackedByteArray).get_string_from_utf8()

	var first_line: String = req_text.split("\n", false)[0] if not req_text.is_empty() else ""
	var parts: PackedStringArray = first_line.strip_edges().split(" ", false)
	var method: String = parts[0] if parts.size() >= 1 else "GET"
	var path: String = parts[1] if parts.size() >= 2 else "/healthz"
	var qmark: int = path.find("?")
	if qmark >= 0:
		path = path.substr(0, qmark)

	if (method == "GET" or method == "HEAD") and (path == "/healthz" or path == "/status"):
		var player_count: int = world.players.size() if world != null else 0
		var uptime_sec: int = maxi(0, (Time.get_ticks_msec() - _start_msec) / 1000)
		var body_dict: Dictionary = {
			"status": "ok",
			"protocol_version": expected_proto,
			"players": player_count,
			"max_players": max_players,
			"uptime_sec": uptime_sec,
		}
		var body: String = JSON.stringify(body_dict)
		var resp: String = (
			"HTTP/1.1 200 OK\r\n"
			+ "Content-Type: application/json\r\n"
			+ "Content-Length: %d\r\n" % body.to_utf8_buffer().size()
			+ "Cache-Control: no-store\r\n"
			+ "Connection: close\r\n\r\n"
		)
		if method != "HEAD":
			resp += body
		peer.put_data(resp.to_utf8_buffer())
	else:
		var not_found: String = '{"error":"not_found"}'
		var resp404: String = (
			"HTTP/1.1 404 Not Found\r\n"
			+ "Content-Type: application/json\r\n"
			+ "Content-Length: %d\r\n" % not_found.to_utf8_buffer().size()
			+ "Connection: close\r\n\r\n"
			+ not_found
		)
		peer.put_data(resp404.to_utf8_buffer())
	peer.disconnect_from_host()
