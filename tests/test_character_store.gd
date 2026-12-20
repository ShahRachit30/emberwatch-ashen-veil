extends RefCounted

## Tests server-side CharacterStore, token authentication, backups, migration, mid-rift disconnect, and hello hardening.


func _clean_dir(user_dir: String) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(user_dir)
	var da := DirAccess.open(abs_dir)
	if da == null:
		return
	da.list_dir_begin()
	var fn: String = da.get_next()
	while not fn.is_empty():
		if not da.current_is_dir():
			da.remove(fn)
		fn = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(abs_dir)


func run(data: GameData, t: TestContext) -> void:
	print("[CharacterStore] Testing Persistence, Token Auth, Backups, Migration & Hello Security...")
	var test_dir: String = "user://test_char_store_fix3"
	var ident_path: String = "user://test_char_store_fix3/client_identity.json"
	_clean_dir(test_dir)

	var ident: Dictionary = CharacterStore.load_or_create_client_identity(ident_path)
	var pid_a: String = str(ident.get("player_id", ""))
	var tok_a: String = str(ident.get("token", ""))
	t.check(bool(ServerGuard.validate_identity(pid_a, tok_a).get("ok", false)), "Generated client identity passes format validation")
	var ident2: Dictionary = CharacterStore.load_or_create_client_identity(ident_path)
	t.check(str(ident2["player_id"]) == pid_a and str(ident2["token"]) == tok_a, "Client identity persists identically across reloads")

	# 1. New character + token hashing check
	var mmo := MMOServerWorld.new()
	mmo.initialize(data, 4242, false)
	mmo.enable_character_store(test_dir)
	t.check(mmo.handle_hello_rpc(2, "Alice", "warden", pid_a, tok_a, "10.0.0.1"), "New peer registers with CharacterStore")
	var ps2: MMOPlayerState = mmo.players[2]
	ps2.gold = 333
	ps2.unspent_talents = 2
	ps2.talents["toughness"] = 1
	var relic := LootGenerator.create_item_by_id(mmo.alloc_id(), "crimson_vial_relic", data, "rare", true)
	if relic == null:
		relic = LootGenerator.create_item_by_id(mmo.alloc_id(), "iron_shortsword", data, "rare", true)
	ps2.core.inventory.add_auto(relic)
	var saved_uid: int = relic.uid
	t.check(mmo.save_player_by_peer(2), "Explicit server save writes player record")

	var raw_path: String = ProjectSettings.globalize_path(test_dir.path_join(pid_a + ".json"))
	var rf := FileAccess.open(raw_path, FileAccess.READ)
	var raw_text: String = rf.get_as_text() if rf != null else ""
	if rf != null:
		rf.close()
	t.check(not raw_text.contains(tok_a), "Stored file must NOT contain plaintext secret token")

	# 2. Wrong token rejected without overwriting
	mmo.unregister_player(2)
	var wrong_tok: String = "wrong_secret_token_0123456789abcdef"
	t.check(not mmo.handle_hello_rpc(4, "ImpAlice", "warden", pid_a, wrong_tok, "10.0.0.2"), "Wrong token must be rejected")
	t.check(mmo.last_hello_error == "invalid_token", "Hello error reports invalid_token")

	# 3. Returning character with valid token loads authoritative progress (and ignores local/display name spoofing of stats)
	t.check(mmo.handle_hello_rpc(5, "Alice", "rogue", pid_a, tok_a, "10.0.0.1"), "Returning player accepted with valid token")
	var ps5: MMOPlayerState = mmo.players[5]
	t.check(ps5.gold == 333, "Returning character restored server gold (333)")
	t.check(int(ps5.talents.get("toughness", 0)) == 1 and ps5.unspent_talents == 2, "Returning character restored talents & unspent points")
	t.check(ps5.core.inventory.items_by_uid.has(saved_uid), "Returning character kept bag item across disconnect/wrong-token probe")

	# 4. Rotating backups & corrupted primary fallback
	ps5.gold = 444
	mmo.save_player_by_peer(5)  # creates .bak1
	ps5.gold = 555
	mmo.save_player_by_peer(5)  # creates .bak2
	ps5.gold = 666
	mmo.save_player_by_peer(5)  # creates .bak3
	t.check(
		FileAccess.file_exists(raw_path + ".bak1") and FileAccess.file_exists(raw_path + ".bak3"), "Rotating .bak1..bak3 backups created"
	)
	t.check(not FileAccess.file_exists(raw_path + ".bak4"), "Backup retention caps at 3 files")

	var corrupt_f := FileAccess.open(raw_path, FileAccess.WRITE)
	corrupt_f.store_string("{CORRUPTED_JSON")
	corrupt_f.flush()
	corrupt_f.close()
	var fallback_rec: Dictionary = mmo.character_store.load_record(pid_a)
	t.check(
		int((fallback_rec.get("character", {}) as Dictionary).get("gold", 0)) == 555, "Corrupted primary JSON falls back cleanly to .bak1"
	)

	# 5. Concurrent save guard test
	mmo.character_store._active_writes[pid_a] = true
	t.check(not mmo.save_player_by_peer(5), "Concurrent overlapping write guard prevents race")
	mmo.character_store._active_writes.erase(pid_a)
	t.check(mmo.save_player_by_peer(5), "Save succeeds again once write lock clears")

	# 6. Schema N-1 migration (schema_version = 1 -> 2)
	var leg_id: String = "ew_legacy_user_0001"
	var leg_tok: String = "legacy_secret_token_9876543210abcdef"
	var leg_rec: Dictionary = {
		"schema_version": 1,
		"player_id": leg_id,
		"token_hash": leg_tok.sha256_text(),
		"gold": 222,
		"legacy_level": 4,
		"character": {"zone_id": "rift_9_f3"},
	}
	var leg_path: String = ProjectSettings.globalize_path(test_dir.path_join(leg_id + ".json"))
	var lf := FileAccess.open(leg_path, FileAccess.WRITE)
	lf.store_string(JSON.stringify(leg_rec))
	lf.flush()
	lf.close()
	var mig_auth: Dictionary = mmo.character_store.authenticate_or_create(leg_id, leg_tok)
	t.check(bool(mig_auth.get("ok", false)), "Legacy schema v1 character authenticates cleanly")
	var mig_char: Dictionary = mig_auth.get("character", {})
	t.check(int(mig_char.get("gold", 0)) == 222, "Legacy schema v1 gold migrated cleanly")
	t.check(str(mig_char.get("zone_id", "")) == "emberwatch_hub", "Legacy rift_* zone sanitized to emberwatch_hub on migrate")
	mmo.character_store.save_character_dict(leg_id, mig_char)
	var post_mig: Dictionary = mmo.character_store.load_record(leg_id)
	t.check(int(post_mig.get("schema_version", 0)) == CharacterStore.SCHEMA_VERSION, "Migrated character upgraded to latest schema_version")
	t.check(not str(post_mig.get("token_salt", "")).is_empty(), "Legacy unsalted token upgraded to salted SHA-256 on save")

	# 7. Disconnect mid-rift saves inventory without corruption and resets saved zone safely
	var rift_id: String = "ew_rift_tester_0001"
	var rift_tok: String = "rift_tester_token_0123456789abcdef"
	t.check(mmo.handle_hello_rpc(6, "RiftRunner", "arcanist", rift_id, rift_tok, "10.0.0.6"), "Rift runner joined")
	var ps6: MMOPlayerState = mmo.players[6]
	ps6.pos = Vector2(18.5 * MMOZoneBuilder.TILE_PX, 15.5 * MMOZoneBuilder.TILE_PX)
	mmo.rift_mgr.enter_rift(mmo, ps6, 777, 5, false)
	t.check(ps6.zone_id.begins_with("rift_"), "Player is inside active rift zone")
	var rift_loot := LootGenerator.create_item_by_id(mmo.alloc_id(), "iron_shortsword", data, "rare", true)
	ps6.core.inventory.add_auto(rift_loot)
	var rift_loot_uid: int = rift_loot.uid
	ps6.gold = 999
	mmo.unregister_player(6)
	t.check(mmo.handle_hello_rpc(7, "RiftRunner", "arcanist", rift_id, rift_tok, "10.0.0.6"), "Player reconnects after mid-rift disconnect")
	var ps7: MMOPlayerState = mmo.players[7]
	t.check(ps7.zone_id == "emberwatch_hub", "Reconnected player spawns safely in hub after mid-rift disconnect")
	t.check(ps7.gold == 999 and ps7.core.inventory.items_by_uid.has(rift_loot_uid), "Mid-rift gold and inventory survived disconnect")

	# 8. Malicious hello payloads & rate limiting
	t.check(not mmo.handle_hello_rpc(8, "Hax", "warden", "../etc/passwd", rift_tok, "10.0.0.8"), "Path traversal player_id rejected")
	t.check(not mmo.handle_hello_rpc(8, "Hax", "warden", "valid_id_1234", "short", "10.0.0.8"), "Short token rejected")
	t.check(not mmo.handle_hello_rpc(8, "Hax", "warden", 12345, {"tok": 1}, "10.0.0.8"), "Non-string identity types rejected")
	var rate_ok := true
	for attempt in range(12):
		if not mmo.handle_hello_rpc(
			100 + attempt, "Flood", "warden", "ew_flood_%08d" % attempt, "tok_flood_0123456789_%d" % attempt, "192.0.2.55"
		):
			rate_ok = false
			break
	t.check(not rate_ok, "Per-IP hello flood hits rate limiter cleanly")

	_clean_dir(test_dir)
