class_name MMOModals
extends RefCounted

## Builds and manages MMO modal dialogs (Backpack/Equipment, NPC, Quest Log, Party/Realm).


static func open_inventory_modal(hud: MMOHud, me_data: Dictionary) -> void:
	hud.close_modals()
	if me_data.is_empty():
		return
	var core := Player.from_dict(me_data.get("player_core", {}))
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -360
	panel.offset_right = 360
	panel.offset_top = -270
	panel.offset_bottom = 270
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	panel.add_child(vb)

	var hdr := HBoxContainer.new()
	var title := Label.new()
	title.text = "CHARACTER EQUIPMENT & BACKPACK"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	hdr.add_child(title)
	var auto_b := Button.new()
	auto_b.text = "Auto-Pack"
	auto_b.pressed.connect(func() -> void:
		hud.inventory_action_requested.emit({"kind": "auto_pack"})
		hud.close_modals()
	)
	hdr.add_child(auto_b)
	var close_b := Button.new()
	close_b.text = "Close [Esc]"
	close_b.pressed.connect(hud.close_modals)
	hdr.add_child(close_b)
	vb.add_child(hdr)

	var eq_row := HBoxContainer.new()
	for sk in ["weapon", "armour", "trinket_1", "trinket_2"]:
		var eq: ItemInstance = core.equipment.get(sk, null)
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 52)
		b.text = "%s\n%s" % [sk.to_upper(), eq.get_display_name().substr(0, 14) if eq != null else "--"]
		b.pressed.connect(func() -> void:
			hud.inventory_action_requested.emit({"kind": "unequip", "slot": sk})
			hud.close_modals()
		)
		eq_row.add_child(b)
	vb.add_child(eq_row)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var uids: Array = core.inventory.items_by_uid.keys()
	uids.sort()
	for uid_v in uids:
		var uid: int = int(uid_v)
		var it: ItemInstance = core.inventory.items_by_uid[uid]
		var row := HBoxContainer.new()
		var il := Label.new()
		il.text = "%s (%s)" % [it.get_display_name(), it.rarity.capitalize()]
		il.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(il)
		if it.slot == "weapon" or it.slot == "armour" or it.slot == "trinket":
			var eb := Button.new()
			eb.text = "Equip"
			eb.pressed.connect(func() -> void:
				hud.inventory_action_requested.emit({"kind": "equip", "uid": uid})
				hud.close_modals()
			)
			row.add_child(eb)
		elif it.category == "consumable":
			var ub := Button.new()
			ub.text = "Use"
			ub.pressed.connect(func() -> void:
				hud.inventory_action_requested.emit({"kind": "use", "uid": uid})
				hud.close_modals()
			)
			row.add_child(ub)
		list.add_child(row)
	vb.add_child(sc)

	var syn_lbl := Label.new()
	syn_lbl.text = "Synergies: " + (", ".join(core.inventory.active_synergies) if not core.inventory.active_synergies.is_empty() else "None active")
	syn_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vb.add_child(syn_lbl)


static func open_npc_modal(hud: MMOHud, role: String, npc_name: String, me_data: Dictionary, allow_actions: bool = true) -> void:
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

	var hdr := HBoxContainer.new()
	var tl := Label.new()
	tl.text = npc_name
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.add_theme_font_size_override("font_size", 18)
	hdr.add_child(tl)
	var cb := Button.new()
	cb.text = "Close"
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
				ab.pressed.connect(func() -> void:
					hud.npc_action_requested.emit({"kind": "accept_quest", "quest_id": qid})
					hud.close_modals()
				)
				row.add_child(ab)
			elif status == "ready" and allow_actions:
				var tb := Button.new()
				tb.text = "Turn In"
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
			b.custom_minimum_size = Vector2(0, 44)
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
			b.custom_minimum_size = Vector2(0, 44)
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
	panel.offset_top = -200
	panel.offset_bottom = 200
	hud.modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var hdr := Label.new()
	hdr.text = "ONLINE REALM & ROSTER"
	hdr.add_theme_font_size_override("font_size", 18)
	vb.add_child(hdr)

	var net_lbl := Label.new()
	net_lbl.text = "Mode: %s | Zone: %s" % [("Host (Port %d)" % NetworkManager.host_port) if NetworkManager.is_authority() else ("Connected to %s:%d" % [NetworkManager.join_address, NetworkManager.host_port]), zone_id]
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
	leave_btn.custom_minimum_size = Vector2(0, 46)
	leave_btn.pressed.connect(func() -> void:
		if NetworkManager.is_authority() and not me_data.is_empty():
			SaveService.save_mmo_character(me_data)
		NetworkManager.disconnect_net()
		hud.exit_to_title_requested.emit()
	)
	vb.add_child(leave_btn)

	var close_b := Button.new()
	close_b.text = "Close"
	close_b.custom_minimum_size = Vector2(0, 42)
	close_b.pressed.connect(hud.close_modals)
	vb.add_child(close_b)
