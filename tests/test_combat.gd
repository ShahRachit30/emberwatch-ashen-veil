extends RefCounted

## Tests data tables, StatBlock, StatusEffect, CombatResolver, and turn determinism.


func run(data: GameData, t: TestContext) -> void:
	_test_data_counts(data, t)
	_test_stat_block_and_statuses(t)
	_test_combat_math(data, t)
	_test_determinism_and_replay(data, t)


func _test_data_counts(data: GameData, t: TestContext) -> void:
	print("[Combat] Testing data counts...")
	t.check(data.monsters_list.size() >= 20, "Need >=20 monsters, got %d" % data.monsters_list.size())
	t.check(data.items_list.size() >= 80, "Need >=80 items, got %d" % data.items_list.size())
	t.check(data.affixes_list.size() >= 60, "Need >=60 affixes, got %d" % data.affixes_list.size())
	t.check(data.perks_list.size() >= 25, "Need >=25 perks, got %d" % data.perks_list.size())
	t.check(data.classes_list.size() >= 4, "Need >=4 classes, got %d" % data.classes_list.size())


func _test_stat_block_and_statuses(t: TestContext) -> void:
	print("[Combat] Testing StatBlock & StatusEffect...")
	var sb := StatBlock.new({"max_hp": 40, "armour": 10, "speed": 100})
	sb.set_layer("eq", {"armour": 8, "power": 12})
	sb.set_layer("perk", {"max_hp": 10})
	t.check(int(sb.get_stat("max_hp")) == 50, "StatBlock max_hp should be 50")
	t.check(int(sb.get_stat("armour")) == 18, "StatBlock armour should be 18")

	var a := Actor.new()
	a.stats.set_base({"max_hp": 40, "tenacity": 0})
	a.apply_status("poison", 3, 2)
	a.apply_status("poison", 2, 3)
	t.check(a.statuses.size() == 1 and a.statuses[0].potency == 5, "Poison must stack potency (expected 5)")
	a.apply_status("bleed", 3, 2)
	a.apply_status("bleed", 2, 2)
	t.check(a.statuses[1].duration == 5, "Bleed must stack duration (expected 5)")
	a.apply_status("burn", 3, 4)
	a.apply_status("burn", 4, 3)
	t.check(a.statuses[2].duration == 4 and a.statuses[2].potency == 4, "Burn must refresh without stacking potency")


func _test_combat_math(data: GameData, t: TestContext) -> void:
	print("[Combat] Testing CombatResolver & Preview...")
	var att := Actor.new()
	att.stats.set_base({"power": 0, "accuracy": -200, "crit_chance": 0})
	var def := Actor.new()
	def.hp = 50
	def.stats.set_base({"max_hp": 50, "evasion": 50, "armour": 100})
	var pv_low := CombatResolver.preview_attack(att, def, Vector2i(10, 10), data.balance)
	t.check(int(pv_low["hit_chance"]) == 5, "Hit chance must clamp to min 5%%")

	att.stats.set_base({"power": 100, "accuracy": 200, "crit_chance": 0})
	var pv_hi := CombatResolver.preview_attack(att, def, Vector2i(10, 10), data.balance)
	t.check(int(pv_hi["hit_chance"]) == 95, "Hit chance must clamp to max 95%%")
	t.check(int(pv_hi["min_dmg"]) == 10 and int(pv_hi["max_dmg"]) == 10, "Mitigated damage must be 10, got %s" % str(pv_hi))


func _test_determinism_and_replay(data: GameData, t: TestContext) -> void:
	print("[Combat] Testing Determinism & Replay...")
	var ws1 := TurnManager.new_run(424242, "warden", data, false)
	var ws2 := TurnManager.new_run(424242, "warden", data, false)
	t.check(ws1.compute_state_hash() == ws2.compute_state_hash(), "Same seed must produce identical initial WorldState hash")

	var cmds := [
		GameCommands.wait(),
		GameCommands.move_step(Vector2i(1, 0)),
		GameCommands.move_step(Vector2i(0, 1)),
		GameCommands.wait(),
		GameCommands.move_step(Vector2i(-1, 0)),
	]
	for c in cmds:
		TurnManager.submit(ws1, c, data)
	for c in cmds:
		TurnManager.submit(ws2, c, data)
	t.check(ws1.compute_state_hash() == ws2.compute_state_hash(), "Replaying identical commands must produce matching hashes")
