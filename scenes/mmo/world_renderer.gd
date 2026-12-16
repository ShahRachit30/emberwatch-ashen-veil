class_name WorldRenderer
extends SubViewportContainer

## Renders the pixel-art 2D dungeon/zone world, entities, telegraphs, VFX, and camera light.

const TILE_PX := MMOZoneBuilder.TILE_PX

var built_zones: Dictionary = {}
var current_zone_id: String = "emberwatch_hub"
var local_peer_id: int = 1
var local_time: float = 0.0

var parsed_players: Array[MMOPlayerState] = []
var parsed_monsters: Array[MMOMonsterState] = []
var parsed_projectiles: Array[MMOProjectileState] = []
var parsed_telegraphs: Array[MMOTelegraphState] = []
var parsed_loot_bags: Array[MMOLootBagState] = []

var _vfx_list: Array = []
var _popups: Array = []

var _tiles_tex: Texture2D
var _chars_tex: Texture2D
var _mobs_tex: Texture2D

var _world_viewport: SubViewport
var _world_root: Node2D
var _canvas_mod: CanvasModulate
var _world_canvas: WorldCanvas
var _camera: Camera2D
var _player_light: PointLight2D


class WorldCanvas extends Node2D:
	var owner_ren: WorldRenderer
	var font: Font

	func _init(r: WorldRenderer) -> void:
		owner_ren = r
		font = ThemeDB.fallback_font

	func _draw() -> void:
		var zdata: Dictionary = owner_ren.built_zones.get(owner_ren.current_zone_id, {})
		if zdata.is_empty():
			return
		var w: int = int(zdata["width"])
		var h: int = int(zdata["height"])
		var grid: PackedInt32Array = zdata["grid"]
		var zdef: Dictionary = zdata["def"]
		var floor_style := str(zdef.get("floor_style", "cobble"))
		var wall_style := str(zdef.get("wall_style", "citadel"))

		var floor_col_idx := 1
		if floor_style == "crypt": floor_col_idx = 2
		elif floor_style == "fungal": floor_col_idx = 3
		elif floor_style == "obsidian": floor_col_idx = 4

		var wall_col_idx := 0
		if wall_style == "ruin": wall_col_idx = 1
		elif wall_style == "moss": wall_col_idx = 2
		elif wall_style == "obsidian": wall_col_idx = 3

		var cam_pos := owner_ren._camera.position
		var cx := int(cam_pos.x / TILE_PX)
		var cy := int(cam_pos.y / TILE_PX)
		var min_x := maxi(0, cx - 18)
		var max_x := mini(w - 1, cx + 18)
		var min_y := maxi(0, cy - 12)
		var max_y := mini(h - 1, cy + 12)

		var ttex := owner_ren._tiles_tex
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var kind: int = grid[y * w + x]
				var dst := Rect2(x * TILE_PX, y * TILE_PX, TILE_PX, TILE_PX)
				var f_idx := floor_col_idx
				if kind == MMOZoneBuilder.TileKind.ROAD:
					f_idx = 6
				elif kind == MMOZoneBuilder.TileKind.CARPET:
					f_idx = 7
				elif kind == MMOZoneBuilder.TileKind.WATER:
					f_idx = 5
				draw_texture_rect_region(ttex, dst, Rect2(f_idx * 16, 0, 16, 16))

				match kind:
					MMOZoneBuilder.TileKind.WALL:
						draw_texture_rect_region(ttex, dst, Rect2(wall_col_idx * 16, 16, 16, 16))
					MMOZoneBuilder.TileKind.PILLAR:
						draw_texture_rect_region(ttex, dst, Rect2(4 * 16, 16, 16, 16))
					MMOZoneBuilder.TileKind.BRAZIER:
						draw_texture_rect_region(ttex, dst, Rect2(5 * 16, 16, 16, 16))
					MMOZoneBuilder.TileKind.PORTAL:
						var pulse := 0.8 + sin(owner_ren.local_time * 5.0) * 0.2
						draw_texture_rect_region(ttex, dst, Rect2(6 * 16, 16, 16, 16), Color(1, 1, 1, pulse))
					MMOZoneBuilder.TileKind.ANVIL:
						draw_texture_rect_region(ttex, dst, Rect2(1 * 16, 32, 16, 16))
					MMOZoneBuilder.TileKind.QUEST_BOARD:
						draw_texture_rect_region(ttex, dst, Rect2(2 * 16, 32, 16, 16))

		for pt_v in zdef.get("portals", []):
			var pt: Dictionary = pt_v
			var pp: Array = pt["pos"]
			var ppos := Vector2(float(pp[0]) * TILE_PX + 12.0, float(pp[1]) * TILE_PX - 4.0)
			draw_string(font, ppos + Vector2(-48, 0), str(pt.get("label", "Portal")), HORIZONTAL_ALIGNMENT_CENTER, 120, 9, Color(0.65, 0.92, 1.0, 0.95))

		for tg in owner_ren.parsed_telegraphs:
			var col := Color.from_string(tg.color, Color.RED)
			draw_circle(tg.pos, tg.radius, Color(col.r, col.g, col.b, 0.16))
			draw_circle(tg.pos, tg.radius * tg.pct, Color(col.r, col.g, col.b, 0.26))
			draw_arc(tg.pos, tg.radius, 0.0, TAU, 28, col, 1.5)

		for bag in owner_ren.parsed_loot_bags:
			var dst := Rect2(bag.pos.x - 10, bag.pos.y - 10, 20, 20)
			draw_texture_rect_region(ttex, dst, Rect2(0, 32, 16, 16))
			if bag.has_item:
				draw_circle(bag.pos + Vector2(0, -10), 2.5, Color(1.0, 0.85, 0.35, 0.95))

		for npc_v in zdef.get("npcs", []):
			var npc: Dictionary = npc_v
			var np: Array = npc["pos"]
			var npos := Vector2((float(np[0]) + 0.5) * TILE_PX, (float(np[1]) + 0.5) * TILE_PX)
			var n_idx := 0 if str(npc["role"]) == "quest" else (1 if str(npc["role"]) == "vendor" else 2)
			var frame := n_idx * 2 + (int(owner_ren.local_time * 2.0) % 2)
			draw_texture_rect_region(owner_ren._chars_tex, Rect2(npos.x - 12, npos.y - 15, 24, 24), Rect2(frame * 24, 4 * 24, 24, 24))
			draw_string(font, npos + Vector2(-48, -18), str(npc["name"]), HORIZONTAL_ALIGNMENT_CENTER, 96, 8, Color(0.98, 0.88, 0.45, 1.0))
			draw_string(font, npos + Vector2(-48, -10), "<%s>" % str(npc["title"]), HORIZONTAL_ALIGNMENT_CENTER, 96, 7, Color(0.76, 0.76, 0.72, 0.9))

		for m in owner_ren.parsed_monsters:
			var flip: bool = m.facing < 0
			var sz: float = 34.0 if m.is_boss else (28.0 if m.is_elite else 24.0)
			var spr := _mob_sprite_coord(m.def_id, int(m.anim_t) % 2)
			var dst := Rect2(m.pos.x - sz * 0.5, m.pos.y - sz * 0.65, sz, sz)
			if flip:
				dst = Rect2(m.pos.x + sz * 0.5, m.pos.y - sz * 0.65, -sz, sz)
			draw_texture_rect_region(owner_ren._mobs_tex, dst, Rect2(spr.x * 24, spr.y * 24, 24, 24))
			var bar_w: float = 36.0 if m.is_boss else 24.0
			var hp_pct := clampf(float(m.hp) / maxf(1.0, float(m.max_hp)), 0.0, 1.0)
			var bx := m.pos.x - bar_w * 0.5
			var by := m.pos.y - sz * 0.65 - 6.0
			draw_rect(Rect2(bx, by, bar_w, 3.5), Color(0.08, 0.08, 0.10, 0.9), true)
			draw_rect(Rect2(bx, by, bar_w * hp_pct, 3.5), Color(0.95, 0.75, 0.22) if m.is_boss else Color(0.88, 0.24, 0.24), true)
			var n_col := Color(1.0, 0.86, 0.35) if m.is_boss else (Color(0.98, 0.52, 0.36) if m.is_elite else Color(0.92, 0.88, 0.85))
			draw_string(font, Vector2(m.pos.x - 50, by - 2), m.monster_name, HORIZONTAL_ALIGNMENT_CENTER, 100, 8, n_col)
			if m.cast_pct > 0.01:
				draw_rect(Rect2(bx, by + 4.5, bar_w, 3.0), Color(0.1, 0.1, 0.1, 0.9), true)
				draw_rect(Rect2(bx, by + 4.5, bar_w * m.cast_pct, 3.0), Color(1.0, 0.55, 0.15), true)

		for p in owner_ren.parsed_players:
			if not p.alive:
				continue
			var flip: bool = p.facing < 0
			var row := _class_row(p.class_id)
			var col_f := 0
			if p.attack_anim > 0.0:
				col_f = 6 + (int(p.anim_t * 2.0) % 2)
			elif p.moving:
				col_f = 2 + (int(p.anim_t) % 4)
			else:
				col_f = int(p.anim_t) % 2
			var dst := Rect2(p.pos.x - 12, p.pos.y - 16, 24, 24)
			if flip:
				dst = Rect2(p.pos.x + 12, p.pos.y - 16, -24, 24)
			if p.is_ai:
				draw_texture_rect_region(owner_ren._chars_tex, dst, Rect2((6 + (int(p.anim_t) % 2)) * 24, 4 * 24, 24, 24))
			else:
				draw_texture_rect_region(owner_ren._chars_tex, dst, Rect2(col_f * 24, row * 24, 24, 24))

			var bar_w := 26.0
			var hp_pct := clampf(float(p.hp) / maxf(1.0, float(p.max_hp)), 0.0, 1.0)
			var bx := p.pos.x - bar_w * 0.5
			var by := p.pos.y - 22.0
			draw_rect(Rect2(bx, by, bar_w, 3.5), Color(0.08, 0.08, 0.1, 0.9), true)
			var is_local := p.peer_id == owner_ren.local_peer_id
			draw_rect(Rect2(bx, by, bar_w * hp_pct, 3.5), Color(0.28, 0.88, 0.42) if is_local else Color(0.35, 0.78, 0.96), true)
			draw_string(font, Vector2(p.pos.x - 50, by - 2), "[%d] %s" % [p.level, p.player_name], HORIZONTAL_ALIGNMENT_CENTER, 100, 8, Color(0.95, 0.96, 0.88))
			if p.cast_pct > 0.01:
				draw_rect(Rect2(bx, by + 4.5, bar_w, 3.0), Color(0.1, 0.1, 0.1, 0.9), true)
				draw_rect(Rect2(bx, by + 4.5, bar_w * p.cast_pct, 3.0), Color(0.35, 0.82, 1.0), true)

		for pr in owner_ren.parsed_projectiles:
			var pcol := Color.from_string(pr.color, Color.ORANGE)
			draw_circle(pr.pos, 4.0, pcol)
			draw_circle(pr.pos, 2.0, Color.WHITE)

		for v_v in owner_ren._vfx_list:
			var v: Dictionary = v_v
			var a := clampf(float(v["ttl"]) / float(v["max_ttl"]), 0.0, 1.0)
			var vcol := Color.from_string(str(v.get("color", "#ffd25a")), Color.YELLOW)
			vcol.a = a
			var kind := str(v["kind"])
			if kind == "ring":
				draw_arc(v["pos"], float(v["radius"]) * (1.1 - a * 0.4), 0.0, TAU, 28, vcol, 2.5)
			elif kind == "slash":
				var ang := float(v["angle"])
				draw_arc(v["pos"], 20.0, ang - 0.9, ang + 0.9, 12, vcol, 3.0)
			elif kind == "beam":
				draw_line(v["from"], v["to"], vcol, 2.5)
			elif kind == "dash":
				draw_circle(v["pos"], 10.0 * a, vcol)

		for pop_v in owner_ren._popups:
			var pop: Dictionary = pop_v
			var a := clampf(float(pop["ttl"]) / 0.85, 0.0, 1.0)
			var pcol: Color = pop["color"]
			pcol.a = a
			draw_string(font, pop["pos"], str(pop["text"]), HORIZONTAL_ALIGNMENT_CENTER, 80, 11, pcol)

	func _class_row(cid: String) -> int:
		match cid:
			"rogue": return 1
			"arcanist": return 2
			"berserker": return 3
			_: return 0

	func _mob_sprite_coord(def_id: String, anim_f: int) -> Vector2i:
		match def_id:
			"crypt_rat": return Vector2i(0 + anim_f, 0)
			"cobweb_spinner", "mycelial_lurker": return Vector2i(2 + anim_f, 0)
			"sepulchre_hound", "gloom_jackal", "abyss_hound": return Vector2i(4 + anim_f, 0)
			"hollow_thrall", "tomb_stalker", "crypt_vampire": return Vector2i(0 + anim_f, 1)
			"rusted_sentinel", "iron_golem_shard": return Vector2i(2 + anim_f, 1)
			"ossuary_brute", "sanctum_reaver": return Vector2i(4 + anim_f, 1)
			"slinger_goblin", "crossbow_ghoul", "dread_arbalester": return Vector2i(0 + anim_f, 2)
			"bone_acolyte", "plague_shaman", "void_cantor": return Vector2i(2 + anim_f, 2)
			"cinder_imp", "ash_cultist": return Vector2i(4 + anim_f, 2)
			"rot_warden_boss": return Vector2i(0 + anim_f, 3)
			"ashen_archon_boss": return Vector2i(2 + anim_f, 3)
			_: return Vector2i(4 + anim_f, 3)


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(p_built_zones: Dictionary) -> void:
	built_zones = p_built_zones
	_tiles_tex = _load_tex("res://assets/art/rpg_tiles.png")
	_chars_tex = _load_tex("res://assets/art/rpg_characters.png")
	_mobs_tex = _load_tex("res://assets/art/rpg_monsters.png")

	_world_viewport = SubViewport.new()
	_world_viewport.size = Vector2i(1280, 720)
	_world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_world_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	add_child(_world_viewport)

	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.04, 0.05, 1.0)
	bg.size = Vector2(4096, 4096)
	bg.position = Vector2(-512, -512)
	_world_viewport.add_child(bg)

	_world_root = Node2D.new()
	_world_viewport.add_child(_world_root)

	_canvas_mod = CanvasModulate.new()
	_canvas_mod.color = Color(0.72, 0.70, 0.68, 1.0)
	_world_root.add_child(_canvas_mod)

	_world_canvas = WorldCanvas.new(self)
	_world_root.add_child(_world_canvas)

	_player_light = PointLight2D.new()
	_player_light.texture = _build_torch_light()
	_player_light.texture_scale = 1.6
	_player_light.energy = 1.15
	_world_root.add_child(_player_light)

	_camera = Camera2D.new()
	_camera.enabled = true
	_camera.zoom = Vector2(2.0, 2.0)
	_world_root.add_child(_camera)


func apply_sampled_world(sampled: Dictionary, my_id: int, zone_id: String) -> void:
	local_peer_id = my_id
	if current_zone_id != zone_id:
		current_zone_id = zone_id
		var zdef: Dictionary = built_zones.get(current_zone_id, {}).get("def", {})
		if _canvas_mod != null:
			_canvas_mod.color = Color.from_string(str(zdef.get("ambient", "#908882")), Color(0.6, 0.6, 0.6))
	parsed_players = sampled["players"]
	parsed_monsters = sampled["monsters"]
	parsed_projectiles = sampled["projectiles"]
	parsed_telegraphs = sampled["telegraphs"]
	parsed_loot_bags = sampled["loot_bags"]


func apply_snapshot(snap: Dictionary, my_id: int) -> void:
	local_peer_id = my_id
	current_zone_id = str(snap.get("zone_id", current_zone_id))
	parsed_players.clear()
	for p_d in snap.get("players", []):
		parsed_players.append(MMOPlayerState.from_snapshot(p_d as Dictionary))
	parsed_monsters.clear()
	for m_d in snap.get("monsters", []):
		parsed_monsters.append(MMOMonsterState.from_snapshot(m_d as Dictionary))
	parsed_projectiles.clear()
	for pr_d in snap.get("projectiles", []):
		parsed_projectiles.append(MMOProjectileState.from_snapshot(pr_d as Dictionary))
	parsed_telegraphs.clear()
	for tg_d in snap.get("telegraphs", []):
		parsed_telegraphs.append(MMOTelegraphState.from_snapshot(tg_d as Dictionary))
	parsed_loot_bags.clear()
	for b_d in snap.get("loot_bags", []):
		parsed_loot_bags.append(MMOLootBagState.from_snapshot(b_d as Dictionary))

	var zdef: Dictionary = built_zones.get(current_zone_id, {}).get("def", {})
	if _canvas_mod != null:
		_canvas_mod.color = Color.from_string(str(zdef.get("ambient", "#908882")), Color(0.6, 0.6, 0.6))


func add_popup(pos: Vector2, text: String, col: Color, ttl: float) -> void:
	_popups.append({"pos": pos, "text": text, "color": col, "ttl": ttl})


func add_vfx(ev: Dictionary) -> void:
	var v: Dictionary = ev.duplicate(true)
	v["ttl"] = 0.24
	v["max_ttl"] = 0.24
	_vfx_list.append(v)


func step_render(delta: float, p_local_time: float, my_player: MMOPlayerState) -> void:
	local_time = p_local_time
	for i in range(_vfx_list.size() - 1, -1, -1):
		_vfx_list[i]["ttl"] = float(_vfx_list[i]["ttl"]) - delta
		if float(_vfx_list[i]["ttl"]) <= 0.0:
			_vfx_list.remove_at(i)
	for i in range(_popups.size() - 1, -1, -1):
		_popups[i]["ttl"] = float(_popups[i]["ttl"]) - delta
		_popups[i]["pos"] = (_popups[i]["pos"] as Vector2) + Vector2(0, -24.0 * delta)
		if float(_popups[i]["ttl"]) <= 0.0:
			_popups.remove_at(i)

	if my_player != null:
		_camera.position = _camera.position.lerp(my_player.pos, clampf(delta * 12.0, 0.0, 1.0))
		if _player_light != null:
			_player_light.position = my_player.pos
			_player_light.energy = 1.15 + sin(local_time * 8.0) * 0.05

	if _world_canvas != null:
		_world_canvas.queue_redraw()


func screen_to_world(mpos: Vector2, screen_size: Vector2) -> Vector2:
	if _world_viewport == null or _camera == null or screen_size.x <= 0.0 or screen_size.y <= 0.0:
		return Vector2.ZERO
	var vp_size := Vector2(_world_viewport.size)
	var normalized: Vector2 = mpos / screen_size
	var vp_pt: Vector2 = normalized * vp_size
	return _camera.position + (vp_pt - vp_size * 0.5) / _camera.zoom


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var t: Texture2D = ResourceLoader.load(path)
		if t != null:
			return t
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null:
		return ImageTexture.create_from_image(img)
	return ImageTexture.new()


func _build_torch_light() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1, 0.94, 0.80, 1.0), Color(0.95, 0.72, 0.42, 0.40), Color(0, 0, 0, 0)])
	grad.offsets = PackedFloat32Array([0.0, 0.48, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 256
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	return tex
