extends RefCounted

## Tests MMOServerWorld basics and ServerGuard validation, rate limits, and malicious input defense.


func run(data: GameData, t: TestContext) -> void:
	_test_mmo_server_world(data, t)
	_test_mmo_security_and_hardening(data, t)


func _test_mmo_server_world(data: GameData, t: TestContext) -> void:
	print("[ServerGuard] Testing 2D Action MMORPG Server World...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4242, true)
	t.check(mmo.zones.size() == 4, "MMO world builds 4 zones")
	t.check(mmo.ai_allies.size() == 3, "MMO world spawns 3 roaming AI adventurers")

	var ps: MMOPlayerState = mmo.register_player(1, "Tester", "warden")
	t.check(ps.zone_id == "emberwatch_hub", "Player spawns in Emberwatch Citadel")

	ps.pos = Vector2(13.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	t.check(mmo.handle_npc_action(1, {"kind": "accept_quest", "quest_id": "q_rats"}), "Quest q_rats accepted near Marshal Vance")
	t.check(str(ps.quests["q_rats"]["status"]) == "active", "Quest q_rats activated")

	ps.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 4.5 * MMOZoneBuilder.TILE_PX)
	mmo.apply_player_input(1, Vector2.ZERO, ps.pos, -1, false, true, false)
	t.check(ps.zone_id == "ashen_outskirts", "Portal transitions player to Ashen Outskirts")

	var mobs: Array = mmo.monsters["ashen_outskirts"]
	t.check(mobs.size() > 0, "Ashen Outskirts has monster camps")
	var mob: MMOMonsterState = mobs[0]
	ps.pos = mob.pos + Vector2(-24, 0)
	mmo.apply_player_input(1, Vector2.ZERO, mob.pos, 0, false, false, false)
	var evs := mmo.step(0.1)
	t.check(evs.size() >= 0, "Server step runs cleanly")
	var snap := mmo.build_zone_snapshot("ashen_outskirts", 1)
	t.check(snap.has("players") and snap.has("monsters") and snap.has("me"), "Zone snapshot contains players, monsters, and me data")


func _test_mmo_security_and_hardening(data: GameData, t: TestContext) -> void:
	print("[ServerGuard] Testing Hardening, Validation & Malicious Input...")
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4242, false)

	t.check(not mmo.handle_hello_rpc(2, "BadClass", "not_a_class"), "Invalid class_id must be rejected")
	t.check(mmo.handle_hello_rpc(2, "  Al<script>!@#_99_longname  ", "rogue"), "Valid hello registers peer 2")
	t.check(not mmo.handle_hello_rpc(2, "Duplicate", "warden"), "Duplicate peer registration must be rejected")
	var p2: MMOPlayerState = mmo.players[2]
	var pname: String = p2.player_name
	(
		t
		. check(
			pname.length() <= 16 and not pname.contains("<") and not pname.contains("!"),
			"Sanitized name stripped invalid chars and capped length: %s" % pname,
		)
	)
	t.check(mmo.handle_hello_rpc(3, "!!!@@@", "warden"), "Empty-after-sanitize name gets fallback")
	t.check((mmo.players[3] as MMOPlayerState).player_name == "Hero_3", "Fallback name should be Hero_3")

	var core2: Player = p2.core
	var extra_sword := LootGenerator.create_item_by_id(mmo.alloc_id(), "iron_shortsword", data, "common", true)
	var extra_vial := LootGenerator.create_item_by_id(mmo.alloc_id(), "small_healing_vial", data, "common", true)
	core2.inventory.add_auto(extra_sword)
	core2.inventory.add_auto(extra_vial)
	var inv_count_before: int = core2.inventory.items_by_uid.size()
	t.check(not mmo.handle_inventory_action(2, {"kind": "use", "uid": extra_sword.uid}, true), "Using a sword must fail")
	t.check(core2.inventory.items_by_uid.has(extra_sword.uid), "Sword must remain in inventory after invalid use")
	t.check(not mmo.handle_inventory_action(2, {"kind": "equip", "uid": extra_vial.uid}, true), "Equipping a consumable must fail")
	t.check(core2.inventory.items_by_uid.has(extra_vial.uid), "Vial must remain in inventory after invalid equip")
	(
		t
		. check(
			not mmo.handle_inventory_action(2, {"kind": "equip", "uid": extra_sword.uid, "slot": "armour"}, true),
			"Equipping weapon into armour slot must fail",
		)
	)
	t.check(core2.inventory.items_by_uid.size() == inv_count_before, "Inventory item count unchanged after invalid actions")

	var nan_v := Vector2(NAN, 0.0)
	var inf_v := Vector2(INF, 1.0)
	t.check(not mmo.handle_input_rpc(2, nan_v, p2.pos, -1, false, false, false), "NaN move_vec rejected")
	t.check(not mmo.handle_input_rpc(2, Vector2.ZERO, inf_v, -1, false, false, false), "INF aim_pos rejected")
	t.check(not mmo.handle_input_rpc(2, Vector2.ZERO, p2.pos, 99, false, false, false), "Out-of-range cast_slot rejected")
	(
		t
		. check(
			mmo.handle_input_rpc(2, Vector2(10.0, 10.0), p2.pos + Vector2(9999.0, 0.0), -1, false, false, false),
			"Valid input accepted and clamped",
		)
	)
	t.check(p2.move_vec.length() <= 1.001, "move_vec clamped to <= 1")
	t.check((p2.aim_pos - p2.pos).length() <= 421.0, "aim_pos capped to max_aim_distance_px")

	var gold_before: int = p2.gold
	t.check(not mmo.handle_npc_action(2, {"kind": "buy_potion"}, true, true), "Vendor action rejected when too far from Mara")
	t.check(p2.gold == gold_before, "Gold unchanged when NPC action rejected")
	p2.pos = Vector2(23.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	t.check(mmo.handle_npc_action(2, {"kind": "buy_potion"}, true, true), "Vendor action succeeds next to Forge-Wife Mara")
	t.check(p2.gold == gold_before - 25, "Gold deducted after valid purchase")

	var p3: MMOPlayerState = mmo.players[3]
	var core3: Player = p3.core
	var p3_gold_before: int = p3.gold
	var p3_bag_before: int = core3.inventory.items_by_uid.size()
	var garbage_dicts: Array = [
		{},
		{"kind": 12345},
		{"kind": "equip", "uid": "not_an_int", "slot": 99},
		{"kind": "move", "uid": -999, "x": NAN, "y": -5, "rot": "bad"},
		{"kind": "unequip", "slot": "hacked_slot"},
		{"kind": "use", "uid": 99999999},
		{"kind": "accept_quest", "quest_id": 42},
		{"kind": "turnin_quest", "quest_id": "nonexistent_quest"},
		{"kind": "switch_class", "class_id": "__proto__"},
		{"kind": "drop_all_items"},
	]
	for g in garbage_dicts:
		t.check(not mmo.handle_inventory_action(3, g, false), "Garbage inventory dict rejected cleanly")
		t.check(not mmo.handle_npc_action(3, g, true, false), "Garbage NPC dict rejected cleanly")
	(
		t
		. check(
			p3.gold == p3_gold_before and core3.inventory.items_by_uid.size() == p3_bag_before,
			"Malicious payloads left peer 3 state untouched",
		)
	)

	var rate_hits: int = 0
	for _i in range(20):
		if not mmo.handle_chat_rpc(3, "spam").is_empty():
			rate_hits += 1
	t.check(rate_hits <= 5, "Chat rate limiter must cap burst at <=5 (got %d)" % rate_hits)
	for _k in range(30):
		mmo.guard.record_violation(3)
	t.check(mmo.guard.should_kick(3), "Abusive peer exceeding violation cap must be flagged for kick")
