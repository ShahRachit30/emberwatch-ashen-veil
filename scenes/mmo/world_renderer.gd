class_name WorldRenderer
extends SubViewportContainer

## Renders the 2D zone via cached TileMapLayers, pooled Sprite2Ds, and an overlay canvas for bars/VFX.

const TILE_PX := MMOZoneBuilder.TILE_PX

var built_zones: Dictionary = {}
var current_zone_id: String = "emberwatch_hub"
var _tilemap_zone_id: String = ""
var local_peer_id: int = 1
var local_time: float = 0.0

var parsed_players: Array[MMOPlayerState] = []
var parsed_monsters: Array[MMOMonsterState] = []
var parsed_projectiles: Array[MMOProjectileState] = []
var parsed_telegraphs: Array[MMOTelegraphState] = []
var parsed_loot_bags: Array[MMOLootBagState] = []

var _vfx_list: Array = []
var _popups: Array = []
var _shake_timer: float = 0.0
var _shake_strength: float = 0.0
var _hit_stop_timer: float = 0.0

var _tiles_tex: Texture2D
var _chars_tex: Texture2D
var _mobs_tex: Texture2D

var _world_viewport: SubViewport
var _world_root: Node2D
var _canvas_mod: CanvasModulate
var _floor_tilemap: TileMapLayer
var _prop_tilemap: TileMapLayer
var _entities_root: Node2D
var _sprite_pool: Array[Sprite2D] = []
var _overlay_canvas: OverlayCanvas
var _camera: Camera2D
var _player_light: PointLight2D


class OverlayCanvas extends Node2D:
	var owner_ren: WorldRenderer
	var font: Font

	func _init(r: WorldRenderer) -> void:
		owner_ren = r
		font = ThemeDB.fallback_font

	func _draw() -> void:
		var zdata: Dictionary = owner_ren.built_zones.get(owner_ren.current_zone_id, {})
		if zdata.is_empty():
			return
		var zdef: Dictionary = zdata["def"]

		for pt_v in zdef.get("portals", []):
			var pt: Dictionary = pt_v
			var pp: Array = pt["pos"]
			var ppos := Vector2(float(pp[0]) * TILE_PX + 12.0, float(pp[1]) * TILE_PX - 4.0)
			draw_string(font, ppos + Vector2(-48, 0), str(pt.get("label", "Portal")), HORIZONTAL_ALIGNMENT_CENTER, 120, 9, Color(0.65, 0.92, 1.0, 0.95))

		var pal: Dictionary = SettingsService.get_accessibility_palette()
		for tg in owner_ren.parsed_telegraphs:
			var col: Color = (pal["telegraph_ally"] as Color) if tg.is_player else (pal["telegraph_enemy"] as Color)
			var pulse := 0.22 + (0.0 if SettingsService.reduce_flashing else 0.14 * sin(owner_ren.local_time * 14.0))
			draw_circle(tg.pos, tg.radius, Color(col.r, col.g, col.b, 0.16))
			draw_circle(tg.pos, tg.radius * tg.pct, Color(col.r, col.g, col.b, pulse + 0.18))
			draw_arc(tg.pos, tg.radius, 0.0, TAU, 32, col, 2.2)
			draw_arc(tg.pos, tg.radius * tg.pct, 0.0, TAU * maxf(0.15, tg.pct), 24, Color(1.0, 0.92, 0.65, 0.85), 1.8)
			# Shape/symbol cue so colour is never the sole indicator
			if tg.is_player:
				draw_line(tg.pos + Vector2(-6, 0), tg.pos + Vector2(6, 0), col, 2.0)
				draw_line(tg.pos + Vector2(0, -6), tg.pos + Vector2(0, 6), col, 2.0)
			else:
				var xr: float = tg.radius * 0.32
				draw_line(tg.pos + Vector2(-xr, -xr), tg.pos + Vector2(xr, xr), Color(col.r, col.g, col.b, 0.65), 1.6)
				draw_line(tg.pos + Vector2(xr, -xr), tg.pos + Vector2(-xr, xr), Color(col.r, col.g, col.b, 0.65), 1.6)
			draw_string(font, tg.pos + Vector2(-10, 4), "+" if tg.is_player else "!", HORIZONTAL_ALIGNMENT_CENTER, 20, 12, Color(1.0, 0.95, 0.55, 0.95))

		for bag in owner_ren.parsed_loot_bags:
			if bag.has_item:
				draw_circle(bag.pos + Vector2(0, -10), 2.5, Color(1.0, 0.85, 0.35, 0.95))

		for npc_v in zdef.get("npcs", []):
			var npc: Dictionary = npc_v
			var np: Array = npc["pos"]
			var npos := Vector2((float(np[0]) + 0.5) * TILE_PX, (float(np[1]) + 0.5) * TILE_PX)
			draw_string(font, npos + Vector2(-48, -18), str(npc["name"]), HORIZONTAL_ALIGNMENT_CENTER, 96, 8, Color(0.98, 0.88, 0.45, 1.0))
			draw_string(font, npos + Vector2(-48, -10), "<%s>" % str(npc["title"]), HORIZONTAL_ALIGNMENT_CENTER, 96, 7, Color(0.76, 0.76, 0.72, 0.9))

		for m in owner_ren.parsed_monsters:
			var sz: float = 34.0 if m.is_boss else (28.0 if m.is_elite else 24.0)
			var bar_w: float = 36.0 if m.is_boss else 24.0
			var hp_pct := clampf(float(m.hp) / maxf(1.0, float(m.max_hp)), 0.0, 1.0)
			var bx := m.pos.x - bar_w * 0.5
			var by := m.pos.y - sz * 0.65 - 6.0
			draw_rect(Rect2(bx, by, bar_w, 3.5), Color(0.08, 0.08, 0.10, 0.9), true)
			var m_col: Color = (pal["hp_boss"] as Color) if m.is_boss else (pal["hp_enemy"] as Color)
			draw_rect(Rect2(bx, by, bar_w * hp_pct, 3.5), m_col, true)
			var prefix: String = str(pal["boss_marker"]) + " " if m.is_boss else (str(pal["enemy_marker"]) + " " if m.is_elite else "")
			var n_col := (pal["hp_boss"] as Color) if m.is_boss else (Color(0.98, 0.68, 0.36) if m.is_elite else Color(0.92, 0.88, 0.85))
			draw_string(font, Vector2(m.pos.x - 54, by - 2), prefix + m.monster_name, HORIZONTAL_ALIGNMENT_CENTER, 108, 8, n_col)
			if m.cast_pct > 0.01:
				draw_rect(Rect2(bx, by + 4.5, bar_w, 3.0), Color(0.1, 0.1, 0.1, 0.9), true)
				draw_rect(Rect2(bx, by + 4.5, bar_w * m.cast_pct, 3.0), Color(1.0, 0.55, 0.15), true)

		for p in owner_ren.parsed_players:
			if not p.alive:
				continue
			var bar_w := 26.0
			var hp_pct := clampf(float(p.hp) / maxf(1.0, float(p.max_hp)), 0.0, 1.0)
			var bx := p.pos.x - bar_w * 0.5
			var by := p.pos.y - 22.0
			draw_rect(Rect2(bx, by, bar_w, 3.5), Color(0.08, 0.08, 0.1, 0.9), true)
			var is_local := p.peer_id == owner_ren.local_peer_id
			var p_col: Color = (pal["hp_local"] as Color) if is_local else (pal["hp_ally"] as Color)
			draw_rect(Rect2(bx, by, bar_w * hp_pct, 3.5), p_col, true)
			var ally_tag: String = "" if is_local else str(pal["ally_marker"]) + " "
			draw_string(font, Vector2(p.pos.x - 54, by - 2), "%s[%d] %s" % [ally_tag, p.level, p.player_name], HORIZONTAL_ALIGNMENT_CENTER, 108, 8, Color(0.95, 0.96, 0.88))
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
			elif kind == "dash" or kind == "iframe":
				draw_circle(v["pos"], 13.0 * a, Color(vcol.r, vcol.g, vcol.b, 0.45 * a))
				draw_arc(v["pos"], 15.0 * (1.2 - a * 0.3), 0.0, TAU, 20, vcol, 2.2)
			elif kind == "hit_impact":
				var burst_r: float = (18.0 if bool(v.get("crit", false)) else 10.0) * (1.2 - a * 0.5)
				draw_arc(v["pos"], burst_r, 0.0, TAU, 16, vcol, 2.5 if bool(v.get("crit", false)) else 1.5)

		for pop_v in owner_ren._popups:
			var pop: Dictionary = pop_v
			var max_t: float = float(pop.get("max_ttl", 0.85))
			var a := clampf(float(pop["ttl"]) / max_t, 0.0, 1.0)
			var pcol: Color = pop["color"]
			pcol.a = a
			var fsz: int = maxi(9, int(round(float(pop.get("size", 11)) * SettingsService.damage_number_scale)))
			draw_string(font, (pop["pos"] as Vector2) + Vector2(1, 1), str(pop["text"]), HORIZONTAL_ALIGNMENT_CENTER, 90, fsz, Color(0.02, 0.02, 0.02, a * 0.85))
			draw_string(font, pop["pos"], str(pop["text"]), HORIZONTAL_ALIGNMENT_CENTER, 90, fsz, pcol)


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

	var tileset := _build_tileset()
	var tm_scale := float(TILE_PX) / 16.0
	_floor_tilemap = TileMapLayer.new()
	_floor_tilemap.tile_set = tileset
	_floor_tilemap.scale = Vector2(tm_scale, tm_scale)
	_floor_tilemap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_world_root.add_child(_floor_tilemap)

	_prop_tilemap = TileMapLayer.new()
	_prop_tilemap.tile_set = tileset
	_prop_tilemap.scale = Vector2(tm_scale, tm_scale)
	_prop_tilemap.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_world_root.add_child(_prop_tilemap)

	_entities_root = Node2D.new()
	_world_root.add_child(_entities_root)

	_overlay_canvas = OverlayCanvas.new(self)
	_world_root.add_child(_overlay_canvas)

	_player_light = PointLight2D.new()
	_player_light.texture = _build_torch_light()
	_player_light.texture_scale = 1.6
	_player_light.energy = 1.15
	_world_root.add_child(_player_light)

	_camera = Camera2D.new()
	_camera.enabled = true
	_camera.zoom = Vector2(2.0, 2.0)
	_world_root.add_child(_camera)

	apply_quality_preset(SettingsService.quality_preset)
	_rebuild_zone_tilemaps(current_zone_id)


func apply_quality_preset(preset: String) -> void:
	if _world_viewport == null:
		return
	match preset:
		"low":
			stretch_shrink = 2
			_camera.zoom = Vector2(1.0, 1.0)
			if _player_light != null: _player_light.visible = false
			if _canvas_mod != null: _canvas_mod.visible = false
		"medium":
			stretch_shrink = 1
			_camera.zoom = Vector2(2.0, 2.0)
			if _player_light != null: _player_light.visible = true
			if _canvas_mod != null: _canvas_mod.visible = true
		_:
			stretch_shrink = 1
			_camera.zoom = Vector2(2.0, 2.0)
			if _player_light != null: _player_light.visible = true
			if _canvas_mod != null: _canvas_mod.visible = true


func apply_sampled_world(sampled: Dictionary, my_id: int, zone_id: String) -> void:
	local_peer_id = my_id
	if current_zone_id != zone_id or _tilemap_zone_id != zone_id:
		current_zone_id = zone_id
		_rebuild_zone_tilemaps(zone_id)
	parsed_players = sampled["players"]
	parsed_monsters = sampled["monsters"]
	parsed_projectiles = sampled["projectiles"]
	parsed_telegraphs = sampled["telegraphs"]
	parsed_loot_bags = sampled["loot_bags"]


func apply_snapshot(snap: Dictionary, my_id: int) -> void:
	local_peer_id = my_id
	var zid := str(snap.get("zone_id", current_zone_id))
	if current_zone_id != zid or _tilemap_zone_id != zid:
		current_zone_id = zid
		_rebuild_zone_tilemaps(zid)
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


func add_popup(pos: Vector2, text: String, col: Color, ttl: float, font_sz: int = 11) -> void:
	_popups.append({"pos": pos, "text": text, "color": col, "ttl": ttl, "max_ttl": ttl, "size": font_sz})


func trigger_shake(dmg: int, is_crit: bool = false) -> void:
	if not SettingsService.reduce_screen_shake:
		var mag: float = clampf(float(dmg) * (0.28 if is_crit else 0.14), 1.5, 8.0)
		_shake_strength = maxf(_shake_strength, mag)
		_shake_timer = maxf(_shake_timer, 0.16 if is_crit else 0.10)
	if is_crit and not SettingsService.reduce_flashing:
		_hit_stop_timer = 0.045


func add_vfx(ev: Dictionary) -> void:
	var v: Dictionary = ev.duplicate(true)
	v["ttl"] = 0.24
	v["max_ttl"] = 0.24
	_vfx_list.append(v)


func step_render(delta: float, p_local_time: float, my_player: MMOPlayerState) -> void:
	if _hit_stop_timer > 0.0:
		_hit_stop_timer = maxf(0.0, _hit_stop_timer - delta)
		return
	local_time = p_local_time
	if _shake_timer > 0.0:
		_shake_timer = maxf(0.0, _shake_timer - delta)
		_camera.offset = Vector2(randf_range(-_shake_strength, _shake_strength), randf_range(-_shake_strength, _shake_strength))
		if _shake_timer <= 0.0:
			_camera.offset = Vector2.ZERO
			_shake_strength = 0.0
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
		if _player_light != null and _player_light.visible:
			_player_light.position = my_player.pos
			_player_light.energy = 1.15 + sin(local_time * 8.0) * 0.05

	_sync_sprite_pool()
	if _overlay_canvas != null:
		_overlay_canvas.queue_redraw()


func screen_to_world(mpos: Vector2, screen_size: Vector2) -> Vector2:
	if _world_viewport == null or _camera == null or screen_size.x <= 0.0 or screen_size.y <= 0.0:
		return Vector2.ZERO
	var vp_size := Vector2(_world_viewport.size)
	var normalized: Vector2 = mpos / screen_size
	var vp_pt: Vector2 = normalized * vp_size
	return _camera.position + (vp_pt - vp_size * 0.5) / _camera.zoom


func _sync_sprite_pool() -> void:
	var used: int = 0
	var zdef: Dictionary = built_zones.get(current_zone_id, {}).get("def", {})

	for bag in parsed_loot_bags:
		var s := _next_sprite(used)
		used += 1
		s.texture = _tiles_tex
		s.region_rect = Rect2(0, 32, 16, 16)
		s.position = bag.pos
		s.scale = Vector2(1.25, 1.25)
		s.flip_h = false

	for npc_v in zdef.get("npcs", []):
		var npc: Dictionary = npc_v
		var np: Array = npc["pos"]
		var npos := Vector2((float(np[0]) + 0.5) * TILE_PX, (float(np[1]) + 0.5) * TILE_PX)
		var n_idx := 0 if str(npc["role"]) == "quest" else (1 if str(npc["role"]) == "vendor" else 2)
		var frame := n_idx * 2 + (int(local_time * 2.0) % 2)
		var s := _next_sprite(used)
		used += 1
		s.texture = _chars_tex
		s.region_rect = Rect2(frame * 24, 4 * 24, 24, 24)
		s.position = npos + Vector2(0, -3)
		s.scale = Vector2.ONE
		s.flip_h = false

	for m in parsed_monsters:
		var sz: float = 34.0 if m.is_boss else (28.0 if m.is_elite else 24.0)
		var anim_f: int = (int(local_time * 3.0) % 2) if m.aggro.is_empty() else (int(m.anim_t) % 2)
		var spr := _mob_sprite_coord(m.def_id, anim_f)
		var s := _next_sprite(used)
		used += 1
		s.texture = _mobs_tex
		s.region_rect = Rect2(spr.x * 24, spr.y * 24, 24, 24)
		s.position = m.pos + Vector2(0, -sz * 0.15)
		s.scale = Vector2(sz / 24.0, sz / 24.0)
		s.flip_h = m.facing < 0

	for p in parsed_players:
		if not p.alive:
			continue
		var s := _next_sprite(used)
		used += 1
		s.texture = _chars_tex
		s.position = p.pos + Vector2(0, -4)
		s.scale = Vector2.ONE
		s.flip_h = p.facing < 0
		if p.is_ai:
			s.region_rect = Rect2((6 + (int(p.anim_t) % 2)) * 24, 4 * 24, 24, 24)
		else:
			var row := _class_row(p.class_id)
			var col_f := 0
			if p.attack_anim > 0.0:
				col_f = 6 + (int(p.anim_t * 2.0) % 2)
			elif p.moving:
				col_f = 2 + (int(p.anim_t) % 4)
			else:
				col_f = int(local_time * 2.0) % 2
			s.region_rect = Rect2(col_f * 24, row * 24, 24, 24)

	for i in range(used, _sprite_pool.size()):
		_sprite_pool[i].visible = false


func _next_sprite(idx: int) -> Sprite2D:
	while _sprite_pool.size() <= idx:
		var sp := Sprite2D.new()
		sp.region_enabled = true
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_entities_root.add_child(sp)
		_sprite_pool.append(sp)
	var out: Sprite2D = _sprite_pool[idx]
	out.visible = true
	return out


func _build_tileset() -> TileSet:
	var ts := TileSet.new()
	ts.tile_size = Vector2i(16, 16)
	var src := TileSetAtlasSource.new()
	src.texture = _tiles_tex
	src.texture_region_size = Vector2i(16, 16)
	for r in range(3):
		for c in range(8):
			src.create_tile(Vector2i(c, r))
	ts.add_source(src, 0)
	return ts


func _rebuild_zone_tilemaps(zone_id: String) -> void:
	_tilemap_zone_id = zone_id
	if _floor_tilemap == null or _prop_tilemap == null:
		return
	_floor_tilemap.clear()
	_prop_tilemap.clear()
	var zdata: Dictionary = built_zones.get(zone_id, {})
	if zdata.is_empty():
		return
	var w: int = int(zdata["width"])
	var h: int = int(zdata["height"])
	var grid: PackedInt32Array = zdata["grid"]
	var zdef: Dictionary = zdata["def"]
	var floor_style := str(zdef.get("floor_style", "cobble"))
	var wall_style := str(zdef.get("wall_style", "citadel"))

	var floor_col := 1
	if floor_style == "crypt": floor_col = 2
	elif floor_style == "fungal": floor_col = 3
	elif floor_style == "obsidian": floor_col = 4

	var wall_col := 0
	if wall_style == "ruin": wall_col = 1
	elif wall_style == "moss": wall_col = 2
	elif wall_style == "obsidian": wall_col = 3

	for y in range(h):
		for x in range(w):
			var k: int = grid[y * w + x]
			var fc := floor_col
			if k == MMOZoneBuilder.TileKind.ROAD: fc = 6
			elif k == MMOZoneBuilder.TileKind.CARPET: fc = 7
			elif k == MMOZoneBuilder.TileKind.WATER: fc = 5
			_floor_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(fc, 0))
			match k:
				MMOZoneBuilder.TileKind.WALL:
					_prop_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(wall_col, 1))
				MMOZoneBuilder.TileKind.PILLAR:
					_prop_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(4, 1))
				MMOZoneBuilder.TileKind.BRAZIER:
					_prop_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(5, 1))
				MMOZoneBuilder.TileKind.PORTAL:
					_prop_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(6, 1))
				MMOZoneBuilder.TileKind.ANVIL:
					_prop_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(1, 2))
				MMOZoneBuilder.TileKind.QUEST_BOARD:
					_prop_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(2, 2))
				MMOZoneBuilder.TileKind.CHEST:
					_prop_tilemap.set_cell(Vector2i(x, y), 0, Vector2i(0, 2))

	if _canvas_mod != null:
		_canvas_mod.color = Color.from_string(str(zdef.get("ambient", "#908882")), Color(0.6, 0.6, 0.6))


func _class_row(cid: String) -> int:
	match cid:
		"rogue": return 1
		"arcanist": return 2
		"berserker": return 3
		_: return 0


func _mob_sprite_coord(def_id: String, anim_f: int) -> Vector2i:
	match def_id:
		"crypt_rat": return Vector2i(0 + anim_f, 0)
		"cobweb_spinner", "mycelial_lurker", "gloom_widow": return Vector2i(2 + anim_f, 0)
		"sepulchre_hound", "gloom_jackal", "abyss_hound", "blight_stalker": return Vector2i(4 + anim_f, 0)
		"hollow_thrall", "tomb_stalker", "crypt_vampire", "dread_knight": return Vector2i(0 + anim_f, 1)
		"rusted_sentinel", "iron_golem_shard", "marrow_golem": return Vector2i(2 + anim_f, 1)
		"ossuary_brute", "sanctum_reaver": return Vector2i(4 + anim_f, 1)
		"slinger_goblin", "crossbow_ghoul", "dread_arbalester", "ash_bomber": return Vector2i(0 + anim_f, 2)
		"bone_acolyte", "plague_shaman", "void_cantor", "soul_siphon": return Vector2i(2 + anim_f, 2)
		"cinder_imp", "ash_cultist", "ember_wraith", "cinder_wyrmling": return Vector2i(4 + anim_f, 2)
		"rot_warden_boss": return Vector2i(0 + anim_f, 3)
		"ashen_archon_boss": return Vector2i(2 + anim_f, 3)
		_: return Vector2i(4 + anim_f, 3)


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
