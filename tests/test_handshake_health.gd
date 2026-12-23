extends RefCounted

## Tests Fix 6 protocol-version handshake, server-full rejection, reconnect backoff, and HTTP /healthz endpoint.


func run(data: GameData, t: TestContext) -> void:
	_test_protocol_handshake_and_full(data, t)
	_test_reconnect_backoff_schedule(t)
	_test_health_endpoint_loopback(data, t)


func _test_protocol_handshake_and_full(data: GameData, t: TestContext) -> void:
	print("[Handshake] Testing protocol mismatch, server-full cap, and readable rejections...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 6060, false)
	mmo.max_clients_override = 2

	# Mismatched client protocol version rejected cleanly
	t.check(not mmo.handle_hello_rpc(2, "OldClient", "warden", "", "", "", 1), "Outdated protocol_version=1 must be rejected")
	t.check(mmo.last_hello_error == "protocol_mismatch", "Rejection code reports protocol_mismatch")
	var msg_proto: String = ServerGuard.format_hello_rejection(mmo.last_hello_error, ServerGuard.PROTOCOL_VERSION)
	t.check(
		msg_proto.contains("mismatch") and msg_proto.contains("v%d" % ServerGuard.PROTOCOL_VERSION),
		"Readable protocol mismatch message generated"
	)

	# Matching protocol fills server up to max_clients_override = 2, then rejects 3rd peer as server_full
	t.check(mmo.handle_hello_rpc(2, "HeroOne", "warden", "", "", "", ServerGuard.PROTOCOL_VERSION), "Peer 2 joins with matching protocol")
	t.check(mmo.handle_hello_rpc(3, "HeroTwo", "rogue", "", "", "", ServerGuard.PROTOCOL_VERSION), "Peer 3 joins up to capacity=2")
	t.check(
		not mmo.handle_hello_rpc(4, "HeroThree", "warden", "", "", "", ServerGuard.PROTOCOL_VERSION), "Peer 4 rejected when server full"
	)
	t.check(mmo.last_hello_error == "server_full", "Rejection code reports server_full")
	t.check(ServerGuard.format_hello_rejection("server_full").contains("full"), "Readable server_full message generated")


func _test_reconnect_backoff_schedule(t: TestContext) -> void:
	var nm_script: GDScript = load("res://services/network_manager.gd")
	var nm: Node = nm_script.new()
	nm.auto_reconnect_enabled = true
	nm.is_hosting = false

	# Exponential backoff sequence checks (1, 2, 4, 8, 15 sec) and bounded exhaustion
	t.check(is_equal_approx(nm.next_reconnect_delay_sec(0), 1.0), "Backoff attempt 0 is 1s")
	t.check(is_equal_approx(nm.next_reconnect_delay_sec(2), 4.0), "Backoff attempt 2 is 4s")
	t.check(is_equal_approx(nm.next_reconnect_delay_sec(4), 15.0), "Backoff attempt 4 caps at 15s")
	t.check(nm.schedule_reconnect_if_eligible(), "Unintentional drop schedules reconnect attempt 1")

	# Non-retryable rejection (e.g. protocol mismatch / kicked_rate_limit) halts auto-reconnect cleanly
	nm.mark_non_retryable_reject("protocol_mismatch", ServerGuard.format_hello_rejection("protocol_mismatch"))
	t.check(not nm.schedule_reconnect_if_eligible(), "Non-retryable protocol_mismatch suppresses auto-reconnect loop")
	t.check(str(nm.last_disconnect_reason).contains("mismatch"), "Clear rejection error retained for TitleScreen")
	nm.free()


func _test_health_endpoint_loopback(data: GameData, t: TestContext) -> void:
	print("[Handshake] Testing HTTP /healthz loopback endpoint...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 6061, false)
	mmo.register_player(2, "ProbeHero", "warden")

	var ep := HealthEndpoint.new()
	var port: int = 18942
	var started: int = ep.start(port, "127.0.0.1")
	t.check(started == OK, "HealthEndpoint bound loopback port %d" % port)
	if started != OK:
		return

	var client := StreamPeerTCP.new()
	t.check(client.connect_to_host("127.0.0.1", port) == OK, "TCP client connected to /healthz")
	var wait_i: int = 0
	while wait_i < 25:
		client.poll()
		if client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		OS.delay_msec(2)
		wait_i += 1
	client.put_data("GET /healthz HTTP/1.1\r\nHost: localhost\r\n\r\n".to_utf8_buffer())
	ep.poll(mmo, 16, ServerGuard.PROTOCOL_VERSION)

	var resp_str: String = ""
	for _r in range(25):
		client.poll()
		var av: int = client.get_available_bytes()
		if av > 0:
			var got: Array = client.get_data(av)
			if int(got[0]) == OK:
				resp_str += (got[1] as PackedByteArray).get_string_from_utf8()
				if resp_str.contains("}"):
					break
		OS.delay_msec(2)
	client.disconnect_from_host()

	t.check(resp_str.contains("200 OK") and resp_str.contains('"status":"ok"'), "/healthz returns HTTP 200 JSON ok")
	t.check(
		resp_str.contains('"players":1') and resp_str.contains('"max_players":16'),
		"/healthz reports accurate aggregate player & capacity counts"
	)
	t.check(not resp_str.contains("ProbeHero"), "/healthz exposes zero player names/PII")
	ep.stop()
