class_name MonsterAISystem
extends RefCounted

## Handles monster camp spawning, aggro selection, boss phases, leashing, and deaths.


func spawn_zone_camps(world: MMOServerWorld, zid: String, zdef: Dictionary) -> void:
	for camp_v in zdef.get("camps", []):
		var camp: Dictionary = camp_v
		var cp: Array = camp.get("pos", [20, 20])
		var center := Vector2((float(cp[0]) + 0.5) * MMOServerWorld.TILE_PX, (float(cp[1]) + 0.5) * MMOServerWorld.TILE_PX)
		var depth: int = int(camp.get("depth", 1))
		var is_boss: bool = bool(camp.get("boss", false))
		var elite_first: bool = bool(camp.get("elite_first", false))
		var list: Array = camp.get("monsters", [])
		for i in range(list.size()):
			var m_def_id: String = str(list[i])
			var angle: float = float(i) * (TAU / maxf(1.0, float(list.size())))
			var off: Vector2 = Vector2.ZERO if is_boss else Vector2(cos(angle), sin(angle)) * 28.0
			var m: MMOMonsterState = create_mob(world, zid, m_def_id, center + off, depth, (elite_first and i == 0), is_boss)
			if m != null:
				(world.monsters[zid] as Array).append(m)


func create_mob(world: MMOServerWorld, zid: String, def_id: String, spawn_pos: Vector2, depth: int, elite: bool, is_boss: bool) -> MMOMonsterState:
	if not world.data.monsters.has(def_id):
		return null
	var mdef: Dictionary = world.data.monsters[def_id]
	var sc: Dictionary = world.data.balance.get("scaling", {})
	var hp_mult: float = 1.0 + float(sc.get("monster_hp_per_depth", 0.14)) * float(depth)
	var dmg_mult: float = 1.0 + float(sc.get("monster_dmg_per_depth", 0.10)) * float(depth)
	if elite:
		hp_mult += 0.55
		dmg_mult += 0.25

	var max_hp: int = maxi(12, int(round(float(mdef.get("hp", 16)) * hp_mult * (2.2 if is_boss else 1.5))))
	var dmg_min: int = maxi(2, int(round(float(mdef.get("damage_min", 4)) * dmg_mult)))
	var dmg_max: int = maxi(dmg_min, int(round(float(mdef.get("damage_max", 7)) * dmg_mult)))

	var m := MMOMonsterState.new()
	m.id = world.alloc_id()
	m.def_id = def_id
	m.monster_name = ("Elite " if elite else "") + str(mdef.get("name", "Fiend"))
	m.zone_id = zid
	m.pos = spawn_pos
	m.spawn_pos = spawn_pos
	m.facing = 1
	m.hp = max_hp
	m.max_hp = max_hp
	m.dmg_min = dmg_min
	m.dmg_max = dmg_max
	var mcfg_c: Dictionary = world.data.mmo_balance.get("monsters", {})
	m.armour = int(mdef.get("armour", 2)) + depth
	m.evasion = int(mdef.get("evasion", 5))
	m.speed = float(mdef.get("speed", 95)) * float(mcfg_c.get("speed_scale", 0.72))
	m.attack_range = float(mdef.get("range", 1)) * 28.0 + 12.0
	m.ai_behaviour = str(mdef.get("ai_behaviour", "melee_chaser"))
	m.xp_reward = int(mdef.get("xp", 12)) * (2 if elite else 1)
	m.loot_chance = float(mdef.get("loot_chance", 0.35)) + (0.45 if elite else 0.0)
	m.depth = depth
	m.is_elite = elite
	m.is_boss = is_boss
	m.boss_phase = 1
	m.alive = true
	m.special_cd = 4.0
	m.anim_t = world.rng.randf_range(0.0, 4.0)
	return m


func step_monsters(world: MMOServerWorld, delta: float) -> void:
	for zid_v in world.monsters.keys():
		var zid: String = str(zid_v)
		var list: Array = world.monsters[zid]
		var zdata: Dictionary = world.zones[zid]
		for m_v in list:
			var m: MMOMonsterState = m_v
			if not m.alive:
				m.respawn_timer -= delta
				if m.respawn_timer <= 0.0:
					m.alive = true
					m.hp = m.max_hp
					m.pos = m.spawn_pos
					m.boss_phase = 1
					m.statuses.clear()
				continue

			m.anim_t += delta * 4.5
			m.attack_cd = maxf(0.0, m.attack_cd - delta)
			m.special_cd = maxf(0.0, m.special_cd - delta)

			StatusSystem.tick_monster_statuses(m, delta, world)
			if not m.alive:
				continue
			if StatusSystem.has_status(m.statuses, "stun"):
				continue

			if m.is_boss and m.boss_phase == 1 and m.hp <= m.max_hp / 2:
				m.boss_phase = 2
				m.speed *= 1.25
				world.emit_event({"type": "chat", "zone_id": zid, "sender": "BOSS", "text": "%s enters Phase 2!" % m.monster_name})

			var target_ps: MMOPlayerState = pick_mob_target(world, m)
			if target_ps == null:
				var to_sp: Vector2 = m.spawn_pos - m.pos
				if to_sp.length() > 14.0:
					m.pos += to_sp.normalized() * m.speed * delta
					m.hp = mini(m.max_hp, m.hp + 1)
				m.cast_timer = 0.0
				continue

			var leash_dist: float = float(world.data.mmo_balance.get("monsters", {}).get("leash_distance_px", 260.0))
			if (m.pos - m.spawn_pos).length() > leash_dist and not m.is_boss:
				m.aggro.clear()
				continue

			if m.cast_timer > 0.0:
				m.cast_timer -= delta
				if m.cast_timer <= 0.0:
					m.cast_name = ""
				continue

			var to_p: Vector2 = target_ps.pos - m.pos
			var dist: float = to_p.length()
			m.facing = 1 if to_p.x >= 0 else -1

			if (m.is_boss or m.ai_behaviour == "caster") and m.special_cd <= 0.0 and dist <= 220.0:
				m.special_cd = 4.5 if m.is_boss and m.boss_phase == 2 else 6.5
				m.cast_timer = 0.85
				m.cast_max = 0.85
				m.cast_name = "Ashen Slam" if m.is_boss else "Hex Blast"
				m.cast_target = target_ps.pos
				var tg := MMOTelegraphState.new()
				tg.id = world.alloc_id()
				tg.zone_id = zid
				tg.pos = target_ps.pos
				tg.radius = 62.0 if m.is_boss else 42.0
				tg.timer = 0.85
				tg.max_timer = 0.85
				tg.is_player = false
				tg.owner_id = m.id
				tg.damage = int(round(float(m.dmg_max) * 1.45))
				tg.status_id = "burn" if m.is_boss else "slow"
				tg.status_dur = 3.5
				tg.color = "#ff3838"
				world.telegraphs.append(tg)
				continue

			var atk_r: float = m.attack_range
			if m.ai_behaviour == "ranged_kiter" and dist < 56.0 and m.attack_cd > 0.2:
				var away_dir: Vector2 = (-to_p).normalized()
				var step_away: Vector2 = away_dir * m.speed * 0.9 * delta
				var akx := Vector2(m.pos.x + step_away.x, m.pos.y)
				if MMOZoneBuilder.is_world_walkable(zdata, akx, 7.0):
					m.pos = akx
				var aky := Vector2(m.pos.x, m.pos.y + step_away.y)
				if MMOZoneBuilder.is_world_walkable(zdata, aky, 7.0):
					m.pos = aky
			elif dist <= atk_r:
				if m.attack_cd <= 0.0:
					m.attack_cd = float(world.data.mmo_balance.get("monsters", {}).get("attack_cooldown_sec", 1.25))
					if atk_r > 60.0:
						var dir: Vector2 = to_p.normalized()
						world.combat_sys.spawn_projectile(world, m.id, false, zid, m.pos + dir * 10.0, dir * 240.0, atk_r + 40.0, float(m.dmg_max), "", 0.0, "#ff5844")
					else:
						world.combat_sys.damage_player(world, target_ps, world.rng.randi_range(m.dmg_min, m.dmg_max), m.monster_name, "", 0.0)
			else:
				var spd: float = m.speed * (0.65 if StatusSystem.has_status(m.statuses, "slow") else 1.0)
				if m.ai_behaviour == "ambusher" and dist < 120.0:
					spd *= 1.35
				elif m.ai_behaviour == "pack_hunter":
					spd *= 1.12
				var step_v: Vector2 = to_p.normalized() * spd * delta
				var try_x := Vector2(m.pos.x + step_v.x, m.pos.y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_x, 7.0):
					m.pos = try_x
				var try_y := Vector2(m.pos.x, m.pos.y + step_v.y)
				if MMOZoneBuilder.is_world_walkable(zdata, try_y, 7.0):
					m.pos = try_y


func pick_mob_target(world: MMOServerWorld, m: MMOMonsterState) -> MMOPlayerState:
	var zid: String = m.zone_id
	var best_ps: MMOPlayerState = null
	var best_threat: float = -1.0
	for pid_v in m.aggro.keys():
		var pid: int = int(pid_v)
		if world.players.has(pid):
			var ps: MMOPlayerState = world.players[pid]
			if ps.alive and ps.zone_id == zid and (ps.pos - m.pos).length() <= 280.0:
				var thr: float = float(m.aggro[pid_v])
				if thr > best_threat:
					best_threat = thr
					best_ps = ps
	if best_ps != null:
		return best_ps

	var mcfg: Dictionary = world.data.mmo_balance.get("monsters", {})
	var sight: float = float(mcfg.get("boss_sight_px", 175.0)) if m.is_boss else float(mcfg.get("mob_sight_px", 135.0))
	var closest_d: float = sight
	for pid_v in world.players.keys():
		var ps: MMOPlayerState = world.players[int(pid_v)]
		if ps.alive and ps.zone_id == zid:
			var d: float = (ps.pos - m.pos).length()
			if d < closest_d:
				closest_d = d
				best_ps = ps
	return best_ps


func kill_monster(world: MMOServerWorld, m: MMOMonsterState, killer_peer_id: int, killer_name: String) -> void:
	m.alive = false
	var mcfg: Dictionary = world.data.mmo_balance.get("monsters", {})
	m.respawn_timer = float(mcfg.get("boss_respawn_sec", 90.0)) if m.is_boss else float(mcfg.get("mob_respawn_sec", 18.0))
	m.aggro.clear()
	m.cast_timer = 0.0

	var zid: String = m.zone_id
	var xp_gain: int = m.xp_reward
	var gold_gain: int = world.rng.randi_range(4, 10) + m.depth * 3 + (50 if m.is_boss else 0)
	var share_dist: float = float(mcfg.get("xp_share_distance_px", 260.0))

	for pid_v in world.players.keys():
		var pid: int = int(pid_v)
		var ps: MMOPlayerState = world.players[pid]
		if ps.zone_id != zid or not ps.alive:
			continue
		if pid == killer_peer_id or (ps.pos - m.pos).length() <= share_dist:
			world.quest_sys.grant_xp(world, ps, xp_gain)
			world.quest_sys.advance_quests(world, ps, m.def_id)
			ps.core.kills += 1

	world.loot_sys.drop_loot_bag(world, zid, m.pos, gold_gain, m.depth, m.is_elite, m.is_boss)
	world.rift_mgr.on_monster_killed(world, m)

	if m.is_boss:
		var nm: String = killer_name if not killer_name.is_empty() else "Heroes"
		world.emit_event({"type": "chat", "zone_id": "all", "sender": "WORLD", "text": "%s has been slain by %s!" % [m.monster_name, nm]})
