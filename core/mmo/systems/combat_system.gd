class_name CombatSystem
extends RefCounted

## Handles player skills, projectiles, AoE telegraphs, dashes, and damage calculation.


func perform_dash(world: MMOServerWorld, ps: MMOPlayerState) -> void:
	var combat_cfg: Dictionary = world.data.mmo_balance.get("combat", {})
	ps.dash_cd = float(combat_cfg.get("dash_cooldown_sec", 2.6))
	ps.invuln_timer = float(combat_cfg.get("dash_invuln_sec", 0.35))
	var dir: Vector2 = ps.move_vec
	if dir.length_squared() < 0.05:
		dir = (ps.aim_pos - ps.pos).normalized()
	if dir.length_squared() < 0.05:
		dir = Vector2(float(ps.facing), 0.0)
	var zdata: Dictionary = world.zones[ps.zone_id]
	var cur: Vector2 = ps.pos
	for _s in range(6):
		var cand: Vector2 = cur + dir * 11.0
		if MMOZoneBuilder.is_world_walkable(zdata, cand, 7.0):
			cur = cand
		else:
			break
	ps.pos = cur
	world.emit_event({"type": "vfx", "kind": "dash", "zone_id": ps.zone_id, "pos": cur, "color": "#88d4ff"})


func use_healing_potion(world: MMOServerWorld, ps: MMOPlayerState) -> void:
	var core: Player = ps.core
	for qi in range(4):
		var it: ItemInstance = core.quick_slots[qi]
		if it != null and it.category == "consumable":
			var eff: Dictionary = it.use_effect
			if str(eff.get("type", "")) == "heal" or eff.has("heal"):
				var amt: int = maxi(15, int(eff.get("amount", eff.get("heal", 25))))
				ps.hp = mini(ps.max_hp, ps.hp + amt)
				core.quick_slots[qi] = null
				world.emit_event({"type": "combat_text", "zone_id": ps.zone_id, "pos": ps.pos, "text": "+%d HP" % amt, "kind": "heal"})
				return


func try_start_skill(world: MMOServerWorld, ps: MMOPlayerState, slot_idx: int, aim_pos: Vector2) -> void:
	if StatusSystem.has_status(ps.statuses, "stun"):
		return
	var skills: Array = world.data.skills_by_class.get(ps.class_id, [])
	if slot_idx < 0 or slot_idx >= skills.size():
		return
	var sk: Dictionary = skills[slot_idx]
	if ps.cooldowns[slot_idx] > 0.0:
		return
	var cost: float = float(sk.get("mana_cost", 0.0))
	if ps.mana < cost:
		return
	var zdef: Dictionary = world.zones[ps.zone_id]["def"]
	if bool(zdef.get("safe_zone", false)) and str(sk.get("type", "")) != "buff_self":
		return

	ps.mana -= cost
	ps.cooldowns[slot_idx] = float(sk.get("cooldown", 1.0))
	var ct: float = float(sk.get("cast_time", 0.0))
	if ct > 0.01:
		ps.cast_timer = ct
		ps.cast_max = ct
		ps.cast_skill_idx = slot_idx
		ps.cast_aim = aim_pos
	else:
		execute_player_skill(world, ps, slot_idx, aim_pos)


func execute_player_skill(world: MMOServerWorld, ps: MMOPlayerState, slot_idx: int, aim_pos: Vector2) -> void:
	var skills: Array = world.data.skills_by_class.get(ps.class_id, [])
	if slot_idx < 0 or slot_idx >= skills.size():
		return
	var sk: Dictionary = skills[slot_idx]
	var stype: String = str(sk.get("type", "melee_arc"))
	var zid: String = ps.zone_id
	var pos: Vector2 = ps.pos
	var dir: Vector2 = (aim_pos - pos).normalized()
	if dir.length_squared() < 0.01:
		dir = Vector2(float(ps.facing), 0.0)

	ps.attack_anim = 0.22
	var mult: float = float(sk.get("damage_mult", 1.0))
	var status_id: String = str(sk.get("status", ""))
	var status_dur: float = float(sk.get("status_dur", 3.0))
	var col: String = str(sk.get("color", "#ffd25a"))
	var zone_mobs: Array = world.monsters.get(zid, [])

	match stype:
		"melee_arc":
			var rng_px: float = float(sk.get("range", 44.0))
			var half_arc: float = deg_to_rad(float(sk.get("arc_deg", 110.0)) * 0.5)
			world.emit_event({"type": "vfx", "kind": "slash", "zone_id": zid, "pos": pos + dir * 20.0, "angle": dir.angle(), "color": col})
			for m_v in zone_mobs:
				var m: MMOMonsterState = m_v
				if not m.alive:
					continue
				var to_m: Vector2 = m.pos - pos
				if to_m.length() <= rng_px + 12.0:
					var ang: float = absf(dir.angle_to(to_m.normalized())) if to_m.length_squared() > 1.0 else 0.0
					if ang <= half_arc:
						damage_monster(world, ps, m, mult, status_id, status_dur)

		"aoe_self":
			var rad: float = float(sk.get("radius", 80.0))
			world.emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": pos, "radius": rad, "color": col})
			if str(sk.get("id", "")) == "warden_consecrate":
				var heal_v: int = maxi(8, int(round(float(ps.max_hp) * 0.10)))
				ps.hp = mini(ps.max_hp, ps.hp + heal_v)
				world.emit_event({"type": "combat_text", "zone_id": zid, "pos": pos, "text": "+%d" % heal_v, "kind": "heal"})
			for m_v in zone_mobs:
				var m: MMOMonsterState = m_v
				if m.alive and (m.pos - pos).length() <= rad + 10.0:
					damage_monster(world, ps, m, mult, status_id, status_dur)

		"buff_self":
			var b_mods: Dictionary = {}
			if sk.has("buff_armour"):
				b_mods["armour"] = int(sk["buff_armour"])
			if sk.has("buff_evasion"):
				b_mods["evasion"] = int(sk["buff_evasion"])
			if sk.has("buff_power"):
				b_mods["power"] = int(sk["buff_power"])
			ps.buffs[str(sk["id"])] = {"dur": float(sk.get("buff_dur", 5.0)), "mods": b_mods}
			if sk.has("heal_pct"):
				var h: int = maxi(8, int(round(float(ps.max_hp) * float(sk["heal_pct"]) / 100.0)))
				ps.hp = mini(ps.max_hp, ps.hp + h)
				world.emit_event({"type": "combat_text", "zone_id": zid, "pos": pos, "text": "+%d" % h, "kind": "heal"})
			StatusSystem.recompute_player_derived(ps)
			world.emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": pos, "radius": 28.0, "color": col})

		"projectile":
			spawn_projectile(world, ps.peer_id, true, zid, pos + dir * 10.0, dir * float(sk.get("speed", 350.0)), float(sk.get("range", 250.0)), mult, status_id, status_dur, col)

		"projectile_fan":
			var cnt: int = int(sk.get("count", 3))
			var spread: float = deg_to_rad(float(sk.get("spread_deg", 40.0)))
			var base_a: float = dir.angle()
			for i in range(cnt):
				var frac: float = 0.0 if cnt <= 1 else (float(i) / float(cnt - 1) - 0.5)
				var a: float = base_a + frac * spread
				var pdir := Vector2(cos(a), sin(a))
				spawn_projectile(world, ps.peer_id, true, zid, pos + pdir * 10.0, pdir * float(sk.get("speed", 360.0)), float(sk.get("range", 240.0)), mult, status_id, status_dur, col)

		"ground_aoe":
			var target: Vector2 = pos + (aim_pos - pos).limit_length(float(sk.get("range", 220.0)))
			var dmg: int = calc_player_raw_damage(world, ps, mult)
			var tg := MMOTelegraphState.new()
			tg.id = world.alloc_id()
			tg.zone_id = zid
			tg.pos = target
			tg.radius = float(sk.get("radius", 64.0))
			tg.timer = 0.35
			tg.max_timer = 0.35
			tg.is_player = true
			tg.owner_id = ps.peer_id
			tg.damage = dmg
			tg.status_id = status_id
			tg.status_dur = status_dur
			tg.color = col
			world.telegraphs.append(tg)

		"dash_strike":
			var max_r: float = float(sk.get("range", 140.0))
			var steps: int = 8
			var step_len: float = minf(max_r, (aim_pos - pos).length()) / float(steps)
			var zdata: Dictionary = world.zones[zid]
			var cur: Vector2 = pos
			for _i in range(steps):
				var cand: Vector2 = cur + dir * step_len
				if MMOZoneBuilder.is_world_walkable(zdata, cand, 7.0):
					cur = cand
				else:
					break
			ps.pos = cur
			ps.invuln_timer = 0.25
			world.emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": cur, "radius": 44.0, "color": col})
			for m_v in zone_mobs:
				var m: MMOMonsterState = m_v
				if m.alive and (m.pos - cur).length() <= 50.0:
					damage_monster(world, ps, m, mult, status_id, status_dur)


func spawn_projectile(
	world: MMOServerWorld,
	owner_id: int,
	is_player: bool,
	zid: String,
	pos: Vector2,
	vel: Vector2,
	max_range: float,
	mult: float,
	status_id: String,
	status_dur: float,
	col: String
) -> void:
	var pr := MMOProjectileState.new()
	pr.id = world.alloc_id()
	pr.owner_id = owner_id
	pr.is_player = is_player
	pr.zone_id = zid
	pr.pos = pos
	pr.vel = vel
	pr.range_left = max_range
	pr.mult = mult
	pr.status_id = status_id
	pr.status_dur = status_dur
	pr.color = col
	world.projectiles.append(pr)


func calc_player_raw_damage(world: MMOServerWorld, ps: MMOPlayerState, mult: float) -> int:
	var core: Player = ps.core
	var rng_vec: Vector2i = core.get_weapon_damage_range()
	var upg_bonus: int = ps.weapon_upgrade * 2
	var roll: int = world.rng.randi_range(rng_vec.x + upg_bonus, rng_vec.y + upg_bonus + 1)
	var pwr: float = core.stats.get_stat("power", 0.0)
	return maxi(1, int(round(float(roll) * maxf(0.3, 1.0 + pwr / 100.0) * mult)))


func damage_monster(world: MMOServerWorld, ps: MMOPlayerState, m: MMOMonsterState, mult: float, status_id: String, status_dur: float) -> void:
	if not m.alive:
		return
	var core: Player = ps.core
	var hit_chance: float = clampf(84.0 + core.stats.get_stat("accuracy", 0.0) - float(m.evasion), 10.0, 98.0)
	if world.rng.randf_range(0.0, 100.0) >= hit_chance:
		world.emit_event({"type": "combat_text", "zone_id": m.zone_id, "pos": m.pos, "text": "MISS", "kind": "miss"})
		return

	var crit_chance: float = core.stats.get_stat("crit_chance", 8.0)
	var is_crit: bool = world.rng.randf_range(0.0, 100.0) < crit_chance
	var raw: float = float(calc_player_raw_damage(world, ps, mult))
	if is_crit:
		raw *= 1.6
	var armour_eff: float = float(m.armour) * (0.5 if is_crit else 1.0)
	var mit: float = 100.0 / (100.0 + maxf(0.0, armour_eff))
	var dmg: int = maxi(1, int(round(raw * mit)))

	m.hp = maxi(0, m.hp - dmg)
	m.aggro[ps.peer_id] = float(m.aggro.get(ps.peer_id, 0.0)) + float(dmg)

	if not status_id.is_empty():
		StatusSystem.apply_status(m.statuses, status_id, status_dur, 3)

	# Knockback non-boss monsters away from attacker when walkable
	var kb_dist: float = (12.0 if is_crit else 6.0) * (0.25 if m.is_boss or m.is_elite else 1.0)
	if kb_dist >= 2.0 and world.zones.has(m.zone_id):
		var kb_dir: Vector2 = (m.pos - ps.pos).normalized()
		if kb_dir.length_squared() > 0.1:
			var cand_kb: Vector2 = m.pos + kb_dir * kb_dist
			if MMOZoneBuilder.is_world_walkable(world.zones[m.zone_id], cand_kb, 7.0):
				m.pos = cand_kb

	world.emit_event({
		"type": "vfx",
		"kind": "hit_impact",
		"zone_id": m.zone_id,
		"pos": m.pos,
		"crit": is_crit,
		"dmg": dmg,
		"color": "#ffd25a" if is_crit else "#ffffff",
	})
	world.emit_event({
		"type": "combat_text",
		"zone_id": m.zone_id,
		"pos": m.pos,
		"text": ("!" if is_crit else "") + str(dmg),
		"kind": "crit" if is_crit else "dmg",
	})

	if m.hp <= 0:
		world.monster_sys.kill_monster(world, m, ps.peer_id, ps.player_name)


func damage_player(world: MMOServerWorld, ps: MMOPlayerState, raw_dmg: int, source_name: String, status_id: String, status_dur: float) -> void:
	if not ps.alive:
		return
	if ps.invuln_timer > 0.0:
		world.emit_event({"type": "vfx", "kind": "iframe", "zone_id": ps.zone_id, "pos": ps.pos, "color": "#66e0ff"})
		world.emit_event({"type": "combat_text", "zone_id": ps.zone_id, "pos": ps.pos, "text": "EVADE", "kind": "iframe"})
		return
	var core: Player = ps.core
	var eva: float = core.stats.get_stat("evasion", 5.0)
	if world.rng.randf_range(0.0, 100.0) < clampf(eva * 0.6, 0.0, 45.0):
		world.emit_event({"type": "combat_text", "zone_id": ps.zone_id, "pos": ps.pos, "text": "DODGE", "kind": "miss"})
		return
	var arm: float = core.stats.get_stat("armour", 5.0) + float(ps.armour_upgrade) * 3.0
	var mit: float = 100.0 / (100.0 + maxf(0.0, arm))
	var dmg: int = maxi(1, int(round(float(raw_dmg) * mit)))
	ps.hp = maxi(0, ps.hp - dmg)
	if not status_id.is_empty():
		StatusSystem.apply_status(ps.statuses, status_id, status_dur, 2)
	world.emit_event({"type": "vfx", "kind": "player_hit", "zone_id": ps.zone_id, "pos": ps.pos, "dmg": dmg, "color": "#ff4040"})
	world.emit_event({"type": "combat_text", "zone_id": ps.zone_id, "pos": ps.pos, "text": "-" + str(dmg), "kind": "player_hurt"})
	if ps.hp <= 0:
		kill_player(world, ps, source_name)


func kill_player(world: MMOServerWorld, ps: MMOPlayerState, source_name: String) -> void:
	world.emit_event({
		"type": "player_died",
		"peer_id": ps.peer_id,
		"zone_id": ps.zone_id,
		"source": source_name,
	})
	if not ps.rift_instance_id.is_empty():
		var handled: bool = world.rift_mgr.on_player_died(world, ps)
		if handled:
			var r_inst := world.rift_mgr.get_instance_for_player(ps)
			if r_inst != null and not r_inst.finished_ended:
				ps.alive = false
				ps.respawn_timer = 2.5
				ps.cast_timer = 0.0
			return
	ps.alive = false
	var combat_cfg: Dictionary = world.data.mmo_balance.get("combat", {})
	ps.respawn_timer = float(combat_cfg.get("respawn_delay_sec", 3.0))
	ps.cast_timer = 0.0
	var pen_pct: float = float(combat_cfg.get("death_gold_penalty_pct", 0.1))
	var lost_gold: int = int(floor(float(ps.gold) * pen_pct))
	ps.gold = maxi(0, ps.gold - lost_gold)
	world.emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s fell to %s! Respawning in Emberwatch..." % [ps.player_name, source_name]})


func respawn_player_at_hub(world: MMOServerWorld, ps: MMOPlayerState) -> void:
	if not ps.rift_instance_id.is_empty() and world.rift_mgr.respawn_player_in_rift(world, ps):
		return
	var hub_def: Dictionary = world.zones["emberwatch_hub"]["def"]
	var sp: Array = hub_def.get("spawn_tile", [18, 15])
	ps.zone_id = "emberwatch_hub"
	ps.pos = Vector2((float(sp[0]) + 0.5) * MMOServerWorld.TILE_PX, (float(sp[1]) + 0.5) * MMOServerWorld.TILE_PX)
	ps.alive = true
	ps.hp = ps.max_hp
	ps.mana = ps.max_mana
	ps.statuses.clear()


func step_projectiles(world: MMOServerWorld, delta: float) -> void:
	for pr_v in world.projectiles.duplicate():
		var pr: MMOProjectileState = pr_v
		if not world.projectiles.has(pr):
			continue
		var step_v: Vector2 = pr.vel * delta
		pr.pos += step_v
		pr.range_left -= step_v.length()
		var zid: String = pr.zone_id

		if not world.zones.has(zid) or pr.range_left <= 0.0 or not MMOZoneBuilder.is_world_walkable(world.zones[zid], pr.pos, 2.0):
			world.projectiles.erase(pr)
			continue

		if pr.is_player:
			var hit := false
			if world.players.has(pr.owner_id):
				var ps: MMOPlayerState = world.players[pr.owner_id]
				for m_v in world.monsters.get(zid, []):
					var m: MMOMonsterState = m_v
					if m.alive and (m.pos - pr.pos).length() <= 14.0:
						damage_monster(world, ps, m, pr.mult, pr.status_id, pr.status_dur)
						hit = true
						break
			if hit:
				world.projectiles.erase(pr)
		else:
			var hit_p := false
			for pid_v in world.players.keys():
				var ps: MMOPlayerState = world.players[int(pid_v)]
				if ps.alive and ps.zone_id == zid and (ps.pos - pr.pos).length() <= 12.0:
					damage_player(world, ps, int(round(pr.mult)), "Ranged Foe", pr.status_id, pr.status_dur)
					hit_p = true
					break
			if hit_p:
				world.projectiles.erase(pr)


func step_telegraphs(world: MMOServerWorld, delta: float) -> void:
	for tg_v in world.telegraphs.duplicate():
		var tg: MMOTelegraphState = tg_v
		if not world.telegraphs.has(tg):
			continue
		tg.timer -= delta
		if tg.timer <= 0.0:
			var zid: String = tg.zone_id
			var rad: float = tg.radius
			world.telegraphs.erase(tg)
			world.emit_event({"type": "vfx", "kind": "ring", "zone_id": zid, "pos": tg.pos, "radius": rad, "color": tg.color})
			if tg.is_player:
				if world.players.has(tg.owner_id):
					var ps: MMOPlayerState = world.players[tg.owner_id]
					for m_v in world.monsters.get(zid, []):
						var m: MMOMonsterState = m_v
						if m.alive and (m.pos - tg.pos).length() <= rad + 10.0:
							damage_monster(world, ps, m, 1.8, tg.status_id, tg.status_dur)
			else:
				for pid_v in world.players.keys():
					var ps: MMOPlayerState = world.players[int(pid_v)]
					if ps.alive and ps.zone_id == zid and (ps.pos - tg.pos).length() <= rad:
						damage_player(world, ps, tg.damage, "Boss AoE", tg.status_id, tg.status_dur)
