class_name LootSystem
extends RefCounted

## Handles ground loot drops, world interaction (pickup/portal/NPC), and backpack mutations.


func drop_loot_bag(world: MMOServerWorld, zid: String, pos: Vector2, gold_gain: int, depth: int, is_elite: bool, is_boss: bool) -> void:
	var dropped_item: Dictionary = {}
	if is_boss or world.rng.randf() < (0.35 + (0.45 if is_elite else 0.0)):
		var ws_tmp := WorldState.new()
		ws_tmp.next_uid = world.next_entity_id
		var it := LootGenerator.roll_loot(world.rng, ws_tmp, world.data, depth, is_elite or is_boss, 1 if is_boss else 0)
		world.next_entity_id = ws_tmp.next_uid + 1
		if it != null:
			dropped_item = it.to_dict()

	var bag := MMOLootBagState.new()
	bag.id = world.alloc_id()
	bag.zone_id = zid
	bag.pos = pos
	bag.gold = gold_gain
	bag.item_dict = dropped_item
	bag.has_item = not dropped_item.is_empty()
	bag.ttl = 90.0
	world.loot_bags.append(bag)


func step_loot_bags(world: MMOServerWorld, delta: float) -> void:
	for i in range(world.loot_bags.size() - 1, -1, -1):
		var bag: MMOLootBagState = world.loot_bags[i]
		bag.ttl -= delta
		if bag.ttl <= 0.0:
			world.loot_bags.remove_at(i)


func handle_interact(world: MMOServerWorld, ps: MMOPlayerState) -> void:
	var zid: String = ps.zone_id
	var pos: Vector2 = ps.pos
	var core: Player = ps.core

	for i in range(world.loot_bags.size() - 1, -1, -1):
		var bag: MMOLootBagState = world.loot_bags[i]
		if bag.zone_id == zid and (bag.pos - pos).length() <= 32.0:
			var parts: Array[String] = []
			if bag.gold > 0:
				ps.gold += bag.gold
				parts.append("+%d Gold" % bag.gold)
				bag.gold = 0
			var item_blocked: bool = false
			if not bag.item_dict.is_empty():
				var it := ItemInstance.from_dict(bag.item_dict)
				var placed: bool = false
				if it.category == "consumable":
					for qi in range(4):
						if core.quick_slots[qi] == null:
							core.quick_slots[qi] = it
							placed = true
							break
					if not placed:
						placed = core.inventory.add_auto(it)
				else:
					placed = core.inventory.add_auto(it)
				if placed:
					bag.item_dict = {}
					bag.has_item = false
					parts.append(it.get_display_name())
				else:
					item_blocked = true
					world.emit_event({"type": "chat", "zone_id": zid, "peer_id": ps.peer_id, "sender": "LOOT", "text": "Bag full for %s!" % it.get_display_name()})
			if not parts.is_empty():
				var msg: String = " & ".join(parts)
				world.emit_event({"type": "combat_text", "zone_id": zid, "pos": pos, "text": msg, "kind": "loot"})
				world.emit_event({"type": "chat", "zone_id": zid, "peer_id": ps.peer_id, "sender": "LOOT", "text": "Looted %s." % msg})
			if not bag.has_item and bag.gold <= 0:
				world.loot_bags.remove_at(i)
				return
			if not item_blocked or not parts.is_empty():
				return

	var zdef: Dictionary = world.zones[zid]["def"]
	var tp_px: float = MMOServerWorld.TILE_PX
	for pt_v in zdef.get("portals", []):
		var pt: Dictionary = pt_v
		var pp: Array = pt["pos"]
		var p_world := Vector2((float(pp[0]) + 0.5) * tp_px, (float(pp[1]) + 0.5) * tp_px)
		if (p_world - pos).length() <= 34.0:
			var tz: String = str(pt["target_zone"])
			if tz == "__rift_portal__":
				world.emit_event({"type": "open_rift", "peer_id": ps.peer_id, "daily_seed": RiftManager.get_daily_rift_seed()})
				return
			if tz == "__rift_next__":
				world.rift_mgr.handle_rift_portal_interact(world, ps)
				return
			var tp: Array = pt["target_pos"]
			ps.zone_id = tz
			ps.pos = Vector2((float(tp[0]) + 0.5) * tp_px, (float(tp[1]) + 0.5) * tp_px)
			ps.cast_timer = 0.0
			world.emit_event({"type": "zone_changed", "peer_id": ps.peer_id, "zone_id": tz})
			return

	for npc_v in zdef.get("npcs", []):
		var npc: Dictionary = npc_v
		var np: Array = npc["pos"]
		var n_world := Vector2((float(np[0]) + 0.5) * tp_px, (float(np[1]) + 0.5) * tp_px)
		if (n_world - pos).length() <= 42.0:
			world.emit_event({"type": "open_npc", "peer_id": ps.peer_id, "role": npc["role"], "name": npc["name"]})
			return


func handle_inventory_action(world: MMOServerWorld, peer_id: int, act: Variant, check_rate: bool = false) -> bool:
	if check_rate and not world.guard.consume_rate(peer_id, "inventory", world.world_time):
		return false
	if not world.players.has(peer_id):
		if check_rate:
			world.guard.record_violation(peer_id)
		return false
	var ps: MMOPlayerState = world.players[peer_id]
	var core: Player = ps.core
	var vres: Dictionary = ServerGuard.validate_inventory_action(act, core)
	if not bool(vres.get("ok", false)):
		if check_rate:
			world.guard.record_violation(peer_id)
		return false

	var kind: String = str(vres["kind"])
	match kind:
		"equip":
			var uid: int = int(vres["uid"])
			var req_slot: String = str(vres["slot"])
			var it: ItemInstance = core.inventory.items_by_uid[uid]
			var orig_pos: Vector2i = it.bag_pos
			var orig_rot: int = it.rotation
			core.inventory.remove_item(uid)
			var prev: ItemInstance = core.equip_item(it, req_slot)
			if prev != null and not core.inventory.add_auto(prev):
				var target_key: String = req_slot
				if target_key.is_empty():
					target_key = "trinket_1" if it.slot == "trinket" else it.slot
				core.equipment[target_key] = prev
				core.inventory.place_item(it, orig_pos, orig_rot)
				StatusSystem.recompute_player_derived(ps)
				return false
		"unequip":
			var slot: String = str(vres["slot"])
			var prev: ItemInstance = core.equipment.get(slot, null)
			if prev == null or not core.inventory.add_auto(prev):
				return false
			core.equipment[slot] = null
		"rotate":
			if not core.inventory.rotate_item(int(vres["uid"])):
				return false
		"move":
			var it: ItemInstance = core.inventory.items_by_uid[int(vres["uid"])]
			if not core.inventory.place_item(it, Vector2i(int(vres["x"]), int(vres["y"])), int(vres["rot"])):
				return false
		"auto_pack":
			core.inventory.auto_arrange()
		"use":
			var uid: int = int(vres["uid"])
			var it: ItemInstance = core.inventory.remove_item(uid)
			var amt: int = maxi(20, int(it.use_effect.get("amount", 25)))
			ps.hp = mini(ps.max_hp, ps.hp + amt)
			world.emit_event({"type": "combat_text", "zone_id": ps.zone_id, "pos": ps.pos, "text": "+%d HP" % amt, "kind": "heal"})
	StatusSystem.recompute_player_derived(ps)
	return true
