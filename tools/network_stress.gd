extends SceneTree

## Headless 16-client, 10-simulated-minute (12,000 ticks @ 20 Hz) soak & throughput test.
## Run: godot --headless --path . --script res://tools/network_stress.gd


func _init() -> void:
	var data := GameData.new()
	data.load_all()

	var world := MMOServerWorld.new()
	world.initialize(data, 5150, true)

	var num_clients: int = 16
	var class_ids := ["warden", "rogue", "arcanist", "sentinel"]
	var client_nets: Dictionary = {}

	for ci in range(1, num_clients + 1):
		var cid: String = class_ids[(ci - 1) % class_ids.size()]
		var ps := world.register_player(ci, "Soak%02d" % ci, cid, {})
		# Mix clients across hub, overworld, and 2 co-op rifts
		if ci <= 4:
			ps.zone_id = "emberwatch_hub"
		elif ci <= 10:
			ps.zone_id = "ashen_outskirts"
			ps.pos = Vector2(360.0 + float(ci * 18), 320.0)
		elif ci <= 13:
			world.handle_npc_action(ci, {"kind": "join_party", "party_code": "ALPHA"}, false, false)
			world.handle_npc_action(ci, {"kind": "enter_rift", "seed": 41001, "floors": 5}, false, false)
		else:
			world.handle_npc_action(ci, {"kind": "join_party", "party_code": "BETA"}, false, false)
			world.handle_npc_action(ci, {"kind": "enter_rift", "seed": 42002, "floors": 5}, false, false)

		var cn := ClientNetState.new()
		cn.configure(data.mmo_balance)
		var init_full := world.build_full_snapshot(ps.zone_id, ci)
		cn.ingest_packet(init_full, ci, 0.0, world.zones[ps.zone_id], data.mmo_balance.get("player", {}))
		client_nets[ci] = cn

	var total_ticks: int = 12000  # 10 simulated minutes @ 20 Hz (dt = 0.05s)
	var dt: float = 0.05
	var sim_ms: float = 0.0

	var max_tick_ms: float = 0.0
	var total_tick_ms: float = 0.0
	var total_delta_bytes: int = 0
	var total_delta_pkts: int = 0

	var mem_start: float = Performance.get_monitor(Performance.MEMORY_STATIC)
	var orphans_start: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var wall_start_ms: int = Time.get_ticks_msec()

	for tick in range(total_ticks):
		sim_ms += 50.0
		var t0_usec: int = Time.get_ticks_usec()

		for ci in range(1, num_clients + 1):
			var ps: MMOPlayerState = world.players.get(ci, null)
			if ps == null:
				continue
			var ang: float = float(tick % 120) * (TAU / 120.0) + float(ci)
			var mv := Vector2(cos(ang), sin(ang))
			var slot: int = (tick + ci) % 5 if ((tick + ci) % 10 == 0) else -1
			var cn: ClientNetState = client_nets[ci]
			var seq: int = cn.next_input_seq + 1
			cn.next_input_seq = seq
			world.handle_input_rpc(ci, mv, ps.pos + mv * 70.0, slot, false, false, tick % 80 == 0, seq, cn.last_acked_snap_seq)

		world.step(dt)

		# Periodic rejoin churn every 1500 ticks to exercise cleanup/allocations
		if tick > 0 and tick % 1500 == 0:
			var churn_pid: int = 5
			world.unregister_player(churn_pid)
			var np := world.register_player(churn_pid, "Soak05", "warden", {})
			np.zone_id = "ashen_outskirts"
			np.pos = Vector2(390.0, 320.0)
			var ncn := ClientNetState.new()
			ncn.configure(data.mmo_balance)
			var rf := world.build_full_snapshot(np.zone_id, churn_pid)
			ncn.ingest_packet(rf, churn_pid, sim_ms, world.zones[np.zone_id], data.mmo_balance.get("player", {}))
			client_nets[churn_pid] = ncn

		for ci in range(1, num_clients + 1):
			var ps: MMOPlayerState = world.players.get(ci, null)
			if ps == null:
				continue
			var pkt := world.build_delta_snapshot(ci)
			if pkt.is_empty():
				continue
			total_delta_bytes += var_to_bytes(pkt).size()
			total_delta_pkts += 1
			var cn: ClientNetState = client_nets[ci]
			cn.ingest_packet(pkt, ci, sim_ms, world.zones.get(ps.zone_id, {}), data.mmo_balance.get("player", {}))

		var tick_elapsed_ms: float = float(Time.get_ticks_usec() - t0_usec) / 1000.0
		total_tick_ms += tick_elapsed_ms
		if tick_elapsed_ms > max_tick_ms:
			max_tick_ms = tick_elapsed_ms

	# Clean up all peers so zero rift instances/sessions linger at shutdown
	for ci in range(1, num_clients + 1):
		world.unregister_player(ci)
	world.step(dt)

	var wall_sec: float = float(Time.get_ticks_msec() - wall_start_ms) / 1000.0
	var avg_tick_ms: float = total_tick_ms / float(total_ticks)
	var avg_pkt_bytes: float = float(total_delta_bytes) / float(maxi(1, total_delta_pkts))
	var bytes_per_sec_per_client: float = avg_pkt_bytes * 20.0
	var mem_end: float = Performance.get_monitor(Performance.MEMORY_STATIC)
	var mem_delta_mb: float = (mem_end - mem_start) / (1024.0 * 1024.0)
	var orphans_end: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)

	print(
		(
			"SOAK_16P_10M | ticks=%d wall=%.2fs | avg_tick=%.2f ms max_tick=%.2f ms | pkt_avg=%.1f B bw_per_client=%.2f KB/s | mem_delta=%.2f MB | orphans=%.0f->%.0f | rifts_left=%d"
			% [
				total_ticks,
				wall_sec,
				avg_tick_ms,
				max_tick_ms,
				avg_pkt_bytes,
				bytes_per_sec_per_client / 1024.0,
				mem_delta_mb,
				orphans_start,
				orphans_end,
				world.rift_mgr.instances.size(),
			]
		)
	)

	var failed: bool = false
	if avg_tick_ms >= 50.0:
		push_error("[SOAK] Average tick exceeded 50ms budget: %.2f ms" % avg_tick_ms)
		failed = true
	if mem_delta_mb > 32.0:
		push_error("[SOAK] Static memory grew more than 32 MB threshold: %.2f MB" % mem_delta_mb)
		failed = true
	if orphans_end > orphans_start:
		push_error("[SOAK] Orphan node leak detected: %.0f -> %.0f" % [orphans_start, orphans_end])
		failed = true
	if world.rift_mgr.instances.size() != 0:
		push_error("[SOAK] Leaked Rift instances at shutdown: %d" % world.rift_mgr.instances.size())
		failed = true

	if failed:
		quit(1)
		return
	print("SOAK_PASSED")
	quit(0)
