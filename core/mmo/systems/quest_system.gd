class_name QuestSystem
extends RefCounted

## Handles XP progression, level-ups, and kill-objective quest tracking.


func grant_xp(world: MMOServerWorld, ps: MMOPlayerState, amount: int) -> void:
	var core: Player = ps.core
	var pcfg: Dictionary = world.data.mmo_balance.get("player", {})
	var max_lvl: int = int(pcfg.get("max_level", 20))
	var talent_interval: int = maxi(1, int(pcfg.get("talent_interval_levels", 2)))
	if core.level >= max_lvl:
		return
	core.xp += amount
	world.emit_event({"type": "combat_text", "zone_id": ps.zone_id, "pos": ps.pos + Vector2(0, -14), "text": "+%d XP" % amount, "kind": "xp"})
	while core.xp >= core.xp_to_next and core.level < max_lvl:
		core.xp -= core.xp_to_next
		core.level += 1
		ps.level = core.level
		core.xp_to_next = int(round(35.0 * pow(float(core.level), 1.5)))
		if core.level % talent_interval == 0:
			ps.unspent_talents += 1
		StatusSystem.recompute_player_derived(ps)
		ps.hp = ps.max_hp
		ps.mana = ps.max_mana
		world.emit_event({"type": "level_up", "peer_id": ps.peer_id, "level": core.level, "zone_id": ps.zone_id, "pos": ps.pos})
		world.emit_event({"type": "chat", "zone_id": "all", "sender": "SYSTEM", "text": "%s reached Level %d!" % [ps.player_name, core.level]})
	if core.level >= max_lvl:
		core.xp = 0


func advance_quests(world: MMOServerWorld, ps: MMOPlayerState, def_id: String) -> void:
	var qs: Dictionary = ps.quests
	for qid_v in qs.keys():
		var qid: String = str(qid_v)
		var st: Dictionary = qs[qid]
		if str(st.get("status", "")) != "active":
			continue
		var qdef: Dictionary = world.data.quests.get(qid, {})
		var targets: Array = qdef.get("target_ids", [])
		if targets.has(def_id):
			var req: int = int(qdef.get("required_count", 1))
			st["count"] = mini(req, int(st.get("count", 0)) + 1)
			if int(st["count"]) >= req:
				st["status"] = "ready"
				world.emit_event({"type": "chat", "zone_id": ps.zone_id, "peer_id": ps.peer_id, "sender": "QUEST", "text": "Quest complete: %s! Return to Marshal Vance." % str(qdef.get("title", qid))})
