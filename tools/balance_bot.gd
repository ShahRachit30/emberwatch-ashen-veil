extends SceneTree

## Headless Godot balance bot driving the real MMOServerWorld + RiftManager simulation.
## Usage:
##   godot --headless --path . --script res://tools/balance_bot.gd -- --runs=500 --floors=10 --csv=build/balance_results.csv

const POLICIES := ["random", "cautious", "competent"]
const CLASS_IDS := ["warden", "rogue", "arcanist", "sentinel"]
const TILE_PX: float = MMOZoneBuilder.TILE_PX


class BotStats:
	extends RefCounted
	var policy: String = ""
	var runs: int = 0
	var wins: int = 0
	var total_floors: int = 0
	var total_deaths: int = 0
	var total_sim_sec: float = 0.0
	var total_potions: int = 0
	var total_gold: int = 0
	var total_level: int = 0
	var deaths_by_floor: Dictionary = {}
	var death_causes: Dictionary = {}


func _init() -> void:
	var cfg: Dictionary = _parse_args(OS.get_cmdline_user_args())
	if cfg.is_empty():
		cfg = _parse_args(OS.get_cmdline_args())

	var runs_per_policy: int = maxi(1, int(cfg.get("runs", 200)))
	var seed_offset: int = int(cfg.get("seed-offset", 0))
	var floors: int = clampi(int(cfg.get("floors", 10)), 5, 10)
	var csv_path: String = str(cfg.get("csv", "build/balance_results.csv"))
	var check_band: bool = bool(cfg.get("check_band", false))
	var trace_mode: bool = bool(cfg.get("trace", false))
	var min_clear: float = float(cfg.get("min_clear", 0.05))
	var max_clear: float = float(cfg.get("max_clear", 0.15))
	var max_random_clear: float = float(cfg.get("max_random_clear", 0.01))
	var selected_policies: Array[String] = []
	if cfg.has("policies"):
		for ps_v in str(cfg["policies"]).split(","):
			var pt: String = ps_v.strip_edges()
			if pt in POLICIES:
				selected_policies.append(pt)
	if selected_policies.is_empty():
		for p in POLICIES:
			selected_policies.append(p)

	var data := GameData.new()
	data.load_all()

	var t_start: int = Time.get_ticks_msec()
	var csv_rows: PackedStringArray = [
		"policy,seed,class_id,victory,max_floor,deaths,sim_minutes,potions_used,gold_earned,level_reached,primary_death_cause"
	]
	var summaries: Dictionary = {}

	for policy in selected_policies:
		var st := BotStats.new()
		st.policy = policy
		for i in range(runs_per_policy):
			var seed_val: int = 10000 + seed_offset + i
			var cid: String = CLASS_IDS[(seed_offset + i) % CLASS_IDS.size()]
			var res: Dictionary = _run_single_rift(data, policy, seed_val, cid, floors, trace_mode)
			st.runs += 1
			if bool(res["victory"]):
				st.wins += 1
			st.total_floors += int(res["max_floor"])
			st.total_deaths += int(res["deaths"])
			st.total_sim_sec += float(res["sim_sec"])
			st.total_potions += int(res["potions_used"])
			st.total_gold += int(res["gold_earned"])
			st.total_level += int(res["level_reached"])
			var d_floors: Dictionary = res["deaths_by_floor"]
			for fl_k in d_floors.keys():
				st.deaths_by_floor[fl_k] = int(st.deaths_by_floor.get(fl_k, 0)) + int(d_floors[fl_k])
			var causes: Dictionary = res["death_causes"]
			for c_k in causes.keys():
				st.death_causes[c_k] = int(st.death_causes.get(c_k, 0)) + int(causes[c_k])

			(
				csv_rows
				. append(
					(
						"%s,%d,%s,%d,%d,%d,%.2f,%d,%d,%d,%s"
						% [
							policy,
							seed_val,
							cid,
							1 if bool(res["victory"]) else 0,
							int(res["max_floor"]),
							int(res["deaths"]),
							float(res["sim_sec"]) / 60.0,
							int(res["potions_used"]),
							int(res["gold_earned"]),
							int(res["level_reached"]),
							str(res["last_cause"]).replace(",", "_"),
						]
					)
				)
			)
		summaries[policy] = st

	_write_csv(csv_path, "\n".join(csv_rows) + "\n")
	var elapsed_sec: float = float(Time.get_ticks_msec() - t_start) / 1000.0
	print("=== GODOT REAL-WORLD RIFT BALANCE SWEEP (%d runs/policy, %d floors, %.1fs wall) ===" % [runs_per_policy, floors, elapsed_sec])
	for policy in selected_policies:
		var st: BotStats = summaries[policy]
		var clear_pct: float = 100.0 * float(st.wins) / float(st.runs)
		var avg_fl: float = float(st.total_floors) / float(st.runs)
		var avg_deaths: float = float(st.total_deaths) / float(st.runs)
		var avg_min: float = (st.total_sim_sec / 60.0) / float(st.runs)
		var avg_pot: float = float(st.total_potions) / float(st.runs)
		var avg_gold: float = float(st.total_gold) / float(st.runs)
		var avg_lvl: float = float(st.total_level) / float(st.runs)
		print(
			(
				"Policy=%-9s | clear=%5.2f%% (%d/%d) | avg_floor=%4.2f | avg_deaths=%4.2f | avg_min=%4.2f | avg_pot=%4.2f | avg_gold=%5.1f | avg_lvl=%4.2f | top_causes=%s | deaths_by_floor=%s"
				% [
					policy,
					clear_pct,
					st.wins,
					st.runs,
					avg_fl,
					avg_deaths,
					avg_min,
					avg_pot,
					avg_gold,
					avg_lvl,
					_format_top_counts(st.death_causes, 5),
					_format_floor_counts(st.deaths_by_floor),
				]
			)
		)
	print("CSV written to: %s" % csv_path)

	if check_band:
		var comp_rate: float = 0.0
		var rand_rate: float = 0.0
		var fail_band: bool = false
		if summaries.has("competent"):
			var comp_st: BotStats = summaries["competent"]
			comp_rate = float(comp_st.wins) / float(comp_st.runs)
			if comp_rate < min_clear or comp_rate > max_clear:
				fail_band = true
		if summaries.has("random"):
			var rand_st: BotStats = summaries["random"]
			rand_rate = float(rand_st.wins) / float(rand_st.runs)
			if rand_rate > max_random_clear:
				fail_band = true
		if fail_band:
			push_error(
				(
					"[BALANCE] Band check FAILED: competent=%.3f (band %.3f..%.3f), random=%.3f (max %.3f)"
					% [comp_rate, min_clear, max_clear, rand_rate, max_random_clear]
				)
			)
			quit(1)
			return
		print("[BALANCE] Band check PASSED: competent=%.2f%%, random=%.2f%%" % [comp_rate * 100.0, rand_rate * 100.0])
	quit(0)


func _run_single_rift(data: GameData, policy: String, seed_val: int, class_id: String, floors: int, trace_mode: bool = false) -> Dictionary:
	var world := MMOServerWorld.new()
	world.initialize(data, seed_val, false)
	var ps: MMOPlayerState = world.register_player(1, "Bot_" + class_id, class_id, {})
	var start_gold: int = ps.gold

	# Stand at Rift Obelisk [18, 9] and enter Rift via NpcSystem
	ps.pos = Vector2(18.5 * TILE_PX, 9.5 * TILE_PX)
	world.handle_npc_action(1, {"kind": "enter_rift", "seed": seed_val, "floors": floors, "daily": false}, true, false)

	var bot_rng := RandomNumberGenerator.new()
	bot_rng.seed = seed_val * 37 + policy.hash()

	var dt: float = 0.05
	var max_sim_sec: float = 360.0
	var sim_sec: float = 0.0
	var victory: bool = false
	var ended: bool = false
	var max_floor: int = 1
	var deaths: int = 0
	var potions_used: int = 0
	var deaths_by_floor: Dictionary = {}
	var death_causes: Dictionary = {}
	var last_cause: String = "Victory"

	var cached_zid: String = ""
	var cached_goal := Vector2i(-1, -1)
	var cached_dist_field: PackedInt32Array = PackedInt32Array()
	var bfs_recalc_t: float = 0.0
	var random_wander := Vector2.ZERO
	var last_bag_equip_t: float = 0.0
	var stuck_anchor_pos: Vector2 = ps.pos
	var stuck_timer: float = 0.0
	var unstuck_timer: float = 0.0
	var unstuck_dir := Vector2.ZERO

	while sim_sec < max_sim_sec and not ended:
		sim_sec += dt
		bfs_recalc_t -= dt
		var inst: RiftManager.RiftInstance = world.rift_mgr.get_instance_for_player(ps)
		if inst != null:
			max_floor = maxi(max_floor, inst.max_floor_reached)

		if not ps.alive:
			world.apply_player_input(1, Vector2.ZERO, ps.pos + Vector2(16, 0), -1, false, false, false)
		else:
			var zid: String = ps.zone_id
			var zdata: Dictionary = world.zones.get(zid, {})

			# Auto-equip upgrades & spend talents periodically for competent policy
			if policy == "competent" and sim_sec - last_bag_equip_t >= 1.5:
				last_bag_equip_t = sim_sec
				_competent_manage_gear_and_talents(world, ps)

			var decision: Dictionary = _decide_action(
				world, ps, zdata, policy, bot_rng, cached_zid, cached_goal, cached_dist_field, bfs_recalc_t, random_wander
			)
			cached_zid = str(decision["cached_zid"])
			cached_goal = decision["cached_goal"]
			cached_dist_field = decision["cached_field"]
			bfs_recalc_t = float(decision["recalc_t"])
			random_wander = decision["wander"]

			if ps.cast_timer <= 0.0:
				if (ps.pos - stuck_anchor_pos).length() < 3.0:
					stuck_timer += dt
				else:
					stuck_anchor_pos = ps.pos
					stuck_timer = 0.0
			else:
				stuck_timer = 0.0

			if stuck_timer >= 2.5 and policy != "random":
				unstuck_timer = 0.9
				stuck_timer = 0.0
				unstuck_dir = _pick_unstuck_dir(zdata, ps.pos, bot_rng)
				bfs_recalc_t = 0.0
			if unstuck_timer > 0.0:
				unstuck_timer -= dt
				decision["move"] = unstuck_dir
				decision["reason"] = "unstuck"

			if trace_mode and fmod(sim_sec, 60.0) < dt:
				print(
					(
						"[TRACE] t=%.1fs zid=%s pos=%s mv=%s reason=%s goal=%s interact=%s hp=%d/%d"
						% [
							sim_sec,
							zid,
							ps.pos,
							decision["move"],
							str(decision.get("reason", "")),
							cached_goal,
							decision["interact"],
							ps.hp,
							ps.max_hp,
						]
					)
				)

			var pot_before: int = _count_quick_potions(ps.core)
			var use_pot: bool = bool(decision["potion"])
			world.apply_player_input(
				1, decision["move"], decision["aim"], int(decision["slot"]), bool(decision["dash"]), bool(decision["interact"]), use_pot
			)
			if use_pot and _count_quick_potions(ps.core) < pot_before:
				potions_used += 1
			elif use_pot and policy == "competent":
				# Fallback to consuming vial from backpack if quick slots ran out
				for uid_v in ps.core.inventory.items_by_uid.keys():
					var it: ItemInstance = ps.core.inventory.items_by_uid[uid_v]
					if it.category == "consumable":
						if world.handle_inventory_action(1, {"kind": "use", "uid": int(uid_v)}, false):
							potions_used += 1
							break

		var evs: Array = world.step(dt)
		for ev_v in evs:
			var ev: Dictionary = ev_v
			var etype: String = str(ev.get("type", ""))
			if etype == "player_died":
				deaths += 1
				var fl_d: int = _parse_floor_from_zid(str(ev.get("zone_id", ps.zone_id)))
				deaths_by_floor[fl_d] = int(deaths_by_floor.get(fl_d, 0)) + 1
				var src: String = str(ev.get("source", "Unknown"))
				death_causes[src] = int(death_causes.get(src, 0)) + 1
				last_cause = src
			elif etype == "rift_ended":
				ended = true
				victory = bool(ev.get("victory", false))
				max_floor = maxi(max_floor, int(ev.get("floors_cleared", max_floor)))
				if victory:
					last_cause = "Victory"
				break

	if not ended:
		last_cause = "Timeout"
	return {
		"victory": victory,
		"max_floor": max_floor,
		"deaths": deaths,
		"sim_sec": sim_sec,
		"potions_used": potions_used,
		"gold_earned": maxi(0, ps.gold - start_gold),
		"level_reached": ps.core.level,
		"deaths_by_floor": deaths_by_floor,
		"death_causes": death_causes,
		"last_cause": last_cause,
	}


func _decide_action(
	world: MMOServerWorld,
	ps: MMOPlayerState,
	zdata: Dictionary,
	policy: String,
	rng: RandomNumberGenerator,
	cached_zid: String,
	cached_goal: Vector2i,
	cached_field: PackedInt32Array,
	recalc_t: float,
	wander: Vector2
) -> Dictionary:
	var mv := Vector2.ZERO
	var mv_reason: String = "idle"
	var aim: Vector2 = ps.pos + Vector2(float(ps.facing) * 48.0, 0.0)
	var slot: int = -1
	var dash: bool = false
	var interact: bool = false
	var potion: bool = false

	# 1. Potion thresholds
	var hp_ratio: float = float(ps.hp) / maxf(1.0, float(ps.max_hp))
	if policy == "cautious" and hp_ratio <= 0.55:
		potion = true
	elif policy == "competent" and hp_ratio <= 0.48:
		potion = true
	elif policy == "random" and hp_ratio <= 0.25 and rng.randf() < 0.05:
		potion = true

	# 2. Telegraph avoidance
	var danger_escape := Vector2.ZERO
	var urgent_dash: bool = false
	if policy != "random":
		for tg in world.telegraphs:
			if tg.zone_id != ps.zone_id or tg.is_player:
				continue
			var d_tg: float = (ps.pos - tg.pos).length()
			if d_tg <= tg.radius + 16.0:
				var away: Vector2 = ps.pos - tg.pos
				if away.length_squared() < 1.0:
					away = Vector2(1.0, 0.0)
				danger_escape = away.normalized()
				if policy == "competent" and tg.timer <= 0.45 and ps.dash_cd <= 0.0:
					urgent_dash = true
				break

	# 3. Target monster selection
	var target_mob: MMOMonsterState = _pick_target_mob(world, ps, policy, rng)
	var has_mob_los: bool = target_mob != null and _has_los(zdata, ps.pos, target_mob.pos)
	var inst: RiftManager.RiftInstance = world.rift_mgr.get_instance_for_player(ps)
	var revives_left: int = inst.revives_left if inst != null else 3
	var low_life_retreat: bool = policy == "competent" and revives_left <= 1 and hp_ratio < 0.36

	# 4. Determine navigation goal (loot bag / stairs / mob)
	var goal_world: Vector2 = ps.pos
	var has_goal: bool = false
	if policy == "competent":
		for bag in world.loot_bags:
			if bag.zone_id == ps.zone_id:
				var can_take: bool = bag.gold > 0
				if not can_take and not bag.item_dict.is_empty():
					var bag_it := ItemInstance.from_dict(bag.item_dict)
					can_take = bool(ps.core.inventory.find_first_fit(bag_it).get("ok", false))
				if not can_take:
					continue
				var bd: float = (bag.pos - ps.pos).length()
				if bd <= 28.0:
					interact = true
					break
				if bd <= 84.0 and (target_mob == null or (target_mob.pos - ps.pos).length() > 110.0):
					goal_world = bag.pos
					has_goal = true
					break

	if not has_goal and target_mob != null:
		goal_world = target_mob.pos
		has_goal = true

	var portal_pos := _get_stairs_portal_pos(zdata)
	var on_final_boss_floor: bool = inst != null and _parse_floor_from_zid(ps.zone_id) == inst.floor_count
	var boss_alive_on_floor: bool = false
	var total_mobs: int = 0
	var alive_mobs_cnt: int = 0
	for m_v in world.monsters.get(ps.zone_id, []):
		var mm: MMOMonsterState = m_v
		total_mobs += 1
		if mm.alive:
			alive_mobs_cnt += 1
	if inst != null:
		var bid: int = int(inst.floor_boss_id.get(_parse_floor_from_zid(ps.zone_id), 0))
		if bid > 0:
			for m_v in world.monsters.get(ps.zone_id, []):
				if (m_v as MMOMonsterState).id == bid and (m_v as MMOMonsterState).alive:
					boss_alive_on_floor = true
					break

	var floor_ready_to_descend: bool = (
		(not on_final_boss_floor) and (not boss_alive_on_floor) and (alive_mobs_cnt <= int(ceil(float(total_mobs) * 0.45)))
	)
	if (
		not has_goal
		or floor_ready_to_descend
		or (not on_final_boss_floor and (target_mob == null or (not target_mob.is_boss and (portal_pos - ps.pos).length() < 120.0)))
	):
		goal_world = portal_pos
		has_goal = true
		if (portal_pos - ps.pos).length() <= 30.0:
			interact = true

	# 5. Pathfind / movement
	if danger_escape.length_squared() > 0.01:
		mv = danger_escape
		mv_reason = "danger_escape"
		dash = urgent_dash
	elif low_life_retreat and target_mob != null and (target_mob.pos - ps.pos).length() < 150.0:
		mv = (ps.pos - target_mob.pos).normalized()
		mv_reason = "low_life_retreat"
		if not MMOZoneBuilder.is_world_walkable(zdata, ps.pos + mv * 14.0, 7.0):
			mv = mv.rotated(PI * 0.5)
	elif policy == "random":
		mv_reason = "random"
		if has_goal and rng.randf() < 0.72:
			var goal_tile_r := Vector2i(int(goal_world.x / TILE_PX), int(goal_world.y / TILE_PX))
			if cached_zid != ps.zone_id or cached_goal != goal_tile_r or recalc_t <= 0.0 or cached_field.is_empty():
				cached_field = _compute_bfs_field(zdata, goal_tile_r)
				cached_zid = ps.zone_id
				cached_goal = goal_tile_r
				recalc_t = 1.0
			mv = _step_along_bfs(zdata, ps.pos, cached_field, goal_world)
		else:
			if (
				rng.randf() < 0.15
				or wander.length_squared() < 0.01
				or not MMOZoneBuilder.is_world_walkable(zdata, ps.pos + wander * 14.0, 7.0)
			):
				var ang: float = rng.randf_range(0.0, TAU)
				wander = Vector2(cos(ang), sin(ang))
			mv = wander
	elif has_goal:
		var goal_tile := Vector2i(int(goal_world.x / TILE_PX), int(goal_world.y / TILE_PX))
		var need_bfs: bool = cached_zid != ps.zone_id or cached_goal != goal_tile or recalc_t <= 0.0 or cached_field.is_empty()
		if need_bfs:
			cached_field = _compute_bfs_field(zdata, goal_tile)
			cached_zid = ps.zone_id
			cached_goal = goal_tile
			recalc_t = 0.6
		mv = _step_along_bfs(zdata, ps.pos, cached_field, goal_world)
		mv_reason = "bfs"

		# Kiting for ranged / cautious (only with line-of-sight and clear retreat space)
		if target_mob != null and has_mob_los:
			var d_mob: float = (target_mob.pos - ps.pos).length()
			var ranged_cls: bool = ps.class_id == "arcanist" or ps.class_id == "sentinel"
			if policy == "cautious" and (ps.cooldowns[0] > 0.05 or hp_ratio < 0.65) and d_mob < 70.0:
				var kite_v: Vector2 = (ps.pos - target_mob.pos).normalized()
				if MMOZoneBuilder.is_world_walkable(zdata, ps.pos + kite_v * 22.0, 7.0):
					mv = kite_v
					mv_reason = "kite_cautious"
			elif policy == "competent" and ranged_cls and d_mob < 64.0 and ps.cooldowns[0] > 0.05:
				var kite_r: Vector2 = (ps.pos - target_mob.pos).normalized()
				if MMOZoneBuilder.is_world_walkable(zdata, ps.pos + kite_r * 22.0, 7.0):
					mv = kite_r
					mv_reason = "kite_ranged"

	# 6. Skill & Aim selection
	if target_mob != null:
		aim = target_mob.pos
		var d_t: float = (target_mob.pos - ps.pos).length()
		if policy == "random":
			slot = rng.randi_range(-1, 4)
		elif has_mob_los:
			slot = _pick_skill_slot(world.data, ps, d_t, policy)

	return {
		"move": mv,
		"reason": mv_reason,
		"aim": aim,
		"slot": slot,
		"dash": dash,
		"interact": interact,
		"potion": potion,
		"cached_zid": cached_zid,
		"cached_goal": cached_goal,
		"cached_field": cached_field,
		"recalc_t": recalc_t,
		"wander": wander,
	}


func _pick_unstuck_dir(zdata: Dictionary, pos: Vector2, rng: RandomNumberGenerator) -> Vector2:
	var tx: int = int(pos.x / TILE_PX)
	var ty: int = int(pos.y / TILE_PX)
	var tile_center := Vector2((float(tx) + 0.5) * TILE_PX, (float(ty) + 0.5) * TILE_PX)
	if (tile_center - pos).length() > 3.0 and MMOZoneBuilder.is_world_walkable(zdata, tile_center, 7.0):
		return (tile_center - pos).normalized()
	var dirs := [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]
	for _k in range(8):
		var d: Vector2 = dirs[rng.randi_range(0, dirs.size() - 1)]
		if MMOZoneBuilder.is_world_walkable(zdata, pos + d * 18.0, 7.0):
			return d
	return Vector2(1, 0)


func _has_los(zdata: Dictionary, from_pos: Vector2, to_pos: Vector2) -> bool:
	var delta: Vector2 = to_pos - from_pos
	var dist: float = delta.length()
	if dist <= 16.0:
		return true
	var steps: int = int(ceil(dist / 12.0))
	for s in range(1, steps):
		var p: Vector2 = from_pos.lerp(to_pos, float(s) / float(steps))
		if not MMOZoneBuilder.is_world_walkable(zdata, p, 2.0):
			return false
	return true


func _pick_target_mob(world: MMOServerWorld, ps: MMOPlayerState, policy: String, rng: RandomNumberGenerator) -> MMOMonsterState:
	var mobs: Array = world.monsters.get(ps.zone_id, [])
	var alive_mobs: Array[MMOMonsterState] = []
	for m_v in mobs:
		var m: MMOMonsterState = m_v
		if m.alive:
			alive_mobs.append(m)
	if alive_mobs.is_empty():
		return null
	if policy == "random":
		return alive_mobs[rng.randi_range(0, alive_mobs.size() - 1)]

	var best: MMOMonsterState = null
	var best_score: float = -1e9
	for m in alive_mobs:
		var d: float = (m.pos - ps.pos).length()
		var sc: float = -d
		if policy == "competent":
			if m.is_boss:
				sc += 420.0
			elif m.ai_behaviour == "caster" or m.ai_behaviour == "ranged_kiter":
				sc += 95.0
			elif m.is_elite:
				sc += 45.0
			if m.hp < m.max_hp / 3:
				sc += 65.0
		if sc > best_score:
			best_score = sc
			best = m
	return best


func _pick_skill_slot(data: GameData, ps: MMOPlayerState, dist_px: float, policy: String) -> int:
	var skills: Array = data.skills_by_class.get(ps.class_id, [])
	# Check tactical high-impact slots 1..4 first
	for idx in [2, 3, 1, 4]:
		if idx >= skills.size() or ps.cooldowns[idx] > 0.0:
			continue
		var sk: Dictionary = skills[idx]
		if ps.mana < float(sk.get("mana_cost", 0.0)):
			continue
		var stype: String = str(sk.get("type", "melee_arc"))
		if stype == "buff_self" and (dist_px <= 140.0 or float(ps.hp) < float(ps.max_hp) * 0.85):
			return idx
		if stype == "aoe_self" and dist_px <= float(sk.get("radius", 80.0)) + 8.0:
			return idx
		if stype == "projectile" and dist_px <= float(sk.get("range", 240.0)):
			if policy == "competent" or dist_px > 54.0:
				return idx
		if stype == "melee_arc" and dist_px <= float(sk.get("range", 44.0)) + 12.0:
			return idx
	# Basic attack slot 0
	if not skills.is_empty() and ps.cooldowns[0] <= 0.0:
		var s0: Dictionary = skills[0]
		var r0: float = float(s0.get("range", 44.0)) + 12.0
		if dist_px <= r0:
			return 0
	return -1


func _competent_manage_gear_and_talents(world: MMOServerWorld, ps: MMOPlayerState) -> void:
	while ps.unspent_talents > 0:
		var picked: String = ""
		for tid in ["vital_ash", "ember_blade", "iron_skin", "critical_focus", "deadeye", "swift_step"]:
			if int(ps.talents.get(tid, 0)) < 3:
				picked = tid
				break
		if picked.is_empty():
			break
		if not world.handle_npc_action(1, {"kind": "choose_talent", "talent_id": picked}, false, false):
			break

	var cur_w: ItemInstance = ps.core.equipment.get("weapon", null)
	var cur_a: ItemInstance = ps.core.equipment.get("armour", null)
	var cur_w_score: int = (cur_w.damage_max + cur_w.damage_min) if cur_w != null else 0
	var cur_a_score: int = int(cur_a.get_total_modifiers().get("armour", 0)) if cur_a != null else 0
	for uid_v in ps.core.inventory.items_by_uid.keys():
		var it: ItemInstance = ps.core.inventory.items_by_uid[uid_v]
		if it.slot == "weapon" and (it.damage_max + it.damage_min) > cur_w_score:
			world.handle_inventory_action(1, {"kind": "equip", "uid": int(uid_v), "slot": "weapon"}, false)
			break
		if it.slot == "armour" and int(it.get_total_modifiers().get("armour", 0)) > cur_a_score:
			world.handle_inventory_action(1, {"kind": "equip", "uid": int(uid_v), "slot": "armour"}, false)
			break


func _get_stairs_portal_pos(zdata: Dictionary) -> Vector2:
	var zdef: Dictionary = zdata.get("def", {})
	for pt_v in zdef.get("portals", []):
		var pp: Array = (pt_v as Dictionary).get("pos", [10, 10])
		return Vector2((float(pp[0]) + 0.5) * TILE_PX, (float(pp[1]) + 0.5) * TILE_PX)
	return Vector2(10.5 * TILE_PX, 10.5 * TILE_PX)


func _compute_bfs_field(zdata: Dictionary, goal: Vector2i) -> PackedInt32Array:
	var w: int = int(zdata.get("width", 0))
	var h: int = int(zdata.get("height", 0))
	var field := PackedInt32Array()
	if w <= 0 or h <= 0:
		return field
	field.resize(w * h)
	field.fill(999999)
	var gx: int = clampi(goal.x, 0, w - 1)
	var gy: int = clampi(goal.y, 0, h - 1)
	var grid: PackedInt32Array = zdata.get("grid", PackedInt32Array())
	if grid.size() < w * h:
		return field
	var q: Array[Vector2i] = [Vector2i(gx, gy)]
	field[gy * w + gx] = 0
	var head: int = 0
	while head < q.size():
		var cur: Vector2i = q[head]
		head += 1
		var nd: int = field[cur.y * w + cur.x] + 1
		for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = cur.x + dir.x
			var ny: int = cur.y + dir.y
			if nx < 0 or nx >= w or ny < 0 or ny >= h:
				continue
			var idx: int = ny * w + nx
			if field[idx] <= nd:
				continue
			if MMOZoneBuilder.is_tile_solid(grid[idx]):
				continue
			field[idx] = nd
			q.append(Vector2i(nx, ny))
	return field


func _step_along_bfs(zdata: Dictionary, pos: Vector2, field: PackedInt32Array, fallback_goal: Vector2) -> Vector2:
	var w: int = int(zdata.get("width", 0))
	var h: int = int(zdata.get("height", 0))
	if w <= 0 or h <= 0 or field.size() < w * h:
		return (fallback_goal - pos).normalized()
	var tx: int = clampi(int(pos.x / TILE_PX), 0, w - 1)
	var ty: int = clampi(int(pos.y / TILE_PX), 0, h - 1)
	var best_d: int = field[ty * w + tx]
	var best_tile := Vector2i(tx, ty)
	for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = tx + dir.x
		var ny: int = ty + dir.y
		if nx < 0 or nx >= w or ny < 0 or ny >= h:
			continue
		var d: int = field[ny * w + nx]
		if d < best_d:
			best_d = d
			best_tile = Vector2i(nx, ny)
	if best_tile == Vector2i(tx, ty) or best_d >= 999999:
		return (fallback_goal - pos).normalized()
	var waypoint := Vector2((float(best_tile.x) + 0.5) * TILE_PX, (float(best_tile.y) + 0.5) * TILE_PX)
	var vec: Vector2 = waypoint - pos
	if vec.length_squared() > 1.0 and not MMOZoneBuilder.is_world_walkable(zdata, pos + vec.normalized() * 8.0, 7.0):
		var cur_center := Vector2((float(tx) + 0.5) * TILE_PX, (float(ty) + 0.5) * TILE_PX)
		var to_center: Vector2 = cur_center - pos
		if to_center.length_squared() > 2.0:
			return to_center.normalized()
	if vec.length_squared() < 1.0:
		return (fallback_goal - pos).normalized()
	return vec.normalized()


func _count_quick_potions(core: Player) -> int:
	var n: int = 0
	for q in core.quick_slots:
		if q != null and (q as ItemInstance).category == "consumable":
			n += 1
	return n


func _parse_floor_from_zid(zid: String) -> int:
	var fidx: int = zid.rfind("_f")
	if fidx >= 0:
		return maxi(1, int(zid.substr(fidx + 2)))
	return 1


func _parse_args(args: PackedStringArray) -> Dictionary:
	var out: Dictionary = {}
	for a in args:
		if not a.begins_with("--"):
			continue
		var clean: String = a.substr(2)
		var eq: int = clean.find("=")
		if eq > 0:
			out[clean.substr(0, eq)] = clean.substr(eq + 1)
		else:
			out[clean] = true
	return out


func _write_csv(path: String, content: String) -> void:
	var abs_p: String = ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(abs_p.get_base_dir())
	var f := FileAccess.open(abs_p, FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.flush()
		f.close()


func _format_top_counts(counts: Dictionary, limit: int) -> String:
	var pairs: Array = []
	for k in counts.keys():
		pairs.append({"k": str(k), "v": int(counts[k])})
	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["v"]) > int(b["v"]))
	var out: PackedStringArray = []
	for i in range(mini(limit, pairs.size())):
		out.append("%s:%d" % [pairs[i]["k"], pairs[i]["v"]])
	return "[" + ", ".join(out) + "]"


func _format_floor_counts(counts: Dictionary) -> String:
	var ks: Array = counts.keys()
	ks.sort()
	var out: PackedStringArray = []
	for k in ks:
		out.append("F%s:%d" % [str(k), int(counts[k])])
	return "{" + ", ".join(out) + "}"
