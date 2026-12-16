class_name MMOHud
extends Control

## Owns the MMO HUD layout, minimap, chat log, hotbar buttons, and Bag/NPC/Quest/Party modals.

signal cast_skill_requested(slot_idx: int)
signal dash_requested
signal potion_requested
signal interact_requested
signal chat_submitted(text: String)
signal inventory_action_requested(act: Dictionary)
signal npc_action_requested(act: Dictionary)
signal open_settings_requested
signal exit_to_title_requested

const TILE_PX := MMOZoneBuilder.TILE_PX

var built_zones: Dictionary = {}
var _chat_lines: Array[String] = []

var _unit_name_lbl: Label
var _unit_zone_lbl: Label
var _hp_bar: ProgressBar
var _hp_lbl: Label
var _mp_bar: ProgressBar
var _mp_lbl: Label
var _gold_lbl: Label
var _target_panel: PanelContainer
var _target_lbl: Label
var _target_hp: ProgressBar
var _target_cast_lbl: Label
var _minimap: MinimapCanvas
var _quest_hud_lbl: Label
var _chat_lbl: Label
var chat_input: LineEdit
var _xp_bar: ProgressBar
var _xp_lbl: Label
var _skill_buttons: Array[Button] = []
var _dash_btn: Button
var _pot_btn: Button
var _interact_btn: Button
var modal_layer: Control
var _dead_banner: Label


class MinimapCanvas extends Control:
	var owner_hud: MMOHud
	var zone_id: String = "emberwatch_hub"
	var local_peer_id: int = 1
	var players_arr: Array[MMOPlayerState] = []
	var monsters_arr: Array[MMOMonsterState] = []

	func _init(h: MMOHud) -> void:
		owner_hud = h
		custom_minimum_size = Vector2(180, 140)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.04, 0.06, 0.92), true)
		var zdata: Dictionary = owner_hud.built_zones.get(zone_id, {})
		if zdata.is_empty():
			return
		var w: int = int(zdata["width"])
		var h: int = int(zdata["height"])
		var grid: PackedInt32Array = zdata["grid"]
		var sx := size.x / float(w)
		var sy := size.y / float(h)

		for y in range(h):
			for x in range(w):
				var k: int = grid[y * w + x]
				if k == MMOZoneBuilder.TileKind.WALL:
					draw_rect(Rect2(x * sx, y * sy, sx + 0.5, sy + 0.5), Color(0.32, 0.31, 0.34, 1.0), true)
				elif k == MMOZoneBuilder.TileKind.PORTAL:
					draw_rect(Rect2(x * sx - 1, y * sy - 1, sx + 2, sy + 2), Color(0.35, 0.85, 1.0, 1.0), true)
				elif k == MMOZoneBuilder.TileKind.ROAD:
					draw_rect(Rect2(x * sx, y * sy, sx + 0.5, sy + 0.5), Color(0.18, 0.16, 0.14, 1.0), true)

		var zdef: Dictionary = zdata["def"]
		for npc_v in zdef.get("npcs", []):
			var npc: Dictionary = npc_v
			var np: Array = npc["pos"]
			draw_circle(Vector2(float(np[0]) * sx, float(np[1]) * sy), 3.0, Color(0.98, 0.84, 0.30))

		for m in monsters_arr:
			var mx: float = m.pos.x / TILE_PX * sx
			var my: float = m.pos.y / TILE_PX * sy
			if m.is_boss:
				draw_circle(Vector2(mx, my), 4.0, Color(1.0, 0.82, 0.20))
			else:
				draw_circle(Vector2(mx, my), 2.0, Color(0.92, 0.25, 0.25))

		for p in players_arr:
			if not p.alive:
				continue
			var px: float = p.pos.x / TILE_PX * sx
			var py: float = p.pos.y / TILE_PX * sy
			var is_me := p.peer_id == local_peer_id
			var col := Color.WHITE if is_me else (Color(0.45, 0.95, 0.55) if p.is_ai else Color(0.35, 0.82, 1.0))
			draw_circle(Vector2(px, py), 3.0 if is_me else 2.2, col)


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(p_built_zones: Dictionary) -> void:
	built_zones = p_built_zones
	_build_widgets()


func has_modal_open() -> bool:
	return modal_layer != null and modal_layer.get_child_count() > 0


func close_modals() -> void:
	if modal_layer == null:
		return
	for c in modal_layer.get_children():
		c.queue_free()


func push_chat(sender: String, text: String) -> void:
	_chat_lines.append("[%s] %s" % [sender, text])
	if _chat_lines.size() > 8:
		_chat_lines.pop_front()
	if _chat_lbl != null:
		_chat_lbl.text = "\n".join(_chat_lines)


func sync_state(
	zone_id: String,
	my_id: int,
	my_p: MMOPlayerState,
	players_arr: Array[MMOPlayerState],
	monsters_arr: Array[MMOMonsterState],
	me_data: Dictionary
) -> void:
	_minimap.zone_id = zone_id
	_minimap.local_peer_id = my_id
	_minimap.players_arr = players_arr
	_minimap.monsters_arr = monsters_arr
	_minimap.queue_redraw()

	var zdef: Dictionary = built_zones.get(zone_id, {}).get("def", {})
	if my_p != null:
		_unit_name_lbl.text = "%s  [Lv.%d %s]" % [my_p.player_name, my_p.level, my_p.class_id.capitalize()]
		_unit_zone_lbl.text = "%s — %s" % [str(zdef.get("name", "")), str(zdef.get("subtitle", ""))]
		_hp_bar.max_value = my_p.max_hp
		_hp_bar.value = my_p.hp
		_hp_lbl.text = "HP: %d / %d" % [my_p.hp, my_p.max_hp]
		_mp_bar.max_value = int(my_p.max_mana)
		_mp_bar.value = int(my_p.mana)
		_mp_lbl.text = "MP: %d / %d" % [int(my_p.mana), int(my_p.max_mana)]
		_dead_banner.visible = not my_p.alive

		var skills: Array = GameSession.data.skills_by_class.get(my_p.class_id, [])
		var cds: Array = me_data.get("cooldowns", [0, 0, 0, 0, 0])
		for i in range(mini(5, skills.size())):
			var sk: Dictionary = skills[i]
			var key := "LMB" if i == 0 else str(i)
			var cd := float(cds[i]) if i < cds.size() else 0.0
			var nm := str(sk["name"]).substr(0, 7)
			_skill_buttons[i].text = "%s\n%.1fs" % [key, cd] if cd > 0.05 else "%s\n%s" % [key, nm]
			_skill_buttons[i].disabled = cd > 0.05 or int(my_p.mana) < int(sk.get("mana_cost", 0))

	_gold_lbl.text = "Gold: %d  |  Gear +%d/+%d" % [int(me_data.get("gold", 0)), int(me_data.get("weapon_upgrade", 0)), int(me_data.get("armour_upgrade", 0))]
	_xp_bar.max_value = maxi(1, int(me_data.get("xp_to_next", 40)))
	_xp_bar.value = int(me_data.get("xp", 0))
	_xp_lbl.text = "XP %d / %d" % [int(me_data.get("xp", 0)), int(me_data.get("xp_to_next", 40))]

	var dcd := float(me_data.get("dash_cd", 0.0))
	_dash_btn.text = "SPC\n%.1fs" % dcd if dcd > 0.05 else "SPC\nDash"
	_dash_btn.disabled = dcd > 0.05

	var qs: Dictionary = me_data.get("quests", {})
	var qlines: Array[String] = []
	for qid_v in qs.keys():
		var qid: String = str(qid_v)
		var st: Dictionary = qs[qid]
		var status := str(st.get("status", ""))
		if status == "active" or status == "ready":
			var qdef: Dictionary = GameSession.data.quests.get(qid, {})
			var mark := "[DONE]" if status == "ready" else "%d/%d" % [int(st.get("count", 0)), int(qdef.get("required_count", 1))]
			qlines.append("• %s: %s" % [str(qdef.get("title", qid)), mark])
	_quest_hud_lbl.text = "\n".join(qlines) if not qlines.is_empty() else "Speak to Marshal Vance in Emberwatch for quests."

	var boss_or_near: MMOMonsterState = null
	var best_d := 200.0
	if my_p != null:
		for m in monsters_arr:
			if m.is_boss:
				boss_or_near = m
				break
			var d: float = (m.pos - my_p.pos).length()
			if d < best_d:
				best_d = d
				boss_or_near = m
	if boss_or_near == null:
		_target_panel.visible = false
	else:
		_target_panel.visible = true
		_target_lbl.text = "%s (%d/%d)" % [boss_or_near.monster_name, boss_or_near.hp, boss_or_near.max_hp]
		_target_hp.max_value = boss_or_near.max_hp
		_target_hp.value = boss_or_near.hp
		_target_cast_lbl.text = "Casting: %s..." % boss_or_near.cast_name if not boss_or_near.cast_name.is_empty() else ""


func open_inventory_modal(me_data: Dictionary) -> void:
	MMOModals.open_inventory_modal(self, me_data)


func open_npc_modal(role: String, npc_name: String, me_data: Dictionary, allow_actions: bool = true) -> void:
	MMOModals.open_npc_modal(self, role, npc_name, me_data, allow_actions)


func open_party_modal(zone_id: String, players_arr: Array[MMOPlayerState], me_data: Dictionary) -> void:
	MMOModals.open_party_modal(self, zone_id, players_arr, me_data)


func _build_widgets() -> void:
	var unit_panel := PanelContainer.new()
	unit_panel.position = Vector2(12, 12)
	unit_panel.custom_minimum_size = Vector2(290, 118)
	var uv := VBoxContainer.new()
	uv.add_theme_constant_override("separation", 4)
	unit_panel.add_child(uv)
	_unit_name_lbl = Label.new()
	_unit_name_lbl.add_theme_font_size_override("font_size", 15)
	_unit_zone_lbl = Label.new()
	_unit_zone_lbl.add_theme_font_size_override("font_size", 12)
	_unit_zone_lbl.add_theme_color_override("font_color", Color(0.85, 0.78, 0.56))
	_hp_lbl = Label.new()
	_hp_lbl.add_theme_font_size_override("font_size", 11)
	_hp_bar = ProgressBar.new()
	_hp_bar.show_percentage = false
	_hp_bar.custom_minimum_size = Vector2(0, 14)
	_mp_lbl = Label.new()
	_mp_lbl.add_theme_font_size_override("font_size", 11)
	_mp_bar = ProgressBar.new()
	_mp_bar.show_percentage = false
	_mp_bar.custom_minimum_size = Vector2(0, 12)
	_gold_lbl = Label.new()
	_gold_lbl.add_theme_font_size_override("font_size", 12)
	_gold_lbl.add_theme_color_override("font_color", Color(0.98, 0.85, 0.38))
	for n in [_unit_name_lbl, _unit_zone_lbl, _hp_lbl, _hp_bar, _mp_lbl, _mp_bar, _gold_lbl]:
		uv.add_child(n)
	add_child(unit_panel)

	_target_panel = PanelContainer.new()
	_target_panel.visible = false
	_target_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_target_panel.offset_left = -190
	_target_panel.offset_right = 190
	_target_panel.offset_top = 30
	_target_panel.offset_bottom = 104
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 3)
	_target_panel.add_child(tv)
	_target_lbl = Label.new()
	_target_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_hp = ProgressBar.new()
	_target_hp.show_percentage = false
	_target_hp.custom_minimum_size = Vector2(0, 14)
	_target_cast_lbl = Label.new()
	_target_cast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_target_cast_lbl.add_theme_font_size_override("font_size", 11)
	_target_cast_lbl.add_theme_color_override("font_color", Color(1.0, 0.72, 0.30))
	tv.add_child(_target_lbl)
	tv.add_child(_target_hp)
	tv.add_child(_target_cast_lbl)
	add_child(_target_panel)

	var map_panel := PanelContainer.new()
	map_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	map_panel.offset_left = -210
	map_panel.offset_right = -12
	map_panel.offset_top = 12
	map_panel.offset_bottom = 264
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 6)
	map_panel.add_child(mv)
	_minimap = MinimapCanvas.new(self)
	mv.add_child(_minimap)
	_quest_hud_lbl = Label.new()
	_quest_hud_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_quest_hud_lbl.add_theme_font_size_override("font_size", 11)
	mv.add_child(_quest_hud_lbl)
	add_child(map_panel)

	var chat_panel := PanelContainer.new()
	chat_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	chat_panel.offset_left = 12
	chat_panel.offset_right = 340
	chat_panel.offset_top = -175
	chat_panel.offset_bottom = -12
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 4)
	chat_panel.add_child(cv)
	_chat_lbl = Label.new()
	_chat_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_chat_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	_chat_lbl.clip_text = true
	_chat_lbl.add_theme_font_size_override("font_size", 11)
	cv.add_child(_chat_lbl)
	chat_input = LineEdit.new()
	chat_input.placeholder_text = "Press Enter to chat..."
	chat_input.custom_minimum_size = Vector2(0, 32)
	chat_input.text_submitted.connect(func(txt: String) -> void:
		chat_input.text = ""
		chat_input.release_focus()
		if not txt.strip_edges().is_empty():
			chat_submitted.emit(txt)
	)
	cv.add_child(chat_input)
	add_child(chat_panel)

	var hotbar_panel := PanelContainer.new()
	hotbar_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hotbar_panel.offset_left = -280
	hotbar_panel.offset_right = 280
	hotbar_panel.offset_top = -104
	hotbar_panel.offset_bottom = -12
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	hotbar_panel.add_child(hv)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 5)
	for i in range(5):
		var sb := Button.new()
		sb.custom_minimum_size = Vector2(62, 50)
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.add_theme_font_size_override("font_size", 11)
		sb.pressed.connect(func() -> void: cast_skill_requested.emit(i))
		btn_row.add_child(sb)
		_skill_buttons.append(sb)

	_dash_btn = Button.new()
	_dash_btn.text = "SPC\nDash"
	_dash_btn.custom_minimum_size = Vector2(56, 50)
	_dash_btn.add_theme_font_size_override("font_size", 11)
	_dash_btn.pressed.connect(func() -> void: dash_requested.emit())
	btn_row.add_child(_dash_btn)

	_pot_btn = Button.new()
	_pot_btn.text = "Q\nHeal"
	_pot_btn.custom_minimum_size = Vector2(56, 50)
	_pot_btn.add_theme_font_size_override("font_size", 11)
	_pot_btn.pressed.connect(func() -> void: potion_requested.emit())
	btn_row.add_child(_pot_btn)

	_interact_btn = Button.new()
	_interact_btn.text = "F\nAct"
	_interact_btn.custom_minimum_size = Vector2(56, 50)
	_interact_btn.add_theme_font_size_override("font_size", 11)
	_interact_btn.pressed.connect(func() -> void: interact_requested.emit())
	btn_row.add_child(_interact_btn)

	hv.add_child(btn_row)
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.custom_minimum_size = Vector2(0, 12)
	_xp_lbl = Label.new()
	_xp_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_xp_lbl.add_theme_font_size_override("font_size", 10)
	_xp_bar.add_child(_xp_lbl)
	_xp_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hv.add_child(_xp_bar)
	add_child(hotbar_panel)

	var menu_panel := PanelContainer.new()
	menu_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	menu_panel.offset_left = -310
	menu_panel.offset_right = -12
	menu_panel.offset_top = -66
	menu_panel.offset_bottom = -12
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 6)
	menu_panel.add_child(mrow)
	var bag_btn := Button.new()
	bag_btn.text = "Bag [I]"
	bag_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_btn.add_theme_font_size_override("font_size", 12)
	bag_btn.pressed.connect(func() -> void: get_parent().call("_open_inventory_modal"))
	mrow.add_child(bag_btn)
	var quest_btn := Button.new()
	quest_btn.text = "Quests [L]"
	quest_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quest_btn.add_theme_font_size_override("font_size", 12)
	quest_btn.pressed.connect(func() -> void: get_parent().call("_open_quest_modal"))
	mrow.add_child(quest_btn)
	var party_btn := Button.new()
	party_btn.text = "Online [P]"
	party_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_btn.add_theme_font_size_override("font_size", 12)
	party_btn.pressed.connect(func() -> void: get_parent().call("_open_party_modal"))
	mrow.add_child(party_btn)
	var menu_btn := Button.new()
	menu_btn.text = "Menu"
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.add_theme_font_size_override("font_size", 12)
	menu_btn.pressed.connect(func() -> void: open_settings_requested.emit())
	mrow.add_child(menu_btn)
	add_child(menu_panel)

	var brand_lbl := Label.new()
	brand_lbl.text = "EMBERWATCH: ASHEN VEIL"
	brand_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand_lbl.set_anchors_preset(Control.PRESET_CENTER_TOP)
	brand_lbl.offset_left = -220
	brand_lbl.offset_right = 220
	brand_lbl.offset_top = 6
	brand_lbl.offset_bottom = 26
	brand_lbl.add_theme_font_override("font", DungeonTheme.get_title_font())
	brand_lbl.add_theme_font_size_override("font_size", 14)
	brand_lbl.add_theme_color_override("font_color", Color(0.95, 0.85, 0.58, 0.72))
	brand_lbl.add_theme_color_override("font_shadow_color", Color(0.03, 0.03, 0.04, 0.9))
	brand_lbl.add_theme_constant_override("shadow_offset_x", 2)
	brand_lbl.add_theme_constant_override("shadow_offset_y", 2)
	add_child(brand_lbl)

	_dead_banner = Label.new()
	_dead_banner.visible = false
	_dead_banner.text = "YOU HAVE FALLEN - RESPAWNING AT EMBERWATCH"
	_dead_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dead_banner.add_theme_font_override("font", DungeonTheme.get_title_font())
	_dead_banner.add_theme_font_size_override("font_size", 21)
	_dead_banner.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
	_dead_banner.add_theme_color_override("font_shadow_color", Color(0.03, 0.02, 0.02, 0.95))
	_dead_banner.add_theme_constant_override("shadow_offset_x", 3)
	_dead_banner.add_theme_constant_override("shadow_offset_y", 3)
	_dead_banner.set_anchors_preset(Control.PRESET_CENTER)
	_dead_banner.offset_left = -420
	_dead_banner.offset_right = 420
	add_child(_dead_banner)

	modal_layer = Control.new()
	modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(modal_layer)
