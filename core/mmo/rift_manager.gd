class_name RiftManager
extends RefCounted

## Manages seeded procedural co-op Rift dungeon instances (per-party lifetime, floors 5-10, daily UTC seed, revives).

const TILE_PX := MMOZoneBuilder.TILE_PX


class RiftInstance extends RefCounted:
	var instance_id: String = ""
	var party_key: String = ""
	var seed: int = 1
	var is_daily: bool = false
	var floor_count: int = 5
	var current_floor: int = 1
	var max_floor_reached: int = 1
	var revives_left: int = 3
	var revives_used: int = 0
	var floor_zones: Dictionary = {} # int floor_idx -> String zone_id
	var floor_spawns: Dictionary = {} # int floor_idx -> Vector2
	var floor_boss_id: Dictionary = {} # int floor_idx -> int mob_id (0 if none)
	var reward_gold: int = 0
	var reward_xp: int = 0
	var completed: bool = false
	var finished_ended: bool = false


var instances: Dictionary = {} # instance_id -> RiftInstance
var zone_to_instance: Dictionary = {} # zone_id -> instance_id
var _next_instance_num: int = 1


static func get_daily_rift_seed(utc_date: Dictionary = {}) -> int:
	var d: Dictionary = utc_date if not utc_date.is_empty() else Time.get_date_dict_from_system(true)
	var y: int = int(d.get("year", 2026))
	var m: int = int(d.get("month", 1))
	var day: int = int(d.get("day", 1))
	return y * 10000 + m * 100 + day


func clear() -> void:
	instances.clear()
	zone_to_instance.clear()
	_next_instance_num = 1


func get_instance_for_zone(zone_id: String) -> RiftInstance:
	if not zone_to_instance.has(zone_id):
		return null
	return instances.get(str(zone_to_instance[zone_id]), null)


func get_instance_for_player(ps: MMOPlayerState) -> RiftInstance:
	if ps == null or ps.rift_instance_id.is_empty():
		return null
	return instances.get(ps.rift_instance_id, null)


func find_party_instance(party_key: String) -> RiftInstance:
	for inst_v in instances.values():
		var inst: RiftInstance = inst_v
		if inst.party_key == party_key and not inst.finished_ended:
			return inst
	return null


func enter_rift(world: MMOServerWorld, ps: MMOPlayerState, requested_seed: int, requested_floors: int, is_daily: bool = false) -> RiftInstance:
	var rcfg: Dictionary = world.data.mmo_balance.get("rifts", {})
	var min_f: int = int(rcfg.get("min_floors", 5))
	var max_f: int = int(rcfg.get("max_floors", 10))
	var def_rev: int = int(rcfg.get("max_revives_per_run", 3))

	var party_key: String = ps.party_id if not ps.party_id.is_empty() else "solo_%d" % ps.peer_id
	var inst: RiftInstance = find_party_instance(party_key)
	if inst == null:
		inst = RiftInstance.new()
		inst.instance_id = "rift_%d" % _next_instance_num
		_next_instance_num += 1
		inst.party_key = party_key
		inst.seed = get_daily_rift_seed() if is_daily else (requested_seed if requested_seed != 0 else 10101)
		inst.is_daily = is_daily
		inst.floor_count = clampi(requested_floors, min_f, max_f)
		inst.revives_left = def_rev
		instances[inst.instance_id] = inst
		_generate_floor_zone(world, inst, 1)

	var target_floor: int = inst.current_floor
	if not inst.floor_zones.has(target_floor):
		_generate_floor_zone(world, inst, target_floor)

	var zid: String = str(inst.floor_zones[target_floor])
	ps.rift_instance_id = inst.instance_id
	ps.zone_id = zid
	ps.pos = inst.floor_spawns[target_floor]
	ps.cast_timer = 0.0
	world.emit_event({"type": "zone_changed", "peer_id": ps.peer_id, "zone_id": zid})
	world.emit_event({"type": "chat", "zone_id": zid, "peer_id": ps.peer_id, "sender": "RIFT", "text": "Entered Rift Floor %d/%d (Seed: %d)." % [target_floor, inst.floor_count, inst.seed]})
	return inst


func handle_rift_portal_interact(world: MMOServerWorld, ps: MMOPlayerState) -> bool:
	var inst: RiftInstance = get_instance_for_zone(ps.zone_id)
	if inst == null:
		return false
	var fl: int = _floor_of_zone(inst, ps.zone_id)
	var boss_id: int = int(inst.floor_boss_id.get(fl, 0))
	if boss_id > 0:
		for m_v in world.monsters.get(ps.zone_id, []):
			var m: MMOMonsterState = m_v
			if m.id == boss_id and m.alive:
				world.emit_event({"type": "chat", "zone_id": ps.zone_id, "peer_id": ps.peer_id, "sender": "RIFT", "text": "Defeat %s before descending!" % m.monster_name})
				return true

	if fl < inst.floor_count:
		var next_fl: int = fl + 1
		inst.current_floor = maxi(inst.current_floor, next_fl)
		inst.max_floor_reached = maxi(inst.max_floor_reached, next_fl)
		if not inst.floor_zones.has(next_fl):
			_generate_floor_zone(world, inst, next_fl)
		var next_zid: String = str(inst.floor_zones[next_fl])
		ps.zone_id = next_zid
		ps.pos = inst.floor_spawns[next_fl]
		ps.cast_timer = 0.0
		world.emit_event({"type": "zone_changed", "peer_id": ps.peer_id, "zone_id": next_zid})
		world.emit_event({"type": "chat", "zone_id": next_zid, "peer_id": ps.peer_id, "sender": "RIFT", "text": "Descended to Rift Floor %d/%d (Seed: %d)." % [next_fl, inst.floor_count, inst.seed]})
		return true

	complete_rift(world, inst)
	return true


func on_monster_killed(world: MMOServerWorld, m: MMOMonsterState) -> void:
	var inst: RiftInstance = get_instance_for_zone(m.zone_id)
	if inst == null:
		return
	inst.reward_gold += 8 + m.depth * 4
	inst.reward_xp += 10 + m.depth * 5
	var fl: int = _floor_of_zone(inst, m.zone_id)
	if fl == inst.floor_count and m.is_boss and not inst.completed:
		complete_rift(world, inst)


func complete_rift(world: MMOServerWorld, inst: RiftInstance) -> void:
	if inst.finished_ended:
		return
	inst.completed = true
	inst.finished_ended = true
	var rcfg: Dictionary = world.data.mmo_balance.get("rifts", {})
	var bonus_g: int = inst.floor_count * int(rcfg.get("completion_bonus_gold_per_floor", 35))
	var bonus_xp: int = inst.floor_count * int(rcfg.get("completion_bonus_xp_per_floor", 45))

	for pid_v in world.players.keys():
		var ps: MMOPlayerState = world.players[int(pid_v)]
		if ps.rift_instance_id == inst.instance_id:
			ps.gold += bonus_g
			world.quest_sys.grant_xp(world, ps, bonus_xp)
			world.quest_sys.advance_quests(world, ps, "__rift_clear__")
			_eject_player_to_hub(world, ps)
			world.emit_event({
				"type": "rift_ended",
				"peer_id": ps.peer_id,
				"zone_id": "all",
				"victory": true,
				"seed": inst.seed,
				"floors_cleared": inst.floor_count,
				"revives_used": inst.revives_used,
				"reward_gold": inst.reward_gold + bonus_g,
				"reward_xp": inst.reward_xp + bonus_xp,
			})
	destroy_instance(world, inst)


func on_player_died(world: MMOServerWorld, ps: MMOPlayerState) -> bool:
	var inst: RiftInstance = get_instance_for_zone(ps.zone_id)
	if inst == null:
		return false
	inst.revives_left -= 1
	inst.revives_used += 1
	if inst.revives_left >= 0:
		world.emit_event({"type": "chat", "zone_id": ps.zone_id, "sender": "RIFT", "text": "%s fell! %d Rift revives remaining." % [ps.player_name, inst.revives_left]})
		return true

	# Out of revives: eject all party players back to hub with partial rewards
	inst.finished_ended = true
	var rcfg: Dictionary = world.data.mmo_balance.get("rifts", {})
	var part_pct: float = float(rcfg.get("partial_reward_pct", 0.5))
	var part_g: int = maxi(10, int(round(float(inst.reward_gold) * part_pct)))
	var part_xp: int = maxi(15, int(round(float(inst.reward_xp) * part_pct)))
	for pid_v in world.players.keys():
		var member: MMOPlayerState = world.players[int(pid_v)]
		if member.rift_instance_id == inst.instance_id:
			member.gold += part_g
			world.quest_sys.grant_xp(world, member, part_xp)
			member.alive = true
			member.hp = member.max_hp
			member.mana = member.max_mana
			member.statuses.clear()
			_eject_player_to_hub(world, member)
			world.emit_event({
				"type": "rift_ended",
				"peer_id": member.peer_id,
				"zone_id": "all",
				"victory": false,
				"seed": inst.seed,
				"floors_cleared": inst.max_floor_reached,
				"revives_used": inst.revives_used,
				"reward_gold": part_g,
				"reward_xp": part_xp,
			})
	destroy_instance(world, inst)
	return true


func respawn_player_in_rift(_world: MMOServerWorld, ps: MMOPlayerState) -> bool:
	var inst: RiftInstance = get_instance_for_zone(ps.zone_id)
	if inst == null or inst.finished_ended:
		return false
	var fl: int = _floor_of_zone(inst, ps.zone_id)
	ps.pos = inst.floor_spawns.get(fl, ps.pos)
	ps.alive = true
	ps.hp = ps.max_hp
	ps.mana = ps.max_mana
	ps.statuses.clear()
	return true


func cleanup_empty_instances(world: MMOServerWorld) -> void:
	var to_destroy: Array[RiftInstance] = []
	for inst_v in instances.values():
		var inst: RiftInstance = inst_v
		var has_player := false
		for pid_v in world.players.keys():
			var ps: MMOPlayerState = world.players[int(pid_v)]
			if inst.floor_zones.values().has(ps.zone_id) or ps.rift_instance_id == inst.instance_id:
				has_player = true
				break
		if not has_player:
			to_destroy.append(inst)
	for inst in to_destroy:
		destroy_instance(world, inst)


func destroy_instance(world: MMOServerWorld, inst: RiftInstance) -> void:
	for zid_v in inst.floor_zones.values():
		var zid: String = str(zid_v)
		zone_to_instance.erase(zid)
		world.zones.erase(zid)
		world.monsters.erase(zid)
		for i in range(world.projectiles.size() - 1, -1, -1):
			if world.projectiles[i].zone_id == zid:
				world.projectiles.remove_at(i)
		for i in range(world.telegraphs.size() - 1, -1, -1):
			if world.telegraphs[i].zone_id == zid:
				world.telegraphs.remove_at(i)
		for i in range(world.loot_bags.size() - 1, -1, -1):
			if world.loot_bags[i].zone_id == zid:
				world.loot_bags.remove_at(i)
	for pid_v in world.players.keys():
		var ps: MMOPlayerState = world.players[int(pid_v)]
		if ps.rift_instance_id == inst.instance_id:
			ps.rift_instance_id = ""
	instances.erase(inst.instance_id)


func _eject_player_to_hub(world: MMOServerWorld, ps: MMOPlayerState) -> void:
	var hub_def: Dictionary = world.zones["emberwatch_hub"]["def"]
	var sp: Array = hub_def.get("spawn_tile", [18, 15])
	ps.rift_instance_id = ""
	ps.zone_id = "emberwatch_hub"
	ps.pos = Vector2((float(sp[0]) + 0.5) * TILE_PX, (float(sp[1]) + 0.5) * TILE_PX)
	ps.cast_timer = 0.0
	world.emit_event({"type": "zone_changed", "peer_id": ps.peer_id, "zone_id": "emberwatch_hub"})


func _floor_of_zone(inst: RiftInstance, zid: String) -> int:
	for fl_v in inst.floor_zones.keys():
		if str(inst.floor_zones[fl_v]) == zid:
			return int(fl_v)
	return 1


func _generate_floor_zone(world: MMOServerWorld, inst: RiftInstance, floor_idx: int) -> void:
	var ws_tmp := WorldState.new()
	ws_tmp.run_seed = inst.seed
	ws_tmp.rng.reseed(inst.seed)
	var p := Player.new()
	ws_tmp.player = p
	DungeonGenerator.generate_floor(ws_tmp, world.data, floor_idx)

	var fm: FloorMap = ws_tmp.floor_map
	var zid := "%s_f%d" % [inst.instance_id, floor_idx]
	var w: int = fm.width
	var h: int = fm.height
	var grid := PackedInt32Array()
	grid.resize(w * h)
	for y in range(h):
		for x in range(w):
			var t: int = fm.get_tile(Vector2i(x, y))
			var mk: int = MMOZoneBuilder.TileKind.WALL
			match t:
				TileTypes.Kind.FLOOR, TileTypes.Kind.DOOR_OPEN, TileTypes.Kind.TRAP:
					mk = MMOZoneBuilder.TileKind.FLOOR
				TileTypes.Kind.DOOR_CLOSED:
					mk = MMOZoneBuilder.TileKind.ROAD
				TileTypes.Kind.STAIRS_DOWN:
					mk = MMOZoneBuilder.TileKind.PORTAL
				TileTypes.Kind.SHRINE:
					mk = MMOZoneBuilder.TileKind.BRAZIER
				TileTypes.Kind.CHEST:
					mk = MMOZoneBuilder.TileKind.CHEST
				_:
					mk = MMOZoneBuilder.TileKind.WALL
			grid[y * w + x] = mk

	var floor_style := "crypt" if floor_idx <= 4 else ("fungal" if floor_idx <= 7 else "obsidian")
	var wall_style := "ruin" if floor_idx <= 4 else ("moss" if floor_idx <= 7 else "obsidian")
	var ambient := "#7a7672" if floor_idx <= 4 else ("#627368" if floor_idx <= 7 else "#5a4f5c")
	var zdef: Dictionary = {
		"id": zid,
		"name": "Shattered Rift — Floor %d/%d" % [floor_idx, inst.floor_count],
		"subtitle": "Seed %d (Depth %d)" % [inst.seed, floor_idx],
		"safe_zone": false,
		"floor_style": floor_style,
		"wall_style": wall_style,
		"ambient": ambient,
		"portals": [{
			"pos": [fm.stairs_pos.x, fm.stairs_pos.y],
			"target_zone": "__rift_next__",
			"target_pos": [fm.stairs_pos.x, fm.stairs_pos.y],
			"label": "Complete Rift" if floor_idx == inst.floor_count else ("Descend to Floor %d" % (floor_idx + 1)),
			"type": "rift_next",
		}],
		"npcs": [],
	}
	world.zones[zid] = {"id": zid, "def": zdef, "width": w, "height": h, "grid": grid}

	var rcfg: Dictionary = world.data.mmo_balance.get("rifts", {})
	var rift_hp_mult: float = 1.0 + float(rcfg.get("rift_hp_per_floor", 0.0)) * float(maxi(0, floor_idx - 1))
	var rift_dmg_mult: float = 1.0 + float(rcfg.get("rift_dmg_per_floor", 0.0)) * float(maxi(0, floor_idx - 1))
	var boss_dmg_mult: float = float(rcfg.get("rift_boss_dmg_mult", 1.0))

	var zone_mobs: Array[MMOMonsterState] = []
	var boss_id: int = 0
	var has_boss := false
	for cm in ws_tmp.monsters:
		var m_world_pos := Vector2((float(cm.pos.x) + 0.5) * TILE_PX, (float(cm.pos.y) + 0.5) * TILE_PX)
		var m_is_boss := str(cm.ai_behaviour) == "boss" or str(cm.def_id).ends_with("_boss")
		var m_state := world.monster_sys.create_mob(world, zid, cm.def_id, m_world_pos, floor_idx, cm.is_elite, m_is_boss)
		if m_state != null:
			# Override with exact deterministic HP/dmg from generator's depth scaling + rift tunables
			m_state.max_hp = maxi(m_state.max_hp, int(round(float(cm.get_max_hp()) * rift_hp_mult)))
			m_state.hp = m_state.max_hp
			var total_dmg_m: float = rift_dmg_mult * (boss_dmg_mult if m_is_boss else 1.0)
			m_state.dmg_min = maxi(2, int(round(float(m_state.dmg_min) * total_dmg_m)))
			m_state.dmg_max = maxi(m_state.dmg_min, int(round(float(m_state.dmg_max) * total_dmg_m)))
			if m_is_boss:
				has_boss = true
				boss_id = m_state.id
			zone_mobs.append(m_state)

	if floor_idx == inst.floor_count and not has_boss:
		var final_boss_def := "ashen_archon_boss" if inst.floor_count >= 7 else "rot_warden_boss"
		var bpos := Vector2((float(fm.stairs_pos.x) + 0.5) * TILE_PX, (float(fm.stairs_pos.y) + 0.5) * TILE_PX)
		var b_state := world.monster_sys.create_mob(world, zid, final_boss_def, bpos, floor_idx, false, true)
		if b_state != null:
			b_state.max_hp = maxi(b_state.max_hp, int(round(float(b_state.max_hp) * rift_hp_mult)))
			b_state.hp = b_state.max_hp
			b_state.dmg_min = maxi(2, int(round(float(b_state.dmg_min) * rift_dmg_mult * boss_dmg_mult)))
			b_state.dmg_max = maxi(b_state.dmg_min, int(round(float(b_state.dmg_max) * rift_dmg_mult * boss_dmg_mult)))
			zone_mobs.append(b_state)
			boss_id = b_state.id

	world.monsters[zid] = zone_mobs

	# Ground loot generated deterministically by DungeonGenerator on this floor
	var item_coords: Array = fm.item_piles.keys()
	item_coords.sort()
	for coord_v in item_coords:
		var coord_s: String = str(coord_v)
		var parts: PackedStringArray = coord_s.split(",")
		if parts.size() < 2:
			continue
		var cx: int = int(parts[0])
		var cy: int = int(parts[1])
		var list: Array = fm.item_piles[coord_s]
		for it_v in list:
			var it: ItemInstance = it_v
			var bag := MMOLootBagState.new()
			bag.id = world.alloc_id()
			bag.zone_id = zid
			bag.pos = Vector2((float(cx) + 0.5) * TILE_PX, (float(cy) + 0.5) * TILE_PX)
			bag.gold = 12 + floor_idx * 4
			bag.item_dict = it.to_dict()
			bag.has_item = true
			bag.ttl = 600.0
			world.loot_bags.append(bag)

	inst.floor_zones[floor_idx] = zid
	inst.floor_spawns[floor_idx] = Vector2((float(fm.start_pos.x) + 0.5) * TILE_PX, (float(fm.start_pos.y) + 0.5) * TILE_PX)
	inst.floor_boss_id[floor_idx] = boss_id
	zone_to_instance[zid] = inst.instance_id
