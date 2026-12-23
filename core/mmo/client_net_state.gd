class_name ClientNetState
extends RefCounted

## Handles delta reconstruction, 100ms entity interpolation buffer, and local movement prediction/reconciliation.

var interp_delay_ms: float = 100.0
var buffer_limit: int = 16
var reconcile_snap_threshold_px: float = 28.0
var reconcile_hard_snap_px: float = 96.0
var reconcile_blend_rate: float = 14.0

var local_peer_id: int = 1
var last_acked_snap_seq: int = 0
var reconstructed_snap: Dictionary = {}
var _snap_history_by_seq: Dictionary = {} # seq -> reconstructed full Dictionary
var me_data: Dictionary = {}
var current_zone_id: String = "emberwatch_hub"

var _snap_buffer: Array[Dictionary] = [] # sorted oldest -> newest
var _latest_recv_local_ms: float = 0.0
var _latest_server_t_ms: float = 0.0
var est_rtt_ms: float = 0.0
var est_loss_pct: float = 0.0
var est_bytes_per_sec: float = 0.0
var _rx_bytes_window: int = 0
var _rx_window_start_ms: float = 0.0
var _rx_expected_pkts: int = 0
var _rx_dropped_pkts: int = 0
var _highest_pkt_seq: int = 0

# Client prediction for local player movement
var has_predicted_pos: bool = false
var predicted_pos: Vector2 = Vector2.ZERO
var next_input_seq: int = 0
var _pending_inputs: Array[Dictionary] = []


func configure(mmo_balance: Dictionary) -> void:
	var net_cfg: Dictionary = mmo_balance.get("network", {})
	interp_delay_ms = float(net_cfg.get("interpolation_delay_ms", 100.0))
	buffer_limit = maxi(4, int(net_cfg.get("snapshot_buffer_size", 16)))
	reconcile_snap_threshold_px = float(net_cfg.get("reconcile_snap_threshold_px", 28.0))
	reconcile_hard_snap_px = float(net_cfg.get("reconcile_hard_snap_px", 96.0))
	reconcile_blend_rate = float(net_cfg.get("reconcile_blend_rate", 14.0))


func reset() -> void:
	last_acked_snap_seq = 0
	reconstructed_snap.clear()
	_snap_history_by_seq.clear()
	me_data.clear()
	_snap_buffer.clear()
	has_predicted_pos = false
	_pending_inputs.clear()
	est_rtt_ms = 0.0
	est_loss_pct = 0.0
	est_bytes_per_sec = 0.0
	_rx_bytes_window = 0
	_rx_window_start_ms = 0.0
	_rx_expected_pkts = 0
	_rx_dropped_pkts = 0
	_highest_pkt_seq = 0


func ingest_packet(
	pkt: Dictionary, p_local_peer_id: int, now_local_ms: float, zone_data: Dictionary, player_cfg: Dictionary, pkt_bytes: int = 0
) -> bool:
	local_peer_id = p_local_peer_id
	var is_full: bool = int(pkt.get("full", 1)) == 1
	var pkt_seq: int = int(pkt.get("q", 0))
	var base_seq: int = int(pkt.get("b", 0))
	_record_rx_telemetry(pkt, now_local_ms, pkt_seq, pkt_bytes)

	var base_state: Dictionary = reconstructed_snap
	if not is_full:
		if reconstructed_snap.is_empty():
			return false
		if pkt_seq > 0 and pkt_seq <= last_acked_snap_seq:
			return false
		if base_seq <= 0 or not _snap_history_by_seq.has(base_seq):
			return false
		base_state = _snap_history_by_seq[base_seq]

	reconstructed_snap = SnapshotCodec.apply_packet(base_state, pkt)
	if pkt_seq > 0:
		last_acked_snap_seq = pkt_seq
		_snap_history_by_seq[pkt_seq] = reconstructed_snap
		if _snap_history_by_seq.size() > 20:
			var keys: Array = _snap_history_by_seq.keys()
			keys.sort()
			while _snap_history_by_seq.size() > 16:
				_snap_history_by_seq.erase(keys.pop_front())

	var prev_zone: String = current_zone_id
	current_zone_id = str(reconstructed_snap.get("zone_id", current_zone_id))
	if reconstructed_snap.has("me") and not (reconstructed_snap["me"] as Dictionary).is_empty():
		me_data = reconstructed_snap["me"]

	var parsed := _parse_snapshot(reconstructed_snap)
	if is_full and prev_zone != current_zone_id:
		_snap_buffer.clear()
		_snap_history_by_seq.clear()
		if pkt_seq > 0:
			_snap_history_by_seq[pkt_seq] = reconstructed_snap
		has_predicted_pos = false
		_pending_inputs.clear()

	_snap_buffer.append(parsed)
	while _snap_buffer.size() > buffer_limit:
		_snap_buffer.pop_front()

	_latest_recv_local_ms = now_local_ms
	_latest_server_t_ms = float(parsed["t_ms"])

	_reconcile_local_player(parsed, zone_data, player_cfg, is_full)
	return true


func predict_local_step(delta: float, move_vec: Vector2, zone_data: Dictionary, player_cfg: Dictionary) -> int:
	next_input_seq += 1
	var mv: Vector2 = move_vec.limit_length(1.0)
	_pending_inputs.append({"seq": next_input_seq, "dt": delta, "mv": mv})
	if _pending_inputs.size() > 64:
		_pending_inputs.pop_front()

	if has_predicted_pos and not zone_data.is_empty() and mv.length_squared() > 0.01:
		var spd: float = _calc_local_speed(player_cfg)
		predicted_pos = _step_walkable_pos(predicted_pos, mv, spd, delta, zone_data, player_cfg)
	return next_input_seq


func _reconcile_local_player(parsed: Dictionary, zone_data: Dictionary, player_cfg: Dictionary, is_full: bool) -> void:
	var players_map: Dictionary = parsed["players"]
	if not players_map.has(local_peer_id):
		return
	var auth_p: MMOPlayerState = players_map[local_peer_id]
	var auth_pos: Vector2 = auth_p.pos
	if not me_data.is_empty() and me_data.has("px") and me_data.has("py"):
		auth_pos = Vector2(float(me_data["px"]), float(me_data["py"]))

	var acked_input: int = int(me_data.get("ak", 0))
	while not _pending_inputs.is_empty() and int(_pending_inputs[0]["seq"]) <= acked_input:
		_pending_inputs.pop_front()

	if is_full or not has_predicted_pos or not auth_p.alive:
		predicted_pos = auth_pos
		has_predicted_pos = true
		if not auth_p.alive:
			_pending_inputs.clear()
		return

	var target_pos: Vector2 = auth_pos
	if not zone_data.is_empty():
		var spd: float = _calc_local_speed(player_cfg)
		for inp_v in _pending_inputs:
			var inp: Dictionary = inp_v
			var mv: Vector2 = inp["mv"]
			if mv.length_squared() > 0.01:
				target_pos = _step_walkable_pos(target_pos, mv, spd, float(inp["dt"]), zone_data, player_cfg)

	var err_dist: float = predicted_pos.distance_to(target_pos)
	if err_dist > reconcile_hard_snap_px:
		predicted_pos = target_pos
	elif err_dist > reconcile_snap_threshold_px:
		predicted_pos = predicted_pos.lerp(target_pos, clampf(reconcile_blend_rate * 0.05, 0.25, 0.75))
	elif err_dist > 1.5:
		predicted_pos = predicted_pos.lerp(target_pos, 0.20)


func sample_world(now_local_ms: float) -> Dictionary:
	if _snap_buffer.is_empty():
		return {
			"players": [] as Array[MMOPlayerState],
			"monsters": [] as Array[MMOMonsterState],
			"projectiles": [] as Array[MMOProjectileState],
			"telegraphs": [] as Array[MMOTelegraphState],
			"loot_bags": [] as Array[MMOLootBagState],
		}

	var est_server_now: float = _latest_server_t_ms + maxf(0.0, minf(250.0, now_local_ms - _latest_recv_local_ms))
	var render_t: float = est_server_now - interp_delay_ms

	var frame_a: Dictionary = _snap_buffer[0]
	var frame_b: Dictionary = _snap_buffer[_snap_buffer.size() - 1]
	for i in range(_snap_buffer.size() - 1):
		var fa: Dictionary = _snap_buffer[i]
		var fb: Dictionary = _snap_buffer[i + 1]
		if float(fa["t_ms"]) <= render_t and float(fb["t_ms"]) >= render_t:
			frame_a = fa
			frame_b = fb
			break

	var alpha: float = 1.0
	var span: float = float(frame_b["t_ms"]) - float(frame_a["t_ms"])
	if span > 1.0:
		alpha = clampf((render_t - float(frame_a["t_ms"])) / span, 0.0, 1.0)
	elif render_t <= float(frame_a["t_ms"]):
		frame_b = frame_a
		alpha = 0.0

	var out_players: Array[MMOPlayerState] = []
	var b_players: Dictionary = frame_b["players"]
	var a_players: Dictionary = frame_a["players"]
	for pid_v in b_players.keys():
		var pid: int = int(pid_v)
		var pb: MMOPlayerState = b_players[pid]
		var out_p := MMOPlayerState.from_snapshot(pb.to_snapshot())
		if pid == local_peer_id and has_predicted_pos and out_p.alive:
			out_p.pos = predicted_pos
		elif a_players.has(pid):
			var pa: MMOPlayerState = a_players[pid]
			if pa.pos.distance_to(pb.pos) < 120.0:
				out_p.pos = pa.pos.lerp(pb.pos, alpha)
		out_players.append(out_p)

	var out_monsters: Array[MMOMonsterState] = []
	var b_mobs: Dictionary = frame_b["monsters"]
	var a_mobs: Dictionary = frame_a["monsters"]
	for mid_v in b_mobs.keys():
		var mid: int = int(mid_v)
		var mb: MMOMonsterState = b_mobs[mid]
		var out_m := MMOMonsterState.from_snapshot(mb.to_snapshot())
		if a_mobs.has(mid):
			var ma: MMOMonsterState = a_mobs[mid]
			if ma.pos.distance_to(mb.pos) < 120.0:
				out_m.pos = ma.pos.lerp(mb.pos, alpha)
		out_monsters.append(out_m)

	var out_projs: Array[MMOProjectileState] = []
	var b_projs: Dictionary = frame_b["projectiles"]
	var a_projs: Dictionary = frame_a["projectiles"]
	for prid_v in b_projs.keys():
		var prid: int = int(prid_v)
		var prb: MMOProjectileState = b_projs[prid]
		var out_pr := MMOProjectileState.from_snapshot(prb.to_snapshot())
		if a_projs.has(prid):
			var pra: MMOProjectileState = a_projs[prid]
			out_pr.pos = pra.pos.lerp(prb.pos, alpha)
		out_projs.append(out_pr)

	var out_tgs: Array[MMOTelegraphState] = []
	for tg_v in (frame_b["telegraphs"] as Dictionary).values():
		out_tgs.append(tg_v as MMOTelegraphState)

	var out_bags: Array[MMOLootBagState] = []
	for b_v in (frame_b["loot_bags"] as Dictionary).values():
		out_bags.append(b_v as MMOLootBagState)

	return {
		"players": out_players,
		"monsters": out_monsters,
		"projectiles": out_projs,
		"telegraphs": out_tgs,
		"loot_bags": out_bags,
	}


func _parse_snapshot(snap: Dictionary) -> Dictionary:
	var players_map: Dictionary = {}
	for p_v in snap.get("players", []):
		var p: MMOPlayerState = MMOPlayerState.from_snapshot(p_v as Dictionary)
		players_map[p.peer_id] = p

	var mobs_map: Dictionary = {}
	for m_v in snap.get("monsters", []):
		var m: MMOMonsterState = MMOMonsterState.from_snapshot(m_v as Dictionary)
		mobs_map[m.id] = m

	var projs_map: Dictionary = {}
	for pr_v in snap.get("projectiles", []):
		var pr: MMOProjectileState = MMOProjectileState.from_snapshot(pr_v as Dictionary)
		projs_map[pr.id] = pr

	var tgs_map: Dictionary = {}
	for tg_v in snap.get("telegraphs", []):
		var tg: MMOTelegraphState = MMOTelegraphState.from_snapshot(tg_v as Dictionary)
		tgs_map[tg.id] = tg

	var bags_map: Dictionary = {}
	for b_v in snap.get("loot_bags", []):
		var bg: MMOLootBagState = MMOLootBagState.from_snapshot(b_v as Dictionary)
		bags_map[bg.id] = bg

	return {
		"t_ms": int(snap.get("t", 0)),
		"q": int(snap.get("q", 0)),
		"players": players_map,
		"monsters": mobs_map,
		"projectiles": projs_map,
		"telegraphs": tgs_map,
		"loot_bags": bags_map,
	}


func _calc_local_speed(player_cfg: Dictionary) -> float:
	var stats: Dictionary = me_data.get("stats", {})
	var base_spd: float = float(stats.get("speed", 100.0))
	var scale: float = float(player_cfg.get("move_speed_scale", 1.15))
	var spd_min: float = float(player_cfg.get("move_speed_min", 70.0))
	var spd_max: float = float(player_cfg.get("move_speed_max", 195.0))
	return clampf(base_spd * scale, spd_min, spd_max)


func _step_walkable_pos(cur: Vector2, mv: Vector2, spd: float, delta: float, zone_data: Dictionary, player_cfg: Dictionary) -> Vector2:
	var rad: float = float(player_cfg.get("collision_radius_px", 7.0))
	var step_v: Vector2 = mv * spd * delta
	var out: Vector2 = cur
	var try_x := Vector2(out.x + step_v.x, out.y)
	if MMOZoneBuilder.is_world_walkable(zone_data, try_x, rad):
		out = try_x
	var try_y := Vector2(out.x, out.y + step_v.y)
	if MMOZoneBuilder.is_world_walkable(zone_data, try_y, rad):
		out = try_y
	return out


func _record_rx_telemetry(pkt: Dictionary, now_local_ms: float, pkt_seq: int, pkt_bytes: int) -> void:
	if _rx_window_start_ms <= 0.0:
		_rx_window_start_ms = now_local_ms
	var bsz: int = pkt_bytes if pkt_bytes > 0 else var_to_bytes(pkt).size()
	_rx_bytes_window += bsz
	var win_ms: float = now_local_ms - _rx_window_start_ms
	if win_ms >= 1000.0:
		est_bytes_per_sec = float(_rx_bytes_window) * (1000.0 / win_ms)
		_rx_bytes_window = 0
		_rx_window_start_ms = now_local_ms
	if _latest_recv_local_ms > 0.0:
		var dt_ms: float = clampf(now_local_ms - _latest_recv_local_ms, 10.0, 2000.0)
		est_rtt_ms = dt_ms if est_rtt_ms <= 0.0 else lerpf(est_rtt_ms, dt_ms, 0.2)
	if pkt_seq > _highest_pkt_seq:
		if _highest_pkt_seq > 0:
			var gap: int = maxi(0, pkt_seq - _highest_pkt_seq - 1)
			_rx_expected_pkts += gap + 1
			_rx_dropped_pkts += gap
			est_loss_pct = 100.0 * float(_rx_dropped_pkts) / float(maxi(1, _rx_expected_pkts))
		else:
			_rx_expected_pkts += 1
		_highest_pkt_seq = pkt_seq
