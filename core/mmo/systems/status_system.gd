class_name StatusSystem
extends RefCounted

## Handles buff modifiers, status affliction application, and periodic DoT ticks.


static func recompute_player_derived(ps: MMOPlayerState) -> void:
	var core: Player = ps.core
	core.recompute_all_modifiers()
	var buff_mods: Dictionary = {}
	for b_val in ps.buffs.values():
		var b: Dictionary = b_val
		var m: Dictionary = b["mods"]
		for k in m.keys():
			buff_mods[k] = float(buff_mods.get(k, 0.0)) + float(m[k])
	core.stats.set_layer("mmo_buffs", buff_mods)
	ps.max_hp = maxi(40, core.get_max_hp() * 2 + 20)
	ps.hp = mini(ps.hp, ps.max_hp)


static func apply_status(statuses: Dictionary, sid: String, dur: float, pot: int) -> void:
	var existing: Dictionary = statuses.get(sid, {})
	statuses[sid] = {
		"dur": maxf(dur, float(existing.get("dur", 0.0))),
		"pot": pot,
		"tick": 1.0,
	}


static func has_status(statuses: Dictionary, sid: String) -> bool:
	return statuses.has(sid)


static func tick_player_statuses(ps: MMOPlayerState, delta: float, world: MMOServerWorld) -> void:
	for sid_v in ps.statuses.keys():
		var sid: String = str(sid_v)
		var entry: Dictionary = ps.statuses[sid]
		entry["dur"] = float(entry["dur"]) - delta
		if sid == "burn" or sid == "bleed" or sid == "poison":
			entry["tick"] = float(entry["tick"]) - delta
			if float(entry["tick"]) <= 0.0:
				entry["tick"] = 1.0
				var dmg: int = int(entry["pot"])
				ps.hp = maxi(0, ps.hp - dmg)
				world.emit_event({"type": "combat_text", "zone_id": ps.zone_id, "pos": ps.pos, "text": str(dmg), "kind": "dot"})
				if ps.hp <= 0:
					world.combat_sys.kill_player(world, ps, sid.capitalize())
					return
		if float(entry["dur"]) <= 0.0:
			ps.statuses.erase(sid)


static func tick_monster_statuses(m: MMOMonsterState, delta: float, world: MMOServerWorld) -> void:
	for sid_v in m.statuses.keys():
		var sid: String = str(sid_v)
		var entry: Dictionary = m.statuses[sid]
		entry["dur"] = float(entry["dur"]) - delta
		if sid == "burn" or sid == "bleed" or sid == "poison":
			entry["tick"] = float(entry["tick"]) - delta
			if float(entry["tick"]) <= 0.0:
				entry["tick"] = 1.0
				var dmg: int = int(entry["pot"])
				m.hp = maxi(0, m.hp - dmg)
				world.emit_event({"type": "combat_text", "zone_id": m.zone_id, "pos": m.pos, "text": str(dmg), "kind": "dot"})
				if m.hp <= 0:
					world.monster_sys.kill_monster(world, m, -1, "Affliction")
					return
		if float(entry["dur"]) <= 0.0:
			m.statuses.erase(sid)
