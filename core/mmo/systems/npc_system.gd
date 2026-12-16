class_name NpcSystem
extends RefCounted

## Handles Marshal Vance quests, Blacksmith upgrades/sales, and Class Trainer switching.


func handle_npc_action(world: MMOServerWorld, peer_id: int, act: Variant, enforce_distance: bool = true, check_rate: bool = false) -> bool:
	if check_rate and not world.guard.consume_rate(peer_id, "npc", world.world_time):
		return false
	if not world.players.has(peer_id):
		if check_rate:
			world.guard.record_violation(peer_id)
		return false
	var ps: MMOPlayerState = world.players[peer_id]
	var core: Player = ps.core
	var npc_range: float = float(world.data.mmo_balance.get("server", {}).get("npc_interact_range_px", 72.0))
	if enforce_distance:
		var vres: Dictionary = ServerGuard.validate_npc_action(act, ps, world.zones, world.data, npc_range)
		if not bool(vres.get("ok", false)):
			if check_rate:
				world.guard.record_violation(peer_id)
			return false
	elif not (act is Dictionary):
		return false

	var d: Dictionary = act
	var kind: String = str(d.get("kind", ""))
	var combat_cfg: Dictionary = world.data.mmo_balance.get("combat", {})
	var pot_cost: int = int(combat_cfg.get("potion_cost", 25))
	var max_upg: int = int(combat_cfg.get("max_gear_upgrade", 5))
	var base_upg_cost: int = int(combat_cfg.get("gear_upgrade_base_cost", 40))

	match kind:
		"accept_quest":
			var qid: String = str(d.get("quest_id", ""))
			if not world.data.quests.has(qid):
				return false
			if not ps.quests.has(qid):
				ps.quests[qid] = {"status": "active", "count": 0}
			elif str(ps.quests[qid]["status"]) == "available":
				ps.quests[qid]["status"] = "active"
		"turnin_quest":
			var qid: String = str(d.get("quest_id", ""))
			if not ps.quests.has(qid) or str(ps.quests[qid]["status"]) != "ready":
				return false
			var qdef: Dictionary = world.data.quests[qid]
			ps.quests[qid]["status"] = "completed"
			ps.gold += int(qdef.get("reward_gold", 50))
			world.quest_sys.grant_xp(world, ps, int(qdef.get("reward_xp", 80)))
			var rew_id: String = str(qdef.get("reward_item", ""))
			if not rew_id.is_empty():
				var it := LootGenerator.create_item_by_id(world.alloc_id(), rew_id, world.data, "rare", true)
				if it != null:
					core.inventory.add_auto(it)
			for q_entry_v in world.data.quests_list:
				var q_entry: Dictionary = q_entry_v
				var nid: String = str(q_entry["id"])
				if not ps.quests.has(nid):
					ps.quests[nid] = {"status": "available", "count": 0}
					break
		"buy_potion":
			if ps.gold < pot_cost:
				return false
			var pot := LootGenerator.create_item_by_id(world.alloc_id(), "small_healing_vial", world.data, "common", true)
			var placed := false
			for qi in range(4):
				if core.quick_slots[qi] == null:
					core.quick_slots[qi] = pot
					placed = true
					break
			if not placed:
				placed = core.inventory.add_auto(pot)
			if not placed:
				return false
			ps.gold -= pot_cost
		"upgrade_weapon":
			var cost: int = (ps.weapon_upgrade + 1) * base_upg_cost
			if ps.gold < cost or ps.weapon_upgrade >= max_upg:
				return false
			ps.gold -= cost
			ps.weapon_upgrade += 1
		"upgrade_armour":
			var cost: int = (ps.armour_upgrade + 1) * base_upg_cost
			if ps.gold < cost or ps.armour_upgrade >= max_upg:
				return false
			ps.gold -= cost
			ps.armour_upgrade += 1
		"sell_bag":
			var sold: int = 0
			var uids: Array = core.inventory.items_by_uid.keys()
			for uid in uids:
				var it: ItemInstance = core.inventory.items_by_uid[uid]
				if it.category != "relic":
					core.inventory.remove_item(uid)
					sold += 15 if it.rarity == "common" else 30
			ps.gold += sold
		"switch_class":
			var cid: String = str(d.get("class_id", "warden"))
			if not world.data.classes.has(cid):
				return false
			ps.class_id = cid
			core.class_id = cid
			core.stats.set_base(world.data.classes[cid].get("stats", {}))
		"enter_rift":
			var req_seed: int = int(d.get("seed", 0))
			var req_floors: int = int(d.get("floors", 5))
			var is_daily: bool = bool(d.get("daily", false))
			world.rift_mgr.enter_rift(world, ps, req_seed, req_floors, is_daily)
		"leave_rift":
			if not ps.rift_instance_id.is_empty():
				var hub_def: Dictionary = world.zones["emberwatch_hub"]["def"]
				var sp: Array = hub_def.get("spawn_tile", [18, 15])
				ps.rift_instance_id = ""
				ps.zone_id = "emberwatch_hub"
				ps.pos = Vector2((float(sp[0]) + 0.5) * MMOServerWorld.TILE_PX, (float(sp[1]) + 0.5) * MMOServerWorld.TILE_PX)
				world.rift_mgr.cleanup_empty_instances(world)
				world.emit_event({"type": "zone_changed", "peer_id": ps.peer_id, "zone_id": "emberwatch_hub"})
		"join_party":
			var code: String = ServerGuard.sanitize_player_name(str(d.get("party_code", "")), peer_id, 12)
			ps.party_id = "party_" + code.to_lower()
			world.emit_event({"type": "chat", "zone_id": "all", "peer_id": ps.peer_id, "sender": "PARTY", "text": "Joined party '%s'." % code})
		"leave_party":
			ps.party_id = ""
			world.emit_event({"type": "chat", "zone_id": "all", "peer_id": ps.peer_id, "sender": "PARTY", "text": "Left party (playing solo)."})
		_:
			return false
	StatusSystem.recompute_player_derived(ps)
	return true
