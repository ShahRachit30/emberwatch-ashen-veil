class_name MMOModals
extends RefCounted

## Builds and manages >=48dp touch-friendly MMO modal dialogs (Tetris Backpack, NPC, Quest Log, Party).


static func open_inventory_modal(hud: MMOHud, me_data: Dictionary) -> void:
	hud.close_modals()
	if me_data.is_empty():
		return
	var core := Player.from_dict(me_data.get("player_core", {}))
	var panel := PanelContainer.new()
	panel.name = "InventoryModalPanel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -390
	panel.offset_right = 390
	panel.offset_top = -310
	panel.offset_bottom = 310
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "EQUIPMENT & BACKPACK (DRAG TO MOVE)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 17)
	hdr.add_child(title)
	var auto_b := Button.new()
	auto_b.text = "Auto-Arrange"
	auto_b.custom_minimum_size = Vector2(128, 48)
	auto_b.pressed.connect(func() -> void: hud.inventory_action_requested.emit({"kind": "auto_pack"}))
	hdr.add_child(auto_b)
	var close_b := Button.new()
	close_b.text = "Close [Esc]"
	close_b.custom_minimum_size = Vector2(108, 48)
	close_b.pressed.connect(hud.close_modals)
	hdr.add_child(close_b)
	vb.add_child(hdr)

	var eq_row := HBoxContainer.new()
	eq_row.add_theme_constant_override("separation", 6)
	for sk in ["weapon", "armour", "trinket_1", "trinket_2"]:
		var eq: ItemInstance = core.equipment.get(sk, null)
		var b := Button.new()
		b.name = "EqBtn_" + sk
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(90, 52)
		b.text = "%s\n%s" % [sk.to_upper(), eq.get_display_name().substr(0, 14) if eq != null else "--"]
		b.pressed.connect(func() -> void: hud.inventory_action_requested.emit({"kind": "unequip", "slot": sk}))
		eq_row.add_child(b)
	vb.add_child(eq_row)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	vb.add_child(body)

	var grid_widget := TouchInventoryGrid.new()
	grid_widget.name = "TouchGrid"
	grid_widget.set_inventory(core.inventory)
	body.add_child(grid_widget)

	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 8)
	body.add_child(side)

	var sel_lbl := Label.new()
	sel_lbl.name = "SelectedItemLabel"
	sel_lbl.text = "Tap any item in the grid to inspect, rotate, or equip."
	sel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	sel_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(sel_lbl)

	var rot_btn := Button.new()
	rot_btn.name = "RotateBtn"
	rot_btn.text = "Rotate Selected"
	rot_btn.custom_minimum_size = Vector2(0, 48)
	rot_btn.disabled = true
	side.add_child(rot_btn)

	var use_eq_btn := Button.new()
	use_eq_btn.name = "UseEquipBtn"
	use_eq_btn.text = "Equip / Use"
	use_eq_btn.custom_minimum_size = Vector2(0, 48)
	use_eq_btn.disabled = true
	side.add_child(use_eq_btn)

	var syn_lbl := Label.new()
	syn_lbl.name = "SynergyLabel"
	syn_lbl.text = "Synergies: " + (", ".join(core.inventory.active_synergies) if not core.inventory.active_synergies.is_empty() else "None active")
	syn_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vb.add_child(syn_lbl)

	panel.set_meta("selected_uid", -1)
	grid_widget.item_selected.connect(func(uid: int) -> void:
		panel.set_meta("selected_uid", uid)
		_sync_inv_selection(panel, core, uid)
	)
	grid_widget.move_requested.connect(func(uid: int, gx: int, gy: int, rot: int) -> void:
		hud.inventory_action_requested.emit({"kind": "move", "uid": uid, "x": gx, "y": gy, "rot": rot})
	)
	rot_btn.pressed.connect(func() -> void:
		var uid: int = int(panel.get_meta("selected_uid", -1))
		if uid >= 0:
			hud.inventory_action_requested.emit({"kind": "rotate", "uid": uid})
	)
	use_eq_btn.pressed.connect(func() -> void:
		var uid: int = int(panel.get_meta("selected_uid", -1))
		var cur_core: Player = panel.get_meta("core_ref", core)
		if uid >= 0 and cur_core.inventory.items_by_uid.has(uid):
			var it: ItemInstance = cur_core.inventory.items_by_uid[uid]
			if it.category == "consumable":
				hud.inventory_action_requested.emit({"kind": "use", "uid": uid})
			elif it.slot in ["weapon", "armour", "trinket"]:
				hud.inventory_action_requested.emit({"kind": "equip", "uid": uid})
	)
	panel.set_meta("core_ref", core)


static func refresh_open_inventory(hud: MMOHud, me_data: Dictionary) -> void:
	if hud.modal_layer == null or me_data.is_empty():
		return
	var panel: PanelContainer = hud.modal_layer.get_node_or_null("InventoryModalPanel")
	if panel == null:
		return
	var core := Player.from_dict(me_data.get("player_core", {}))
	panel.set_meta("core_ref", core)
	var sel_uid: int = int(panel.get_meta("selected_uid", -1))
	var grid_w: TouchInventoryGrid = panel.find_child("TouchGrid", true, false)
	if grid_w != null:
		grid_w.set_inventory(core.inventory, sel_uid)
	for sk in ["weapon", "armour", "trinket_1", "trinket_2"]:
		var b: Button = panel.find_child("EqBtn_" + sk, true, false)
		if b != null:
			var eq: ItemInstance = core.equipment.get(sk, null)
			b.text = "%s\n%s" % [sk.to_upper(), eq.get_display_name().substr(0, 14) if eq != null else "--"]
	var syn: Label = panel.find_child("SynergyLabel", true, false)
	if syn != null:
		syn.text = "Synergies: " + (", ".join(core.inventory.active_synergies) if not core.inventory.active_synergies.is_empty() else "None active")
	_sync_inv_selection(panel, core, sel_uid)


static func _sync_inv_selection(panel: PanelContainer, core: Player, uid: int) -> void:
	var sel_lbl: Label = panel.find_child("SelectedItemLabel", true, false)
	var rot_btn: Button = panel.find_child("RotateBtn", true, false)
	var use_eq_btn: Button = panel.find_child("UseEquipBtn", true, false)
	if sel_lbl == null or rot_btn == null or use_eq_btn == null:
		return
	if uid < 0 or not core.inventory.items_by_uid.has(uid):
		sel_lbl.text = "Tap any item in the grid to inspect, rotate, or equip."
		rot_btn.disabled = true
		use_eq_btn.disabled = true
		return
	var it: ItemInstance = core.inventory.items_by_uid[uid]
	var bnd := it.get_bounds()
	var rar_key: String = it.rarity.to_lower()
	var tag: String = "[" + rar_key.substr(0, 1).to_upper() + "]"
	var pal: Dictionary = AccessibilityPalette.for_mode(SettingsService.color_palette)
	var r_cols: Dictionary = pal.get("rarity", {})
	sel_lbl.add_theme_color_override("font_color", r_cols.get(rar_key, Color.WHITE))
	sel_lbl.text = "%s %s (%s)\nSlot: %s | Size: %dx%d" % [tag, it.get_display_name(), it.rarity.capitalize(), it.slot, bnd.x, bnd.y]
	rot_btn.disabled = false
	if it.category == "consumable":
		use_eq_btn.text = "Use Consumable"
		use_eq_btn.disabled = false
	elif it.slot in ["weapon", "armour", "trinket"]:
		use_eq_btn.text = "Equip Item"
		use_eq_btn.disabled = false
	else:
		use_eq_btn.text = "Equip / Use"
		use_eq_btn.disabled = true


static func open_npc_modal(hud: MMOHud, role: String, npc_name: String, me_data: Dictionary, allow_actions: bool = true) -> void:
	hud.close_modals()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -320
	panel.offset_right = 320
	panel.offset_top = -230
	panel.offset_bottom = 230
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var hdr := HBoxContainer.new()
	var tl := Label.new()
	tl.text = npc_name
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.add_theme_font_size_override("font_size", 18)
	hdr.add_child(tl)
	var cb := Button.new()
	cb.text = "Close"
	cb.custom_minimum_size = Vector2(96, 48)
	cb.pressed.connect(hud.close_modals)
	hdr.add_child(cb)
	vb.add_child(hdr)

	if role == "quest":
		var qs: Dictionary = me_data.get("quests", {})
		for qdef_v in GameSession.data.quests_list:
			var qdef: Dictionary = qdef_v
			var qid := str(qdef["id"])
			if not qs.has(qid):
				continue
			var st: Dictionary = qs[qid]
			var status := str(st.get("status", "available"))
			var row := HBoxContainer.new()
			var lbl := Label.new()
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
			lbl.text = "%s [%s]\n%s (%d/%d) | Reward: %d XP, %d Gold" % [
				str(qdef["title"]),
				status.to_upper(),
				str(qdef["desc"]),
				int(st.get("count", 0)),
				int(qdef.get("required_count", 1)),
				int(qdef.get("reward_xp", 0)),
				int(qdef.get("reward_gold", 0)),
			]
			row.add_child(lbl)
			if status == "available" and allow_actions:
				var ab := Button.new()
				ab.text = "Accept"
				ab.custom_minimum_size = Vector2(96, 48)
				ab.pressed.connect(func() -> void:
					hud.npc_action_requested.emit({"kind": "accept_quest", "quest_id": qid})
					hud.close_modals()
				)
				row.add_child(ab)
			elif status == "ready" and allow_actions:
				var tb := Button.new()
				tb.text = "Turn In"
				tb.custom_minimum_size = Vector2(96, 48)
				tb.pressed.connect(func() -> void:
					hud.npc_action_requested.emit({"kind": "turnin_quest", "quest_id": qid})
					hud.close_modals()
				)
				row.add_child(tb)
			vb.add_child(row)
		if not allow_actions:
			var hint := Label.new()
			hint.text = "Speak with Marshal Vance in Emberwatch Citadel to accept or turn in quests."
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD
			hint.add_theme_color_override("font_color", Color(0.88, 0.78, 0.45))
			vb.add_child(hint)
	elif role == "vendor":
		var gold := int(me_data.get("gold", 0))
		var w_cost := (int(me_data.get("weapon_upgrade", 0)) + 1) * 40
		var a_cost := (int(me_data.get("armour_upgrade", 0)) + 1) * 40
		var info := Label.new()
		info.text = "Your Gold: %d\nReforge your gear or stock healing vials before hunting." % gold
		vb.add_child(info)
		for act in [
			["Buy Healing Vial (25g)", "buy_potion"],
			["Upgrade Weapon +1 (%dg)" % w_cost, "upgrade_weapon"],
			["Upgrade Armour +1 (%dg)" % a_cost, "upgrade_armour"],
			["Sell Non-Relic Bag Items", "sell_bag"],
		]:
			var b := Button.new()
			b.text = act[0]
			b.custom_minimum_size = Vector2(0, 48)
			b.pressed.connect(func() -> void:
				hud.npc_action_requested.emit({"kind": act[1]})
				hud.close_modals()
			)
			vb.add_child(b)
		var sock_hdr := Label.new()
		sock_hdr.text = "Socket Runic Gems (60g each, max 2/item):"
		sock_hdr.add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
		vb.add_child(sock_hdr)
		var sock_row := HBoxContainer.new()
		sock_row.add_theme_constant_override("separation", 6)
		for gentry in [["Ruby +Wpn", "weapon", "ruby_shard"], ["Onyx +Arm", "armour", "onyx_ward"], ["Sapphire +Wpn", "weapon", "sapphire_spark"]]:
			var gb := Button.new()
			gb.text = gentry[0]
			gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gb.custom_minimum_size = Vector2(0, 48)
			gb.pressed.connect(func() -> void:
				hud.npc_action_requested.emit({"kind": "socket_gem", "slot": gentry[1], "gem_id": gentry[2]})
				hud.close_modals()
			)
			sock_row.add_child(gb)
		vb.add_child(sock_row)
	else:
		var info := Label.new()
		info.text = "Switch Class Archetype (keeps level, gear & backpack):"
		vb.add_child(info)
		for cls_v in GameSession.data.classes_list:
			var cls: Dictionary = cls_v
			var cid := str(cls["id"])
			var b := Button.new()
			b.text = "Train as %s" % str(cls["name"])
			b.custom_minimum_size = Vector2(0, 48)
			b.pressed.connect(func() -> void:
				hud.npc_action_requested.emit({"kind": "switch_class", "class_id": cid})
				hud.close_modals()
			)
			vb.add_child(b)


static func open_party_modal(hud: MMOHud, zone_id: String, players_arr: Array[MMOPlayerState], me_data: Dictionary) -> void:
	hud.close_modals()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -210
	panel.offset_bottom = 210
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var hdr := Label.new()
	hdr.text = "ONLINE REALM & ROSTER"
	hdr.add_theme_font_size_override("font_size", 18)
	vb.add_child(hdr)

	var net_lbl := Label.new()
	var p_tag := str(me_data.get("party_id", ""))
	net_lbl.text = "Mode: %s | Zone: %s | Party: %s" % [
		("Host (Port %d)" % NetworkManager.host_port) if NetworkManager.is_authority() else ("Connected to %s" % NetworkManager.server_url if NetworkManager.transport_kind == NetworkManager.TransportKind.WEBSOCKET else ("Connected to %s:%d" % [NetworkManager.join_address, NetworkManager.host_port])),
		zone_id,
		p_tag if not p_tag.is_empty() else "Solo",
	]
	net_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vb.add_child(net_lbl)

	var party_row := HBoxContainer.new()
	party_row.add_theme_constant_override("separation", 6)
	var code_in := LineEdit.new()
	code_in.placeholder_text = "Party Code (e.g. ALPHA)"
	code_in.custom_minimum_size = Vector2(0, 48)
	code_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_row.add_child(code_in)
	var join_p_btn := Button.new()
	join_p_btn.text = "Join Party"
	join_p_btn.custom_minimum_size = Vector2(104, 48)
	join_p_btn.pressed.connect(func() -> void:
		if not code_in.text.strip_edges().is_empty():
			hud.npc_action_requested.emit({"kind": "join_party", "party_code": code_in.text.strip_edges()})
			hud.close_modals()
	)
	party_row.add_child(join_p_btn)
	var leave_p_btn := Button.new()
	leave_p_btn.text = "Solo"
	leave_p_btn.custom_minimum_size = Vector2(72, 48)
	leave_p_btn.pressed.connect(func() -> void:
		hud.npc_action_requested.emit({"kind": "leave_party"})
		hud.close_modals()
	)
	party_row.add_child(leave_p_btn)
	vb.add_child(party_row)

	var rift_d: Dictionary = me_data.get("rift", {})
	if bool(rift_d.get("active", false)):
		var exit_rift_btn := Button.new()
		exit_rift_btn.text = "Leave Active Rift (Return to Hub)"
		exit_rift_btn.custom_minimum_size = Vector2(0, 48)
		exit_rift_btn.pressed.connect(func() -> void:
			hud.npc_action_requested.emit({"kind": "leave_rift"})
			hud.close_modals()
		)
		vb.add_child(exit_rift_btn)

	var plist := Label.new()
	var lines: Array[String] = []
	for p in players_arr:
		lines.append("• %s (Lv.%d %s)" % [p.player_name, p.level, p.class_id.capitalize()])
	plist.text = "Players in Zone:\n" + "\n".join(lines)
	plist.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(plist)

	var leave_btn := Button.new()
	leave_btn.text = "Save & Return to Title"
	leave_btn.custom_minimum_size = Vector2(0, 48)
	leave_btn.pressed.connect(func() -> void:
		if NetworkManager.is_authority() and not me_data.is_empty():
			SaveService.save_mmo_character(me_data)
		NetworkManager.disconnect_net()
		hud.exit_to_title_requested.emit()
	)
	vb.add_child(leave_btn)

	var close_b := Button.new()
	close_b.text = "Close"
	close_b.custom_minimum_size = Vector2(0, 48)
	close_b.pressed.connect(hud.close_modals)
	vb.add_child(close_b)


static func open_help_modal(hud: MMOHud) -> void:
	hud.close_modals()
	var panel := PanelContainer.new()
	panel.name = "HelpModalPanel"
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -350
	panel.offset_right = 350
	panel.offset_top = -250
	panel.offset_bottom = 250
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var hdr := Label.new()
	hdr.text = hud.tr("HELP_TITLE")
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_override("font", DungeonTheme.get_title_font())
	hdr.add_theme_font_size_override("font_size", 20)
	vb.add_child(hdr)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	var ctrl_h := Label.new()
	ctrl_h.text = hud.tr("HELP_CONTROLS_HDR")
	ctrl_h.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
	body.add_child(ctrl_h)
	var ctrl_b := Label.new()
	ctrl_b.text = hud.tr("HELP_CONTROLS_BODY")
	ctrl_b.autowrap_mode = TextServer.AUTOWRAP_WORD
	body.add_child(ctrl_b)

	var rift_h := Label.new()
	rift_h.text = hud.tr("HELP_RIFTS_HDR")
	rift_h.add_theme_color_override("font_color", Color(0.98, 0.85, 0.45))
	body.add_child(rift_h)
	var rift_b := Label.new()
	rift_b.text = hud.tr("HELP_RIFTS_BODY")
	rift_b.autowrap_mode = TextServer.AUTOWRAP_WORD
	body.add_child(rift_b)

	var seed_lbl := Label.new()
	seed_lbl.text = hud.tr("HELP_DAILY_SEED") % RiftManager.get_daily_rift_seed()
	seed_lbl.add_theme_color_override("font_color", Color(0.55, 0.92, 1.0))
	body.add_child(seed_lbl)

	var close_b := Button.new()
	close_b.text = hud.tr("BTN_CLOSE")
	close_b.custom_minimum_size = Vector2(0, 48)
	close_b.pressed.connect(hud.close_modals)
	vb.add_child(close_b)


static func open_rift_modal(hud: MMOHud, daily_seed: int, me_data: Dictionary) -> void:
	hud.close_modals()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -310
	panel.offset_right = 310
	panel.offset_top = -220
	panel.offset_bottom = 220
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var hdr := Label.new()
	hdr.text = "SHATTERED RIFT OBELISK"
	hdr.add_theme_font_size_override("font_size", 18)
	vb.add_child(hdr)

	var p_tag := str(me_data.get("party_id", ""))
	var info := Label.new()
	info.text = "Co-op Procedural Dungeons (5–10 Floors, Depth-Scaled Loot & Boss)\nParty Instance: %s" % (p_tag if not p_tag.is_empty() else "Solo (Join same Party Code in [P] to run together)")
	info.autowrap_mode = TextServer.AUTOWRAP_WORD
	vb.add_child(info)

	var floor_row := HBoxContainer.new()
	var fl_lbl := Label.new()
	fl_lbl.text = "Floors (5–10):"
	fl_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	floor_row.add_child(fl_lbl)
	var fl_spin := SpinBox.new()
	fl_spin.min_value = 5
	fl_spin.max_value = 10
	fl_spin.value = 5
	fl_spin.custom_minimum_size = Vector2(120, 48)
	floor_row.add_child(fl_spin)
	vb.add_child(floor_row)

	var daily_btn := Button.new()
	daily_btn.text = "ENTER DAILY RIFT (UTC Seed: %d)" % daily_seed
	daily_btn.custom_minimum_size = Vector2(0, 50)
	daily_btn.pressed.connect(func() -> void:
		hud.npc_action_requested.emit({"kind": "enter_rift", "daily": true, "seed": daily_seed, "floors": int(fl_spin.value)})
		hud.close_modals()
	)
	vb.add_child(daily_btn)

	var man_row := HBoxContainer.new()
	man_row.add_theme_constant_override("separation", 8)
	var seed_in := LineEdit.new()
	seed_in.text = "12345"
	seed_in.placeholder_text = "Custom Seed (digits)"
	seed_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_in.custom_minimum_size = Vector2(0, 48)
	man_row.add_child(seed_in)
	var man_btn := Button.new()
	man_btn.text = "Enter Seeded Rift"
	man_btn.custom_minimum_size = Vector2(160, 48)
	man_btn.pressed.connect(func() -> void:
		var sv: int = int(seed_in.text) if seed_in.text.is_valid_int() else abs(seed_in.text.hash())
		hud.npc_action_requested.emit({"kind": "enter_rift", "daily": false, "seed": sv, "floors": int(fl_spin.value)})
		hud.close_modals()
	)
	man_row.add_child(man_btn)
	vb.add_child(man_row)

	var cb := Button.new()
	cb.text = "Close"
	cb.custom_minimum_size = Vector2(0, 48)
	cb.pressed.connect(hud.close_modals)
	vb.add_child(cb)


static func open_rift_result_modal(hud: MMOHud, ev: Dictionary) -> void:
	hud.close_modals()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -170
	panel.offset_bottom = 170
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var victory := bool(ev.get("victory", false))
	var hdr := Label.new()
	hdr.text = "RIFT CONQUERED!" if victory else "EJECTED FROM THE RIFT"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_override("font", DungeonTheme.get_title_font())
	hdr.add_theme_font_size_override("font_size", 22)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.86, 0.35) if victory else Color(0.96, 0.38, 0.32))
	vb.add_child(hdr)

	var body := Label.new()
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.autowrap_mode = TextServer.AUTOWRAP_WORD
	body.text = "Seed: %d\nFloors Reached: %d | Revives Used: %d\nRewards Kept: +%d Gold, +%d XP" % [
		int(ev.get("seed", 0)),
		int(ev.get("floors_cleared", 1)),
		int(ev.get("revives_used", 0)),
		int(ev.get("reward_gold", 0)),
		int(ev.get("reward_xp", 0)),
	]
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(body)

	var cb := Button.new()
	cb.text = "Return to Emberwatch"
	cb.custom_minimum_size = Vector2(0, 48)
	cb.pressed.connect(hud.close_modals)
	vb.add_child(cb)


static func open_talents_modal(hud: MMOHud, me_data: Dictionary) -> void:
	hud.close_modals()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -310
	panel.offset_right = 310
	panel.offset_top = -240
	panel.offset_bottom = 240
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var pts: int = int(me_data.get("unspent_talents", 0))
	var hdr := HBoxContainer.new()
	var tl := Label.new()
	tl.text = "HERO TALENTS (Points Available: %d)" % pts
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.add_theme_font_size_override("font_size", 17)
	hdr.add_child(tl)
	var cb := Button.new()
	cb.text = "Close"
	cb.custom_minimum_size = Vector2(90, 48)
	cb.pressed.connect(hud.close_modals)
	hdr.add_child(cb)
	vb.add_child(hdr)

	var learned: Dictionary = me_data.get("talents", {})
	var keys := StatusSystem.TALENT_DEFS.keys()
	for tid_v in keys:
		var tid: String = str(tid_v)
		var tdef: Dictionary = StatusSystem.TALENT_DEFS[tid]
		var r: int = int(learned.get(tid, 0))
		var max_r: int = int(tdef.get("max_rank", 3))
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = "%s (%d/%d) — %s" % [str(tdef["name"]), r, max_r, str(tdef["desc"])]
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var ub := Button.new()
		ub.text = "Learn"
		ub.custom_minimum_size = Vector2(90, 48)
		ub.disabled = pts <= 0 or r >= max_r
		ub.pressed.connect(func() -> void:
			hud.npc_action_requested.emit({"kind": "choose_talent", "talent_id": tid})
			hud.close_modals()
		)
		row.add_child(ub)
		vb.add_child(row)
