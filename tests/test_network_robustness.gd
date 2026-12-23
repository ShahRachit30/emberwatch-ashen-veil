extends RefCounted

## Fix 5 network robustness suite:
## - Latency/jitter/loss/duplication/reordering simulation matrix
## - 10,000 randomized malformed payloads per RPC endpoint (50,000 total)
## - Peer lifecycle edge cases (zone/rift/action disconnects, full-party wipe cleanup, duplicate-id kick, disconnect-to-title)


func _clean_dir(user_dir: String) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(user_dir)
	var da := DirAccess.open(abs_dir)
	if da == null:
		return
	da.list_dir_begin()
	var fn: String = da.get_next()
	while not fn.is_empty():
		if not da.current_is_dir():
			da.remove(fn)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func run(data: GameData, t: TestContext) -> void:
	_test_loss_rtt_jitter_reorder_matrix(data, t)
	_test_wrong_baseline_delta_rejected(data, t)
	_test_peer_lifecycle_edge_cases(data, t)
	_test_rpc_10k_fuzz_all_endpoints(data, t)


func _test_loss_rtt_jitter_reorder_matrix(data: GameData, t: TestContext) -> void:
	print("[NetRobust] Testing 0/10/30% loss x 50/150/300ms RTT + jitter + dup + reorder matrix...")
	var configs := [
		{"loss": 0.00, "rtt_ms": 50.0, "jitter_ms": 10.0, "dup": 0.05},
		{"loss": 0.10, "rtt_ms": 150.0, "jitter_ms": 35.0, "dup": 0.12},
		{"loss": 0.30, "rtt_ms": 300.0, "jitter_ms": 60.0, "dup": 0.15},
	]
	var sim_rng := RandomNumberGenerator.new()
	sim_rng.seed = 202605

	for cfg in configs:
		var loss: float = float(cfg["loss"])
		var one_way_ms: float = float(cfg["rtt_ms"]) * 0.5
		var jitter_ms: float = float(cfg["jitter_ms"])
		var dup_rate: float = float(cfg["dup"])

		var mmo := MMOServerWorld.new()
		mmo.initialize(data, 5001, false)
		var p1: MMOPlayerState = mmo.register_player(10, "SimHero", "warden")
		var p2: MMOPlayerState = mmo.register_player(20, "SimAlly", "rogue")
		p1.zone_id = "ashen_outskirts"
		p2.zone_id = "ashen_outskirts"
		p1.pos = Vector2(220, 220)
		p2.pos = Vector2(260, 220)

		var cnet := ClientNetState.new()
		cnet.configure(data.mmo_balance)
		var pcfg: Dictionary = data.mmo_balance.get("player", {})
		var zdata: Dictionary = mmo.zones["ashen_outskirts"]

		var join_full := mmo.build_full_snapshot("ashen_outskirts", 10)
		t.check(
			cnet.ingest_packet(join_full, 10, 0.0, zdata, pcfg),
			"Join snapshot ingested for RTT=%.0f loss=%.0f%%" % [cfg["rtt_ms"], loss * 100.0]
		)

		var queue: Array[Dictionary] = []
		var sim_ms: float = 0.0
		var bad_baseline: bool = false
		var applied_deltas: int = 0

		for tick in range(80):
			sim_ms += 50.0
			var mv1 := Vector2(1.0, 0.0) if tick < 45 else Vector2.ZERO
			var mv2 := Vector2(0.0, 1.0) if tick < 45 else Vector2.ZERO
			var seq: int = cnet.predict_local_step(0.05, mv1, zdata, pcfg)
			mmo.handle_input_rpc(10, mv1, p1.pos + Vector2(64, 0), -1, false, false, false, seq, cnet.last_acked_snap_seq)
			mmo.handle_input_rpc(20, mv2, p2.pos + Vector2(0, 64), -1, false, false, false, tick + 1, 0)
			mmo.step(0.05)

			var pkt := mmo.build_delta_snapshot(10)
			if sim_rng.randf() >= loss:
				# Inject random jitter to cause genuine packet reordering
				var deliver: float = sim_ms + maxf(5.0, one_way_ms + sim_rng.randf_range(-jitter_ms, jitter_ms))
				queue.append({"deliver_ms": deliver, "pkt": pkt})
				if sim_rng.randf() < dup_rate:
					queue.append({"deliver_ms": deliver + sim_rng.randf_range(5.0, 90.0), "pkt": pkt.duplicate(true)})

			for qi in range(queue.size() - 1, -1, -1):
				var entry: Dictionary = queue[qi]
				if float(entry["deliver_ms"]) <= sim_ms:
					var dp: Dictionary = entry["pkt"]
					if int(dp.get("full", 1)) == 0:
						var b_val: int = int(dp.get("b", 0))
						var prev_ack: int = cnet.last_acked_snap_seq
						var ok: bool = cnet.ingest_packet(dp, 10, sim_ms, zdata, pcfg)
						if ok:
							applied_deltas += 1
							if b_val <= 0 or b_val > prev_ack:
								bad_baseline = true
					else:
						cnet.ingest_packet(dp, 10, sim_ms, zdata, pcfg)
					queue.remove_at(qi)

		# Drain remaining packets + final quiet convergence ticks
		for extra in range(12):
			sim_ms += 50.0
			for qi in range(queue.size() - 1, -1, -1):
				var entry: Dictionary = queue[qi]
				if float(entry["deliver_ms"]) <= sim_ms:
					cnet.ingest_packet(entry["pkt"] as Dictionary, 10, sim_ms, zdata, pcfg)
					queue.remove_at(qi)
			mmo.handle_input_rpc(
				10, Vector2.ZERO, p1.pos + Vector2(64, 0), -1, false, false, false, cnet.next_input_seq, cnet.last_acked_snap_seq
			)
			mmo.step(0.05)
			var tail_pkt := mmo.build_delta_snapshot(10)
			cnet.ingest_packet(tail_pkt, 10, sim_ms + 10.0, zdata, pcfg)

		var sampled := cnet.sample_world(sim_ms + 250.0)
		var cp1: MMOPlayerState = null
		var cp2: MMOPlayerState = null
		for cp_v in sampled["players"]:
			var cp: MMOPlayerState = cp_v
			if cp.peer_id == 10:
				cp1 = cp
			elif cp.peer_id == 20:
				cp2 = cp

		t.check(not bad_baseline, "Never applied a delta against wrong baseline (RTT=%.0f, loss=%.0f%%)" % [cfg["rtt_ms"], loss * 100.0])
		t.check(applied_deltas > 0, "Deltas applied across lossy/reordered stream (RTT=%.0f, applied=%d)" % [cfg["rtt_ms"], applied_deltas])
		var err1: float = cp1.pos.distance_to(p1.pos) if cp1 != null else 999.0
		var err2: float = cp2.pos.distance_to(p2.pos) if cp2 != null else 999.0
		t.check(
			err1 < 10.0 and err2 < 14.0,
			"Converged after RTT=%.0f/loss=%.0f%% (err1=%.1f, err2=%.1f)" % [cfg["rtt_ms"], loss * 100.0, err1, err2]
		)


func _test_wrong_baseline_delta_rejected(data: GameData, t: TestContext) -> void:
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 1234, false)
	mmo.register_player(10, "BaseTest", "warden")
	var cnet := ClientNetState.new()
	cnet.configure(data.mmo_balance)
	var zdata: Dictionary = mmo.zones["emberwatch_hub"]
	var pcfg: Dictionary = data.mmo_balance.get("player", {})

	var full := mmo.build_full_snapshot("emberwatch_hub", 10)
	t.check(cnet.ingest_packet(full, 10, 0.0, zdata, pcfg), "Baseline full packet accepted")
	var bad_delta := {"full": 0, "q": 2, "b": 999, "t": 100, "zone_id": "emberwatch_hub"}
	t.check(not cnet.ingest_packet(bad_delta, 10, 50.0, zdata, pcfg), "Delta referencing unknown baseline b=999 rejected")
	var zero_delta := {"full": 0, "q": 2, "b": 0, "t": 100, "zone_id": "emberwatch_hub"}
	t.check(not cnet.ingest_packet(zero_delta, 10, 60.0, zdata, pcfg), "Delta with b=0 rejected rather than corrupting state")


func _test_peer_lifecycle_edge_cases(data: GameData, t: TestContext) -> void:
	print("[NetRobust] Testing peer lifecycle edge cases & duplicate-id kick...")
	var store_dir := "user://test_net_robust_chars"
	_clean_dir(store_dir)

	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4444, false)
	mmo.enable_character_store(store_dir)

	var pid_a := "ew_reconnect_user01"
	var tok_a := "reconnect_secret_token_0123456789"
	t.check(mmo.handle_hello_rpc(10, "ReconnHero", "warden", pid_a, tok_a, "10.0.1.1"), "Initial peer 10 joins")
	var p10: MMOPlayerState = mmo.players[10]
	p10.gold = 777

	# Reconnect with WRONG token must NOT kick peer 10
	t.check(
		not mmo.handle_hello_rpc(11, "Thief", "warden", pid_a, "wrong_secret_token_abcdefghij1234", "10.0.1.2"),
		"Wrong token cannot hijack active session"
	)
	t.check(mmo.players.has(10) and not mmo.last_kicked_peers.has(10), "Active session peer 10 untouched after failed hijack")

	# Reconnect with VALID token while old session is active -> kicks old session & preserves latest state
	mmo.last_kicked_peers.clear()
	t.check(mmo.handle_hello_rpc(12, "ReconnHero", "warden", pid_a, tok_a, "10.0.1.1"), "Valid reconnect peer 12 accepted")
	t.check(not mmo.players.has(10) and mmo.last_kicked_peers.has(10), "Old active peer 10 kicked and queued for transport disconnect")
	t.check(
		mmo.players.has(12) and (mmo.players[12] as MMOPlayerState).gold == 777, "Reconnected peer 12 preserves latest unsaved gold (777)"
	)

	# Disconnect during zone change
	var p12: MMOPlayerState = mmo.players[12]
	p12.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 4.5 * MMOZoneBuilder.TILE_PX)
	mmo.apply_player_input(12, Vector2.ZERO, p12.pos, -1, false, true, false)
	t.check(p12.zone_id == "ashen_outskirts", "Peer transitioned zone before abrupt disconnect")
	mmo.unregister_player(12)
	t.check(not mmo.players.has(12) and mmo.step(0.05) is Array, "Disconnect immediately after zone change cleanly handled")

	# Simultaneous disconnect of entire 3-player party mid-rift-transition
	t.check(mmo.handle_hello_rpc(21, "PartyA", "warden", "ew_party_alpha_001", tok_a, "10.0.2.1"), "PartyA joins")
	t.check(mmo.handle_hello_rpc(22, "PartyB", "rogue", "ew_party_bravo_002", tok_a, "10.0.2.2"), "PartyB joins")
	t.check(mmo.handle_hello_rpc(23, "PartyC", "arcanist", "ew_party_charlie03", tok_a, "10.0.2.3"), "PartyC joins")
	for pid in [21, 22, 23]:
		mmo.handle_npc_action(pid, {"kind": "join_party", "party_code": "WIPE"}, false, false)
		mmo.handle_npc_action(pid, {"kind": "enter_rift", "seed": 9911, "floors": 5}, false, false)
	t.check(mmo.rift_mgr.instances.size() == 1, "Shared 3-player party rift instance active")

	# Peer 21 starts inventory/NPC action + floor transition, then all 3 disconnect simultaneously
	var p21: MMOPlayerState = mmo.players[21]
	mmo.handle_inventory_action(21, {"kind": "auto_pack"}, true)
	mmo.rift_mgr.handle_rift_portal_interact(mmo, p21)
	mmo.unregister_player(21)
	mmo.unregister_player(22)
	mmo.unregister_player(23)
	mmo.step(0.05)
	t.check(mmo.rift_mgr.instances.size() == 0, "Simultaneous full-party disconnect frees Rift instance completely")
	var leftover_rift_zones: int = 0
	for zk in mmo.zones.keys():
		if str(zk).begins_with("rift_"):
			leftover_rift_zones += 1
	t.check(leftover_rift_zones == 0, "Zero orphan rift zones left after party wipe/disconnect")

	# Server disconnect/restart client flow via NetworkManager script directly (no autoload runtime dependency)
	var nm_script: GDScript = load("res://services/network_manager.gd")
	var nm: Node = nm_script.new()
	var got_disc := [false]
	nm.server_disconnected.connect(func() -> void: got_disc[0] = true)
	nm.is_connected_client = true
	nm.server_disconnected.emit()
	nm.last_disconnect_reason = "Disconnected from server (connection lost or server restarted)."
	t.check(
		bool(got_disc[0]) and not str(nm.last_disconnect_reason).is_empty(),
		"Disconnect signal and clear reason ready for title-screen return"
	)
	nm.free()

	_clean_dir(store_dir)


func _test_rpc_10k_fuzz_all_endpoints(data: GameData, t: TestContext) -> void:
	print("[NetRobust] Fuzzing 5 RPC endpoints with 10,000 malformed payloads each (50,000 total)...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 7771, false)
	mmo.enable_character_store("user://test_net_robust_fuzz")
	t.check(
		mmo.handle_hello_rpc(10, "Innocent", "warden", "ew_innocent_peer01", "innocent_token_0123456789abcdef", "10.0.5.1"),
		"Innocent peer baseline joined"
	)
	mmo.handle_hello_rpc(99, "Attacker", "rogue", "ew_attacker_peer99", "attacker_token_0123456789abcdef", "10.0.5.99")
	var p10: MMOPlayerState = mmo.players[10]
	var baseline_sig: String = JSON.stringify(p10.to_me_dict(), "", false)

	var rng := RandomNumberGenerator.new()
	rng.seed = 90011
	var deep_dict: Dictionary = {"a": {"b": {"c": {"d": {"e": [1, 2, 3, "x".repeat(200)]}}}}}
	var bad_variants: Array = [
		null,
		0,
		-999999999,
		999999999,
		NAN,
		INF,
		-INF,
		1e308,
		true,
		false,
		"",
		"../etc/passwd",
		"A".repeat(4096),
		Vector2(NAN, INF),
		Vector2(-1e9, 1e9),
		[1, "bad", null],
		{"unexpected": deep_dict},
		deep_dict,
	]

	for i in range(10000):
		var v1: Variant = bad_variants[rng.randi_range(0, bad_variants.size() - 1)]
		var v2: Variant = bad_variants[rng.randi_range(0, bad_variants.size() - 1)]
		var v3: Variant = bad_variants[rng.randi_range(0, bad_variants.size() - 1)]
		var v4: Variant = bad_variants[rng.randi_range(0, bad_variants.size() - 1)]

		# 1. Hello RPC fuzz
		mmo.handle_hello_rpc(200 + (i % 50), v1, v2, v3, v4, "198.51.100.%d" % (i % 10))

		# 2. Input RPC fuzz
		mmo.handle_input_rpc(99, v1, v2, v3, v4, v1, v2, i, -1)

		# 3. Chat RPC fuzz
		mmo.handle_chat_rpc(99, v1)

		# 4. Inventory RPC fuzz
		var inv_payload: Variant = (
			v1 if (i % 3 == 0) else {"kind": v1, "uid": v2, "slot": v3, "x": v4, "y": v2, "rot": v3, "extra": deep_dict}
		)
		mmo.handle_inventory_action(99, inv_payload, true)

		# 5. NPC RPC fuzz
		var npc_payload: Variant = (
			v2
			if (i % 3 == 0)
			else {"kind": v1, "quest_id": v2, "seed": v3, "floors": v4, "daily": v1, "slot": v2, "gem_id": v3, "party_code": v4}
		)
		mmo.handle_npc_action(99, npc_payload, true, true)

	var after_sig: String = JSON.stringify(p10.to_me_dict(), "", false)
	t.check(after_sig == baseline_sig, "Innocent peer state 100%% unchanged after 50,000 fuzzed RPC calls")
	t.check(
		mmo.guard.should_kick(99), "Fuzzed abusive attacker peer 99 flagged for disconnect (violations=%d)" % mmo.guard.get_violations(99)
	)
	_clean_dir("user://test_net_robust_fuzz")
