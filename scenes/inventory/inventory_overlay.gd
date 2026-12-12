class_name InventoryOverlay
extends PanelContainer

## Pure ASCII Backpack Tetris inventory, equipment slots, quick slots, and synergies.

signal closed
signal item_used_in_dungeon

const CELL_SIZE := 52

var _selected_uid: int = -1
var _selected_eq_slot: String = ""
var _bag_canvas: Control
var _detail_title: Label
var _detail_body: Label
var _synergy_label: Label
var _stats_label: Label
var _eq_buttons: Dictionary = {}
var _qs_buttons: Array[Button] = []
var _btn_equip: Button
var _btn_use: Button
var _btn_rotate: Button
var _btn_quick: Button
var _btn_drop: Button

var _dragging_uid: int = -1
var _drag_hover_cell: Vector2i = Vector2i(-1, -1)


class BagGridCanvas extends Control:
	var owner_overlay: InventoryOverlay
	var font: Font

	func _init(ov: InventoryOverlay) -> void:
		owner_overlay = ov
		font = DungeonTheme.get_mono_font()
		custom_minimum_size = Vector2(InventoryGrid.WIDTH * CELL_SIZE, InventoryGrid.HEIGHT * CELL_SIZE)

	func _draw() -> void:
		if GameSession.world == null:
			return
		var inv := GameSession.world.player.inventory
		var accent := SettingsService.get_accent_color()

		for y in range(InventoryGrid.HEIGHT):
			for x in range(InventoryGrid.WIDTH):
				var p := Vector2i(x, y)
				var rect := Rect2(x * CELL_SIZE, y * CELL_SIZE, CELL_SIZE - 2, CELL_SIZE - 2)
				var unlocked := inv.is_cell_unlocked(p)
				var bg_col := Color(0.05, 0.05, 0.07, 1.0) if unlocked else Color(0.02, 0.02, 0.03, 0.95)
				draw_rect(rect, bg_col, true)
				var txt := "  ·  " if unlocked else " ### "
				var tcol := Color(0.32, 0.32, 0.30, 1.0) if unlocked else Color(0.20, 0.20, 0.22, 1.0)
				draw_rect(rect, Color(0.22, 0.22, 0.24, 1.0), false, 1.0)
				draw_string(font, Vector2(x * CELL_SIZE + 4, y * CELL_SIZE + 31), txt, HORIZONTAL_ALIGNMENT_LEFT, CELL_SIZE - 6, 13, tcol)

		var uids := inv.items_by_uid.keys()
		uids.sort()
		for uid in uids:
			var it: ItemInstance = inv.items_by_uid[uid]
			var is_sel: bool = (uid == owner_overlay._selected_uid)
			var is_syn: bool = inv.synergy_uids.has(uid)
			var text_col := _rarity_color(it.rarity, it.identified, accent)
			var border := Color.WHITE if is_sel else (accent if is_syn else text_col)
			var cells := it.get_rotated_cells()
			for idx in range(cells.size()):
				var cp: Vector2i = it.bag_pos + cells[idx]
				var r := Rect2(cp.x * CELL_SIZE + 2, cp.y * CELL_SIZE + 2, CELL_SIZE - 6, CELL_SIZE - 6)
				draw_rect(r, Color(0.10, 0.10, 0.13, 1.0) if not is_sel else Color(0.16, 0.16, 0.20, 1.0), true)
				draw_rect(r, border, false, 2.0 if (is_sel or is_syn) else 1.0)
				var glyph_str := _item_ascii_code(it, idx == 0, is_syn)
				draw_string(font, Vector2(cp.x * CELL_SIZE + 5, cp.y * CELL_SIZE + 31), glyph_str, HORIZONTAL_ALIGNMENT_LEFT, CELL_SIZE - 8, 13, text_col)

		# ASCII drag placement ghost preview
		if owner_overlay._dragging_uid > 0 and owner_overlay._drag_hover_cell != Vector2i(-1, -1):
			var dit: ItemInstance = inv.items_by_uid.get(owner_overlay._dragging_uid, null)
			if dit != null:
				var ok := inv.can_place(dit, owner_overlay._drag_hover_cell, dit.rotation, dit.uid)
				var gcol := Color(0.25, 0.90, 0.40, 0.85) if ok else Color(0.95, 0.25, 0.25, 0.85)
				var gtxt := "[++]" if ok else "[XX]"
				for offset in dit.get_rotated_cells():
					var gp: Vector2i = owner_overlay._drag_hover_cell + offset
					if gp.x >= 0 and gp.x < InventoryGrid.WIDTH and gp.y >= 0 and gp.y < InventoryGrid.HEIGHT:
						var gr := Rect2(gp.x * CELL_SIZE + 2, gp.y * CELL_SIZE + 2, CELL_SIZE - 6, CELL_SIZE - 6)
						draw_rect(gr, Color(gcol.r, gcol.g, gcol.b, 0.20), true)
						draw_rect(gr, gcol, false, 1.5)
						draw_string(font, Vector2(gp.x * CELL_SIZE + 8, gp.y * CELL_SIZE + 31), gtxt, HORIZONTAL_ALIGNMENT_LEFT, CELL_SIZE - 8, 13, gcol)

	func _item_ascii_code(it: ItemInstance, is_anchor: bool, is_syn: bool) -> String:
		if not is_anchor:
			return " == "
		if not it.identified:
			return "[??]"
		var code := it.base_name.substr(0, 3).to_upper()
		return code + ("*" if is_syn else "")

	func _rarity_color(rarity: String, identified: bool, accent: Color) -> Color:
		if not identified:
			return Color(0.55, 0.55, 0.60, 1.0)
		match rarity:
			"uncommon":
				return Color(0.58, 0.88, 0.62, 1.0)
			"rare":
				return Color(0.52, 0.78, 0.96, 1.0)
			"epic":
				return Color(0.86, 0.58, 0.94, 1.0)
			"relic":
				return accent.lerp(Color(0.96, 0.88, 0.58, 1.0), 0.45)
			_:
				return Color(0.90, 0.89, 0.82, 1.0)

	func _gui_input(event: InputEvent) -> void:
		if GameSession.world == null:
			return
		var inv := GameSession.world.player.inventory
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var cell := Vector2i(int(event.position.x / CELL_SIZE), int(event.position.y / CELL_SIZE))
			if event.pressed:
				var hit_item := inv.get_item_at(cell)
				if hit_item != null:
					if owner_overlay._selected_uid == hit_item.uid:
						GameSession.submit_command(GameCommands.rotate_bag_item(hit_item.uid))
						owner_overlay.refresh()
					else:
						owner_overlay._selected_uid = hit_item.uid
						owner_overlay._selected_eq_slot = ""
						owner_overlay._dragging_uid = hit_item.uid
						owner_overlay._drag_hover_cell = hit_item.bag_pos
						owner_overlay.refresh()
				elif owner_overlay._selected_uid > 0:
					var sel: ItemInstance = inv.items_by_uid.get(owner_overlay._selected_uid, null)
					if sel != null and inv.can_place(sel, cell, sel.rotation, sel.uid):
						GameSession.submit_command(GameCommands.move_bag_item(sel.uid, cell, sel.rotation))
						owner_overlay.refresh()
			else:
				if owner_overlay._dragging_uid > 0:
					var dit: ItemInstance = inv.items_by_uid.get(owner_overlay._dragging_uid, null)
					if dit != null and owner_overlay._drag_hover_cell != Vector2i(-1, -1) and owner_overlay._drag_hover_cell != dit.bag_pos:
						if inv.can_place(dit, owner_overlay._drag_hover_cell, dit.rotation, dit.uid):
							GameSession.submit_command(GameCommands.move_bag_item(dit.uid, owner_overlay._drag_hover_cell, dit.rotation))
					owner_overlay._dragging_uid = -1
					owner_overlay._drag_hover_cell = Vector2i(-1, -1)
					owner_overlay.refresh()
		elif event is InputEventMouseMotion and owner_overlay._dragging_uid > 0:
			var cell := Vector2i(int(event.position.x / CELL_SIZE), int(event.position.y / CELL_SIZE))
			if cell != owner_overlay._drag_hover_cell:
				owner_overlay._drag_hover_cell = cell
				queue_redraw()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 8)
	margin.add_child(root_vbox)

	var hdr_row := HBoxContainer.new()
	var title := Label.new()
	title.text = "=== BACKPACK & GEAR ==="
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	hdr_row.add_child(title)

	var auto_btn := Button.new()
	auto_btn.text = "[AUTO-PACK]"
	auto_btn.custom_minimum_size = Vector2(114, 48)
	auto_btn.pressed.connect(_on_auto_pack)
	hdr_row.add_child(auto_btn)

	var close_btn := Button.new()
	close_btn.text = "[X]"
	close_btn.custom_minimum_size = Vector2(54, 48)
	close_btn.pressed.connect(_on_close)
	hdr_row.add_child(close_btn)
	root_vbox.add_child(hdr_row)

	var eq_row := HBoxContainer.new()
	eq_row.add_theme_constant_override("separation", 6)
	for slot_key in ["weapon", "armour", "trinket_1", "trinket_2"]:
		var b := Button.new()
		b.custom_minimum_size = Vector2(0, 52)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(_on_eq_slot_pressed.bind(slot_key))
		eq_row.add_child(b)
		_eq_buttons[slot_key] = b
	root_vbox.add_child(eq_row)

	var mid_row := HBoxContainer.new()
	mid_row.add_theme_constant_override("separation", 10)
	_bag_canvas = BagGridCanvas.new(self)
	mid_row.add_child(_bag_canvas)

	var qs_col := VBoxContainer.new()
	qs_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qs_col.add_theme_constant_override("separation", 6)
	var qs_hdr := Label.new()
	qs_hdr.text = "+--QUICK--+"
	qs_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	qs_col.add_child(qs_hdr)
	for i in range(4):
		var qb := Button.new()
		qb.custom_minimum_size = Vector2(0, 50)
		qb.add_theme_font_size_override("font_size", 12)
		qb.pressed.connect(_on_quick_slot_pressed.bind(i))
		qs_col.add_child(qb)
		_qs_buttons.append(qb)

	_stats_label = Label.new()
	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_stats_label.add_theme_font_size_override("font_size", 12)
	qs_col.add_child(_stats_label)
	mid_row.add_child(qs_col)
	root_vbox.add_child(mid_row)

	var detail_panel := PanelContainer.new()
	detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var dp_vbox := VBoxContainer.new()
	dp_vbox.add_theme_constant_override("separation", 4)
	detail_panel.add_child(dp_vbox)

	_detail_title = Label.new()
	_detail_title.text = "> Tap item to inspect (2x tap = rotate)"
	_detail_title.add_theme_font_size_override("font_size", 15)
	dp_vbox.add_child(_detail_title)

	_detail_body = Label.new()
	_detail_body.autowrap_mode = TextServer.AUTOWRAP_WORD
	_detail_body.add_theme_font_size_override("font_size", 13)
	dp_vbox.add_child(_detail_body)

	_synergy_label = Label.new()
	_synergy_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_synergy_label.add_theme_font_size_override("font_size", 12)
	dp_vbox.add_child(_synergy_label)
	root_vbox.add_child(detail_panel)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 4)
	_btn_rotate = _make_act_btn("[ROT]", _on_rotate)
	_btn_equip = _make_act_btn("[EQP]", _on_equip)
	_btn_quick = _make_act_btn("[QCK]", _on_quick)
	_btn_use = _make_act_btn("[USE]", _on_use)
	_btn_drop = _make_act_btn("[DRP]", _on_drop)
	for b in [_btn_rotate, _btn_equip, _btn_quick, _btn_use, _btn_drop]:
		act_row.add_child(b)
	root_vbox.add_child(act_row)

	refresh()


func _make_act_btn(txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(0, 50)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b


func refresh() -> void:
	if GameSession.world == null:
		return
	var p := GameSession.world.player

	var slot_titles := {"weapon": "WPN", "armour": "ARM", "trinket_1": "TR1", "trinket_2": "TR2"}
	for sk in slot_titles.keys():
		var b: Button = _eq_buttons[sk]
		var eq: ItemInstance = p.equipment.get(sk, null)
		b.text = "[%s]\n%s" % [slot_titles[sk], eq.get_display_name().substr(0, 10) if eq != null else "--"]

	for i in range(4):
		var q: ItemInstance = p.quick_slots[i]
		_qs_buttons[i].text = "[%d] %s" % [i + 1, q.get_display_name().substr(0, 10) if q != null else "--"]

	_stats_label.text = "PWR:%d ACC:%d\nARM:%d EVA:%d\nCRT:%d%% SPD:%d" % [
		int(round(p.stats.get_stat("power", 0))),
		int(round(p.stats.get_stat("accuracy", 0))),
		int(round(p.stats.get_stat("armour", 0))),
		int(round(p.stats.get_stat("evasion", 0))),
		int(round(p.stats.get_stat("crit_chance", 5))),
		p.get_speed(),
	]

	if p.inventory.active_synergies.is_empty():
		_synergy_label.text = "SYNERGY: Place matching tags adjacent for [*] bonuses."
	else:
		_synergy_label.text = "ACTIVE SYNERGIES:\n * " + "\n * ".join(p.inventory.active_synergies)

	var sel_item: ItemInstance = null
	if _selected_uid > 0:
		sel_item = p.inventory.items_by_uid.get(_selected_uid, null)
	elif not _selected_eq_slot.is_empty():
		sel_item = p.equipment.get(_selected_eq_slot, null)

	if sel_item != null:
		_detail_title.text = "> " + sel_item.get_display_name()
		_detail_body.text = sel_item.describe_stats()
		var in_bag := _selected_uid > 0
		_btn_rotate.disabled = not in_bag
		_btn_equip.disabled = not in_bag or (sel_item.slot != "weapon" and sel_item.slot != "armour" and sel_item.slot != "trinket")
		_btn_quick.disabled = not in_bag or sel_item.category != "consumable"
		_btn_use.disabled = not in_bag or sel_item.category != "consumable"
		_btn_drop.disabled = not in_bag and _selected_eq_slot.is_empty()
		if not _selected_eq_slot.is_empty():
			_btn_equip.text = "[UNEQ]"
			_btn_equip.disabled = false
		else:
			_btn_equip.text = "[EQP]"
	else:
		_detail_title.text = "> Tap item to inspect (drag=move, 2x tap=rotate)"
		_detail_body.text = ""
		_btn_rotate.disabled = true
		_btn_equip.disabled = true
		_btn_equip.text = "[EQP]"
		_btn_quick.disabled = true
		_btn_use.disabled = true
		_btn_drop.disabled = true

	_bag_canvas.queue_redraw()


func _on_eq_slot_pressed(slot_key: String) -> void:
	_selected_uid = -1
	_selected_eq_slot = slot_key
	refresh()


func _on_quick_slot_pressed(idx: int) -> void:
	if GameSession.world == null:
		return
	var q: ItemInstance = GameSession.world.player.quick_slots[idx]
	if q != null:
		GameSession.submit_command(GameCommands.use_item(q.uid))
		AudioBus.play_sfx("pickup")
		item_used_in_dungeon.emit()
		closed.emit()
		queue_free()


func _on_rotate() -> void:
	if _selected_uid > 0:
		GameSession.submit_command(GameCommands.rotate_bag_item(_selected_uid))
		AudioBus.play_sfx("step")
		refresh()


func _on_equip() -> void:
	if not _selected_eq_slot.is_empty():
		GameSession.submit_command(GameCommands.unequip(_selected_eq_slot))
		_selected_eq_slot = ""
		AudioBus.play_sfx("pickup")
		refresh()
		return
	if _selected_uid > 0:
		GameSession.submit_command(GameCommands.equip(_selected_uid))
		_selected_uid = -1
		AudioBus.play_sfx("pickup")
		refresh()


func _on_quick() -> void:
	if _selected_uid <= 0 or GameSession.world == null:
		return
	var target_qi := 0
	for i in range(4):
		if GameSession.world.player.quick_slots[i] == null:
			target_qi = i
			break
	GameSession.submit_command(GameCommands.assign_quick_slot(_selected_uid, target_qi))
	_selected_uid = -1
	AudioBus.play_sfx("pickup")
	refresh()


func _on_use() -> void:
	if _selected_uid <= 0:
		return
	GameSession.submit_command(GameCommands.use_item(_selected_uid))
	AudioBus.play_sfx("pickup")
	item_used_in_dungeon.emit()
	closed.emit()
	queue_free()


func _on_drop() -> void:
	if _selected_uid > 0:
		GameSession.submit_command(GameCommands.drop_item(_selected_uid))
		_selected_uid = -1
		refresh()


func _on_auto_pack() -> void:
	if GameSession.world != null:
		GameSession.world.player.inventory.auto_arrange()
		GameSession.world.player.recompute_all_modifiers()
		AudioBus.play_sfx("step")
		refresh()


func _on_close() -> void:
	closed.emit()
	queue_free()
