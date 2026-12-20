extends RefCounted

## Tests Seeded Rifts, Party Sharing, Death Rule, 500-Seed Fuzz, Quests, Monsters, Talents & Sockets.


func run(data: GameData, t: TestContext) -> void:
	_test_rifts_and_fuzz500(data, t)
	_test_content_progression_and_sockets(data, t)


func _test_rifts_and_fuzz500(data: GameData, t: TestContext) -> void:
	print("[Rifts] Testing Seeded Rifts (Determinism, Parties, Death Rule, End-to-End) & 500-Seed Fuzz...")
	t.check(RiftManager.get_daily_rift_seed({"year": 2026, "month": 12, "day": 16}) == 20261216, "Daily UTC seed format YYYYMMDD")

	var r_sigs: Array[String] = []
	for _run in range(2):
		var w := MMOServerWorld.new()
		w.initialize(data, 4242, false)
		var p := w.register_player(1, "Delver", "warden")
		p.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 9.5 * MMOZoneBuilder.TILE_PX)
		t.check(
			w.handle_npc_action(1, {"kind": "enter_rift", "daily": false, "seed": 55123, "floors": 5}, true, false),
			"Player enters seeded Rift near obelisk"
		)
		var zid: String = p.zone_id
		var zdata: Dictionary = w.zones[zid]
		var mobs_sig: Array[String] = []
		for m_v in w.monsters[zid]:
			var m: MMOMonsterState = m_v
			mobs_sig.append("%s:%d,%d:%d" % [m.def_id, int(m.pos.x), int(m.pos.y), m.max_hp])
		var bags_sig: Array[String] = []
		for bag in w.loot_bags:
			if bag.zone_id == zid:
				bags_sig.append("%d,%d:%s" % [int(bag.pos.x), int(bag.pos.y), str(bag.item_dict.get("id", ""))])
		r_sigs.append(str(zdata["grid"]) + "|" + ",".join(mobs_sig) + "|" + ",".join(bags_sig))
	t.check(r_sigs[0] == r_sigs[1], "Same Rift seed generates identical floors, monster spawns, and loot drops")

	var wm := MMOServerWorld.new()
	wm.initialize(data, 4242, false)
	var pa := wm.register_player(1, "AllyA", "warden")
	var pb := wm.register_player(2, "AllyB", "rogue")
	var pc := wm.register_player(3, "SoloC", "arcanist")
	wm.handle_npc_action(1, {"kind": "join_party", "party_code": "SUN"}, false, false)
	wm.handle_npc_action(2, {"kind": "join_party", "party_code": "SUN"}, false, false)
	wm.handle_npc_action(1, {"kind": "enter_rift", "seed": 7001, "floors": 6}, false, false)
	wm.handle_npc_action(2, {"kind": "enter_rift", "seed": 7001, "floors": 6}, false, false)
	wm.handle_npc_action(3, {"kind": "enter_rift", "seed": 7001, "floors": 6}, false, false)
	t.check(pa.rift_instance_id == pb.rift_instance_id and not pa.rift_instance_id.is_empty(), "Party members share the same Rift instance")
	t.check(pc.rift_instance_id != pa.rift_instance_id, "Non-party player gets separate Rift instance")
	t.check(wm.rift_mgr.instances.size() == 2, "2 active Rift instances created")
	wm.unregister_player(3)
	t.check(wm.rift_mgr.instances.size() == 1, "Empty Rift instance automatically destroyed on disconnect")

	var gold_start: int = pa.gold
	wm.rift_mgr.instances[pa.rift_instance_id].reward_gold = 60
	for r_i in range(3):
		wm.combat_sys.kill_player(wm, pa, "Test Trap")
		t.check(not pa.alive and pa.zone_id.begins_with("rift_"), "Death #%d uses revive and keeps player in Rift" % (r_i + 1))
		wm.step(3.0)
		t.check(pa.alive and pa.zone_id.begins_with("rift_"), "Revived inside Rift floor")
	wm.combat_sys.kill_player(wm, pa, "Fatal Blow")
	t.check(pa.zone_id == "emberwatch_hub" and pb.zone_id == "emberwatch_hub", "Exhausting revives ejects party to hub")
	t.check(pa.gold >= gold_start + 30, "Ejected party keeps partial Rift rewards")
	t.check(wm.rift_mgr.instances.size() == 0, "Failed Rift instance destroyed after ejection")

	var we := MMOServerWorld.new()
	we.initialize(data, 4242, false)
	var pe := we.register_player(1, "Champion", "berserker")
	var start_g: int = pe.gold
	we.handle_npc_action(1, {"kind": "enter_rift", "seed": 8842, "floors": 5}, false, false)
	for fl in range(1, 5):
		var zdef_f: Dictionary = we.zones[pe.zone_id]["def"]
		var pt_arr: Array = zdef_f["portals"][0]["pos"]
		pe.pos = Vector2((float(pt_arr[0]) + 0.5) * MMOZoneBuilder.TILE_PX, (float(pt_arr[1]) + 0.5) * MMOZoneBuilder.TILE_PX)
		we.loot_sys.handle_interact(we, pe)
	var f5_mobs: Array = we.monsters[pe.zone_id]
	var boss_killed := false
	for m_v in f5_mobs:
		var m: MMOMonsterState = m_v
		if m.is_boss:
			m.hp = 1
			we.combat_sys.damage_monster(we, pe, m, 2.0, "", 0.0)
			if m.alive:
				we.monster_sys.kill_monster(we, m, pe.peer_id, pe.player_name)
			boss_killed = true
			break
	var evs_end: Array = we.step(0.05)
	var got_victory := false
	for ev_v in evs_end:
		var ev: Dictionary = ev_v
		if str(ev.get("type", "")) == "rift_ended" and bool(ev.get("victory", false)) and int(ev.get("seed", 0)) == 8842:
			got_victory = true
	t.check(
		boss_killed and pe.zone_id == "emberwatch_hub" and got_victory and pe.gold > start_g,
		"End-to-end 5-floor Rift run completes with boss kill, victory event & rewards"
	)

	var ws_fuzz := TurnManager.new_run(1, "warden", data, false)
	var fuzz_ok := 0
	for s in range(500):
		var d: int = (s % 10) + 1
		ws_fuzz.run_seed = 20000 + s
		ws_fuzz.rng.reseed(ws_fuzz.run_seed)
		if DungeonGenerator.generate_floor(ws_fuzz, data, d):
			fuzz_ok += 1
	t.check(fuzz_ok == 500, "All 500 Rift dungeon seeds validated cleanly (%d/500)" % fuzz_ok)


func _test_content_progression_and_sockets(data: GameData, t: TestContext) -> void:
	print("[Rifts] Testing Quests, 8 Monsters, Level 20 Cap, Talents, Sockets & Feel...")
	t.check(data.quests_list.size() >= 15, "Need >=15 quests (got %d)" % data.quests_list.size())
	t.check(data.monsters_list.size() >= 30, "Need >=30 monsters (+8 new) (got %d)" % data.monsters_list.size())

	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4242, false)
	var ps := mmo.register_player(1, "Vanguard", "warden")

	ps.pos = Vector2(13.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	t.check(mmo.handle_npc_action(1, {"kind": "accept_quest", "quest_id": "q_chain_ember_1"}, true, false), "Accept quest chain step 1")
	for _k in range(5):
		mmo.quest_sys.advance_quests(mmo, ps, "ash_bomber")
	t.check(str(ps.quests["q_chain_ember_1"]["status"]) == "ready", "Chain step 1 ready for turn-in")
	t.check(mmo.handle_npc_action(1, {"kind": "turnin_quest", "quest_id": "q_chain_ember_1"}, true, false), "Turn in chain step 1")
	t.check(ps.quests.has("q_chain_ember_2"), "Chain step 2 unlocked after turning in step 1")

	t.check(mmo.handle_npc_action(1, {"kind": "accept_quest", "quest_id": "q_bounty_hounds"}, true, false), "Accept repeatable bounty")
	for _k in range(8):
		mmo.quest_sys.advance_quests(mmo, ps, "blight_stalker")
	t.check(mmo.handle_npc_action(1, {"kind": "turnin_quest", "quest_id": "q_bounty_hounds"}, true, false), "Turn in repeatable bounty")
	t.check(
		str(ps.quests["q_bounty_hounds"]["status"]) == "available" and int(ps.quests["q_bounty_hounds"]["count"]) == 0,
		"Repeatable bounty resets cleanly"
	)

	mmo.quest_sys.grant_xp(mmo, ps, 500000)
	t.check(ps.core.level == 20, "Player level capped at 20 (got %d)" % ps.core.level)
	t.check(ps.unspent_talents == 10, "Earned 10 talent points across levels 2..20 (got %d)" % ps.unspent_talents)
	var pwr_before: float = ps.core.stats.get_stat("power", 0.0)
	t.check(mmo.handle_npc_action(1, {"kind": "choose_talent", "talent_id": "ember_blade"}, true, false), "Learn Ember Mastery talent")
	t.check(ps.unspent_talents == 9 and ps.core.stats.get_stat("power", 0.0) >= pwr_before + 8.0, "Talent boosted player power cleanly")

	ps.pos = Vector2(23.5 * MMOZoneBuilder.TILE_PX, 12.5 * MMOZoneBuilder.TILE_PX)
	ps.gold = 500
	var pwr_pre_gem: float = ps.core.stats.get_stat("power", 0.0)
	t.check(
		mmo.handle_npc_action(1, {"kind": "socket_gem", "slot": "weapon", "gem_id": "ruby_shard"}, true, false),
		"Socket Ruby Shard onto weapon #1"
	)
	t.check(
		mmo.handle_npc_action(1, {"kind": "socket_gem", "slot": "weapon", "gem_id": "ruby_shard"}, true, false),
		"Socket Ruby Shard onto weapon #2"
	)
	t.check(
		not mmo.handle_npc_action(1, {"kind": "socket_gem", "slot": "weapon", "gem_id": "ruby_shard"}, true, false),
		"3rd socket rejected by max_item_sockets=2"
	)
	t.check(ps.core.stats.get_stat("power", 0.0) >= pwr_pre_gem + 16.0, "Socketed gems grant +16 Power")
	var wpn: ItemInstance = ps.core.equipment["weapon"]
	var wpn_rt := ItemInstance.from_dict(wpn.to_dict())
	t.check(wpn_rt.sockets.size() == 2, "Item sockets survive to_dict/from_dict roundtrip")

	ps.invuln_timer = 0.35
	var hp_inv_before: int = ps.hp
	mmo.combat_sys.damage_player(mmo, ps, 50, "TestMob", "", 0.0)
	t.check(ps.hp == hp_inv_before, "Invulnerability window negates damage cleanly")
