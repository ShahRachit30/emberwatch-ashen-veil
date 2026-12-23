extends RefCounted

## Tests Fix 7: CSV translation key coverage across GDScript tr() calls,
## accessibility palettes & UI scaling, and OnboardingManager state machine + persistence.


func _collect_gd_files(dir_path: String, out: Array[String]) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var name: String = da.get_next()
	while not name.is_empty():
		if not name.begins_with("."):
			var full: String = dir_path.path_join(name)
			if da.current_is_dir():
				_collect_gd_files(full, out)
			elif name.ends_with(".gd"):
				out.append(full)
		name = da.get_next()
	da.list_dir_end()


func run(data: GameData, t: TestContext) -> void:
	_test_translations_coverage(t)
	_test_accessibility_palettes_and_theme(t)
	_test_onboarding_state_and_persistence(data, t)


func _test_translations_coverage(t: TestContext) -> void:
	print("[Locale/Onboard] Checking assets/locale/translations.csv against all tr() calls...")
	var f := FileAccess.open("res://assets/locale/translations.csv", FileAccess.READ)
	t.check(f != null, "translations.csv exists and opens cleanly")
	if f == null:
		return
	var en_keys: Dictionary = {}
	var es_keys: Dictionary = {}
	var header := f.get_csv_line()
	t.check(header.size() >= 3 and header[0] == "keys" and header[1] == "en" and header[2] == "es", "CSV header has keys,en,es")
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() < 2 or row[0].strip_edges().is_empty() or row[0].begins_with("#"):
			continue
		var k: String = row[0].strip_edges()
		if not row[1].strip_edges().is_empty():
			en_keys[k] = true
		if row.size() >= 3 and not row[2].strip_edges().is_empty():
			es_keys[k] = true
	f.close()

	t.check(en_keys.size() >= 35, "English localization has at least 35 keys (got %d)" % en_keys.size())
	t.check(es_keys.size() == en_keys.size(), "Spanish translation covers all %d English keys (got %d)" % [en_keys.size(), es_keys.size()])

	var files: Array[String] = []
	for root_dir in ["res://scenes", "res://ui", "res://services", "res://core"]:
		_collect_gd_files(root_dir, files)

	var re := RegEx.new()
	re.compile('tr\\(\\s*"([A-Z0-9_]+)"\\s*\\)')
	var used_count: int = 0
	var missing: Array[String] = []
	for fp in files:
		var txt: String = FileAccess.get_file_as_string(fp)
		for m in re.search_all(txt):
			var key: String = m.get_string(1)
			used_count += 1
			if not en_keys.has(key) and not missing.has(key):
				missing.append(key)
	t.check(used_count > 0, 'Codebase actively uses tr("KEY") calls (%d found)' % used_count)
	t.check(missing.is_empty(), "Every tr() key in code exists in translations.csv English column (missing: %s)" % str(missing))

	for step_id in OnboardingManager.STEPS:
		t.check(en_keys.has(OnboardingManager.prompt_key_for_step(step_id, false)), "Keyboard prompt exists for step %s" % step_id)
		t.check(en_keys.has(OnboardingManager.prompt_key_for_step(step_id, true)), "Touch prompt exists for step %s" % step_id)


func _test_accessibility_palettes_and_theme(t: TestContext) -> void:
	print("[Locale/Onboard] Testing colour-blind palettes & scaled high-contrast themes...")
	for mode in AccessibilityPalette.PALETTES:
		var pal: Dictionary = AccessibilityPalette.for_mode(mode)
		t.check(pal.has("telegraph_enemy") and pal.has("telegraph_ally"), "Palette %s includes telegraph colours" % mode)
		t.check(
			not str(pal.get("boss_marker", "")).is_empty() and not str(pal.get("enemy_marker", "")).is_empty(),
			"Palette %s includes non-colour markers" % mode
		)

	var th_hc: Theme = DungeonTheme.build(Color(0.95, 0.68, 0.10), 1.5, true)
	t.check(th_hc.get_font_size("font_size", "Label") == 21, "UI text scale 1.5 scales base Label font to 21px")
	t.check(th_hc.get_font_size("font_size", "Button") == 21, "UI text scale 1.5 scales base Button font to 21px")


func _test_onboarding_state_and_persistence(data: GameData, t: TestContext) -> void:
	print("[Locale/Onboard] Testing OnboardingManager state machine & server persistence...")
	var ob := OnboardingManager.new()
	t.check(ob.is_active() and ob.current_step() == "move", "New character starts onboarding at step 'move'")
	t.check(not ob.record_action("enter_rift"), "Out-of-order action does not skip intermediate steps")
	for step_id in OnboardingManager.STEPS:
		t.check(ob.record_action(step_id), "Onboarding advances cleanly on step '%s'" % step_id)
	t.check(ob.completed and not ob.is_active(), "Completing all 11 steps marks onboarding completed")

	ob.replay()
	t.check(ob.is_active() and ob.step_index == 0 and not ob.completed, "Replay resets onboarding back to step 0")
	ob.skip()
	t.check(ob.skipped and not ob.is_active(), "Skip marks onboarding inactive without repeating")

	# Verify server persistence + validation
	var store_dir := "user://test_onboard_store"
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 8888, false)
	mmo.enable_character_store(store_dir)
	var pid := "ew_onboard_user01"
	var tok := "onboard_secret_token_0123456789abcdef"
	t.check(mmo.handle_hello_rpc(2, "Novice", "warden", pid, tok, "10.0.7.2"), "Novice joins with CharacterStore")
	t.check(
		mmo.handle_npc_action(2, {"kind": "onboarding_update", "step": 11, "completed": true, "skipped": false}, false, true),
		"Valid onboarding completion persisted via NPC RPC"
	)
	t.check(
		not mmo.handle_npc_action(2, {"kind": "onboarding_update", "step": "bad", "completed": 123}, false, true),
		"Malformed onboarding_update rejected by ServerGuard"
	)
	mmo.unregister_player(2)

	t.check(mmo.handle_hello_rpc(3, "Novice", "warden", pid, tok, "10.0.7.2"), "Novice reconnects")
	var ps3: MMOPlayerState = mmo.players[3]
	t.check(
		bool(ps3.onboarding.get("completed", false)) and int(ps3.onboarding.get("step", 0)) == 11,
		"Onboarding completion persisted across disconnect/reconnect"
	)

	# Clean up test dir
	var abs_d := ProjectSettings.globalize_path(store_dir)
	var da := DirAccess.open(abs_d)
	if da != null:
		da.list_dir_begin()
		var fn := da.get_next()
		while not fn.is_empty():
			if not da.current_is_dir():
				da.remove(fn)
			fn = da.get_next()
		da.list_dir_end()
		DirAccess.remove_absolute(abs_d)
