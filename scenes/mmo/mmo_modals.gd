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
	sel_lbl.text = "%s [%s]\nSlot: %s | Size: %dx%d" % [it.get_display_name(), it.rarity.capitalize(), it.slot, it.shape.size(), it.shape[0].size() if not it.shape.is_empty() else 1]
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
	net_lbl.text = "Mode: %s | Zone: %s" % [("Host (Port %d)" % NetworkManager.host_port) if NetworkManager.is_authority() else ("Connected to %s" % NetworkManager.server_url if NetworkManager.transport_kind == NetworkManager.TransportKind.WEBSOCKET else ("Connected to %s:%d" % [NetworkManager.join_address, NetworkManager.host_port])), zone_id]
	vb.add_child(net_lbl)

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
