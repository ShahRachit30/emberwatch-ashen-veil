extends RefCounted

## Tests typed MMO model snapshots, determinism, interest culling, deltas, prediction & interpolation.


func run(data: GameData, t: TestContext) -> void:
	_test_mmo_models_and_determinism(data, t)
	_test_phase3_networking_and_bandwidth(data, t)


func _test_mmo_models_and_determinism(data: GameData, t: TestContext) -> void:
	print("[Networking] Testing Typed MMO Model Snapshots & Simulation Determinism...")
	var ps := MMOPlayerState.new()
	ps.peer_id = 7
	ps.player_name = "Vael"
	ps.class_id = "arcanist"
	ps.pos = Vector2(123.4, 234.6)
	ps.hp = 88
	ps.max_hp = 120
	ps.statuses["burn"] = {"dur": 2.0, "pot": 3, "tick": 0.5}
	var ps2 := MMOPlayerState.from_snapshot(ps.to_snapshot())
	t.check(
		ps2.peer_id == 7 and ps2.player_name == "Vael" and ps2.hp == 88 and ps2.status_list.has("burn"),
		"MMOPlayerState snapshot roundtrip matches"
	)

	var ms := MMOMonsterState.new()
	ms.id = 55
	ms.def_id = "crypt_rat"
	ms.monster_name = "Elite Crypt Rat"
	ms.pos = Vector2(300, 400)
	ms.is_elite = true
	var ms2 := MMOMonsterState.from_snapshot(ms.to_snapshot())
	t.check(ms2.id == 55 and ms2.is_elite and ms2.monster_name == "Elite Crypt Rat", "MMOMonsterState snapshot roundtrip matches")

	var al := MMOAllyState.new()
	al.id = 88
	al.ally_name = "Garrick"
	al.pos = Vector2(50, 60)
	var al2 := MMOAllyState.from_snapshot(al.to_snapshot())
	t.check(al2.id == 88 and al2.ally_name.begins_with("Garrick"), "MMOAllyState snapshot roundtrip matches")

	var pr := MMOProjectileState.new()
	pr.id = 91
	pr.pos = Vector2(75, 85)
	pr.color = "#44ff88"
	var pr2 := MMOProjectileState.from_snapshot(pr.to_snapshot())
	t.check(pr2.id == 91 and pr2.color == "#44ff88", "MMOProjectileState snapshot roundtrip matches")

	var tg := MMOTelegraphState.new()
	tg.id = 92
	tg.pos = Vector2(150, 160)
	tg.radius = 64.0
	tg.timer = 0.25
	tg.max_timer = 0.50
	var tg2 := MMOTelegraphState.from_snapshot(tg.to_snapshot())
	t.check(tg2.id == 92 and int(tg2.radius) == 64 and absf(tg2.pct - 0.5) < 0.05, "MMOTelegraphState snapshot roundtrip matches")

	var bag := MMOLootBagState.new()
	bag.id = 93
	bag.pos = Vector2(210, 220)
	bag.item_dict = {"uid": 1}
	var bag2 := MMOLootBagState.from_snapshot(bag.to_snapshot())
	t.check(bag2.id == 93 and bag2.has_item, "MMOLootBagState snapshot roundtrip matches")

	var snaps: Array[String] = []
	for run_idx in range(2):
		var w := MMOServerWorld.new()
		w.initialize(data, 7777, true)
		var p: MMOPlayerState = w.register_player(1, "Runner", "arcanist")
		p.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 4.5 * MMOZoneBuilder.TILE_PX)
		w.apply_player_input(1, Vector2.ZERO, p.pos, -1, false, true, false)
		for step_i in range(20):
			var mv := Vector2(1.0, 0.2).normalized() if step_i < 10 else Vector2.ZERO
			var cast_slot := 0 if (step_i % 5 == 0) else (2 if step_i == 8 else -1)
			w.apply_player_input(1, mv, p.pos + Vector2(90, 0), cast_slot, step_i == 4, false, false)
			w.step(0.05)
		snaps.append(JSON.stringify(w.build_zone_snapshot("ashen_outskirts", 1), "", false))
	t.check(snaps[0] == snaps[1], "Fixed-seed MMOServerWorld simulation must produce identical snapshots")


func _test_phase3_networking_and_bandwidth(data: GameData, t: TestContext) -> void:
	print("[Networking] Testing Interest Mgmt, Delta Snapshots, Interpolation, Prediction & Lossy Net...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 9001, false)
	var p1: MMOPlayerState = mmo.register_player(10, "LocalHero", "warden")
	var p2: MMOPlayerState = mmo.register_player(20, "RemoteHero", "rogue")
	p1.zone_id = "ashen_outskirts"
	p2.zone_id = "ashen_outskirts"
	p1.pos = Vector2(200, 200)
	p2.pos = Vector2(1200, 1200)

	var snap_far := mmo.build_full_snapshot("ashen_outskirts", 10)
	t.check(
		(snap_far["players"] as Array).size() == 1,
		"Out-of-radius peer culled by interest management (count=%d)" % (snap_far["players"] as Array).size()
	)
	p2.pos = Vector2(260, 200)
	var snap_near := mmo.build_full_snapshot("ashen_outskirts", 10)
	t.check((snap_near["players"] as Array).size() == 2, "In-radius peer included by interest management")
	for pd_v in snap_near["players"]:
		var pd: Dictionary = pd_v
		var pa: Array = pd["p"]
		t.check(typeof(pa[0]) == TYPE_INT and typeof(pa[1]) == TYPE_INT, "Snapshot positions are quantised ints")

	var cnet := ClientNetState.new()
	cnet.configure(data.mmo_balance)
	var pcfg: Dictionary = data.mmo_balance.get("player", {})
	var zdata: Dictionary = mmo.zones["ashen_outskirts"]

	var full_bytes_total: int = 0
	var delta_bytes_total: int = 0
	var delta_count: int = 0
	var delayed_queue: Array[Dictionary] = []
	var sim_ms: float = 0.0
	var tick_ms: float = 50.0

	var join_full := mmo.build_full_snapshot("ashen_outskirts", 10)
	full_bytes_total += var_to_bytes(join_full).size()
	t.check(cnet.ingest_packet(join_full, 10, 0.0, zdata, pcfg), "Initial full snapshot ingested")

	for tick in range(40):
		sim_ms += tick_ms
		var move_p1 := Vector2(1.0, 0.0) if tick < 25 else Vector2.ZERO
		var move_p2 := Vector2(0.0, 1.0) if tick < 30 else Vector2.ZERO
		var in_seq: int = cnet.predict_local_step(0.05, move_p1, zdata, pcfg)
		mmo.handle_input_rpc(10, move_p1, p1.pos + Vector2(60, 0), -1, false, false, false, in_seq, cnet.last_acked_snap_seq)
		mmo.handle_input_rpc(20, move_p2, p2.pos + Vector2(0, 60), -1, false, false, false, tick + 1, 0)
		mmo.step(0.05)

		var full_ref := mmo.build_zone_snapshot("ashen_outskirts", 10, true)
		full_bytes_total += var_to_bytes(full_ref).size()
		var dpkt := mmo.build_delta_snapshot(10)
		delta_bytes_total += var_to_bytes(dpkt).size()
		delta_count += 1

		if tick % 5 != 2:
			delayed_queue.append({"deliver_ms": sim_ms + 80.0, "pkt": dpkt})

		for qi in range(delayed_queue.size() - 1, -1, -1):
			var item: Dictionary = delayed_queue[qi]
			if float(item["deliver_ms"]) <= sim_ms:
				cnet.ingest_packet(item["pkt"] as Dictionary, 10, sim_ms, zdata, pcfg)
				delayed_queue.remove_at(qi)

	sim_ms += 120.0
	for item in delayed_queue:
		cnet.ingest_packet(item["pkt"] as Dictionary, 10, sim_ms, zdata, pcfg)
	var final_pkt := mmo.build_delta_snapshot(10)
	t.check(cnet.ingest_packet(final_pkt, 10, sim_ms + 50.0, zdata, pcfg), "Client stays synchronized after packet loss without desync")

	var sampled := cnet.sample_world(sim_ms + 10.0)
	var client_p1: MMOPlayerState = null
	var client_p2: MMOPlayerState = null
	for cp in sampled["players"]:
		var cps: MMOPlayerState = cp
		if cps.peer_id == 10:
			client_p1 = cps
		elif cps.peer_id == 20:
			client_p2 = cps
	(
		t
		. check(
			client_p1 != null and client_p1.pos.distance_to(p1.pos) < 8.0,
			(
				"Local player prediction + reconciliation converged (err=%.2f)"
				% (client_p1.pos.distance_to(p1.pos) if client_p1 != null else 999.0)
			),
		)
	)
	(
		t
		. check(
			client_p2 != null and client_p2.pos.distance_to(p2.pos) < 12.0,
			"Remote interpolated player stayed consistent across lossy ticks",
		)
	)

	var avg_full_b: float = float(full_bytes_total) / float(delta_count + 1)
	var avg_delta_b: float = float(delta_bytes_total) / float(delta_count)
	var kbps_delta: float = (avg_delta_b * 20.0) / 1024.0
	print("   Bandwidth (20Hz): full=%.0f B/pkt, delta=%.0f B/pkt (%.2f KB/s per client)" % [avg_full_b, avg_delta_b, kbps_delta])
	t.check(avg_delta_b < avg_full_b * 0.5, "Delta snapshots must be <50% size of full snapshots")
