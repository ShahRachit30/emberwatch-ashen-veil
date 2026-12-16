class_name MMOWorldScene
extends Control

## Real-time 2D Pixel-Art Action MMORPG World (Authoritative Host + ENet Clients).

signal exit_to_title_requested
signal open_settings_requested

const TILE_PX := MMOZoneBuilder.TILE_PX

# Server simulation (active when NetworkManager.is_authority())
var is_dedicated_server: bool = false
var _server_world: MMOServerWorld = null
var _net_sync_accum: float = 0.0
var _autosave_accum: float = 0.0

# Client local view state
var _current_zone_id: String = "emberwatch_hub"
var _built_zones: Dictionary = {} # zone_id -> MMOZoneBuilder dict
var _snapshot: Dictionary = {}
var _me_data: Dictionary = {}
var _vfx_list: Array = []
var _popups: Array = []
var _chat_lines: Array[String] = []
var _last_boss_or_target: Dictionary = {}
var _local_cast_request: int = -1
var _local_dash_req: bool = false
var _local_interact_req: bool = false
var _local_potion_req: bool = false
var _input_send_accum: float = 0.0
var _local_time: float = 0.0

# Textures
var _tiles_tex: Texture2D
var _chars_tex: Texture2D
var _mobs_tex: Texture2D

# World Nodes
var _world_viewport: SubViewport
var _world_root: Node2D
var _canvas_mod: CanvasModulate
var _world_canvas: WorldCanvas
var _camera: Camera2D
var _player_light: PointLight2D

# HUD Nodes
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
var _chat_input: LineEdit
var _xp_bar: ProgressBar
var _xp_lbl: Label
var _skill_buttons: Array[Button] = []
var _dash_btn: Button
var _pot_btn: Button
var _interact_btn: Button
var _modal_layer: Control
var _dead_banner: Label


class WorldCanvas extends Node2D:
	var owner_scene: MMOWorldScene
	var font: Font

	func _init(sc: MMOWorldScene) -> void:
		owner_scene = sc
		font = ThemeDB.fallback_font

	func _draw() -> void:
		var zdata: Dictionary = owner_scene._built_zones.get(owner_scene._current_zone_id, {})
		if zdata.is_empty():
			return
		var w: int = int(zdata["width"])
		var h: int = int(zdata["height"])
		var grid: PackedInt32Array = zdata["grid"]
		var zid := owner_scene._current_zone_id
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

		# 1. Draw tiles in camera neighborhood
		var cam_pos := owner_scene._camera.position
		var cx := int(cam_pos.x / TILE_PX)
		var cy := int(cam_pos.y / TILE_PX)
		var min_x := maxi(0, cx - 18)
		var max_x := mini(w - 1, cx + 18)
		var min_y := maxi(0, cy - 12)
		var max_y := mini(h - 1, cy + 12)

		var ttex := owner_scene._tiles_tex
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				var kind: int = grid[y * w + x]
				var dst := Rect2(x * TILE_PX, y * TILE_PX, TILE_PX, TILE_PX)
				# Base floor
				var f_idx := floor_col_idx
				if kind == MMOZoneBuilder.TileKind.ROAD:
					f_idx = 6
				elif kind == MMOZoneBuilder.TileKind.CARPET:
					f_idx = 7
				elif kind == MMOZoneBuilder.TileKind.WATER:
					f_idx = 5
				draw_texture_rect_region(ttex, dst, Rect2(f_idx * 16, 0, 16, 16))

				# Props & walls overlay
				match kind:
					MMOZoneBuilder.TileKind.WALL:
						draw_texture_rect_region(ttex, dst, Rect2(wall_col_idx * 16, 16, 16, 16))
					MMOZoneBuilder.TileKind.PILLAR:
						draw_texture_rect_region(ttex, dst, Rect2(4 * 16, 16, 16, 16))
					MMOZoneBuilder.TileKind.BRAZIER:
						draw_texture_rect_region(ttex, dst, Rect2(5 * 16, 16, 16, 16))
					MMOZoneBuilder.TileKind.PORTAL:
						var pulse := 0.8 + sin(owner_scene._local_time * 5.0) * 0.2
						draw_texture_rect_region(ttex, dst, Rect2(6 * 16, 16, 16, 16), Color(1, 1, 1, pulse))
					MMOZoneBuilder.TileKind.ANVIL:
						draw_texture_rect_region(ttex, dst, Rect2(1 * 16, 32, 16, 16))
					MMOZoneBuilder.TileKind.QUEST_BOARD:
						draw_texture_rect_region(ttex, dst, Rect2(2 * 16, 32, 16, 16))

		# Portal labels
		for pt in zdef.get("portals", []):
			var pp: Array = pt["pos"]
			var ppos := Vector2(float(pp[0]) * TILE_PX + 12.0, float(pp[1]) * TILE_PX - 4.0)
			draw_string(font, ppos + Vector2(-48, 0), str(pt.get("label", "Portal")), HORIZONTAL_ALIGNMENT_CENTER, 120, 9, Color(0.65, 0.92, 1.0, 0.95))

		# 2. Ground AoE telegraphs
		for tg in owner_scene._snapshot.get("telegraphs", []):
			var tpos := Vector2(float(tg["pos"][0]), float(tg["pos"][1]))
			var rad: float = float(tg["radius"])
			var pct: float = float(tg["pct"])
			var col := Color.from_string(str(tg.get("color", "#ff3838")), Color.RED)
			draw_circle(tpos, rad, Color(col.r, col.g, col.b, 0.16))
			draw_circle(tpos, rad * pct, Color(col.r, col.g, col.b, 0.26))
			draw_arc(tpos, rad, 0.0, TAU, 28, col, 1.5)

		# 3. Loot bags
		for bag in owner_scene._snapshot.get("loot_bags", []):
			var bpos := Vector2(float(bag["pos"][0]), float(bag["pos"][1]))
			var dst := Rect2(bpos.x - 10, bpos.y - 10, 20, 20)
			draw_texture_rect_region(ttex, dst, Rect2(0, 32, 16, 16))
			if bool(bag.get("has_item", false)):
				draw_circle(bpos + Vector2(0, -10), 2.5, Color(1.0, 0.85, 0.35, 0.95))

		# 4. Hub NPCs
		for npc in zdef.get("npcs", []):
			var np: Array = npc["pos"]
			var npos := Vector2((float(np[0]) + 0.5) * TILE_PX, (float(np[1]) + 0.5) * TILE_PX)
			var n_idx := 0 if str(npc["role"]) == "quest" else (1 if str(npc["role"]) == "vendor" else 2)
			var frame := n_idx * 2 + (int(owner_scene._local_time * 2.0) % 2)
			draw_texture_rect_region(owner_scene._chars_tex, Rect2(npos.x - 12, npos.y - 15, 24, 24), Rect2(frame * 24, 4 * 24, 24, 24))
			draw_string(font, npos + Vector2(-48, -18), str(npc["name"]), HORIZONTAL_ALIGNMENT_CENTER, 96, 8, Color(0.98, 0.88, 0.45, 1.0))
			draw_string(font, npos + Vector2(-48, -10), "<%s>" % str(npc["title"]), HORIZONTAL_ALIGNMENT_CENTER, 96, 7, Color(0.76, 0.76, 0.72, 0.9))

		# 5. Monsters
		for m in owner_scene._snapshot.get("monsters", []):
			var mpos := Vector2(float(m["pos"][0]), float(m["pos"][1]))
			var flip: bool = int(m["facing"]) < 0
			var is_boss: bool = bool(m["is_boss"])
			var sz: float = 34.0 if is_boss else (28.0 if bool(m["is_elite"]) else 24.0)
			var spr := _mob_sprite_coord(str(m["def_id"]), int(float(m["anim_t"])) % 2)
			var dst := Rect2(mpos.x - sz * 0.5, mpos.y - sz * 0.65, sz, sz)
			if flip:
				dst = Rect2(mpos.x + sz * 0.5, mpos.y - sz * 0.65, -sz, sz)
			draw_texture_rect_region(owner_scene._mobs_tex, dst, Rect2(spr.x * 24, spr.y * 24, 24, 24))
			# Nameplate + HP bar
			var bar_w: float = 36.0 if is_boss else 24.0
			var hp_pct := clampf(float(m["hp"]) / maxf(1.0, float(m["max_hp"])), 0.0, 1.0)
			var bx := mpos.x - bar_w * 0.5
			var by := mpos.y - sz * 0.65 - 6.0
			draw_rect(Rect2(bx, by, bar_w, 3.5), Color(0.08, 0.08, 0.10, 0.9), true)
			draw_rect(Rect2(bx, by, bar_w * hp_pct, 3.5), Color(0.95, 0.75, 0.22) if is_boss else Color(0.88, 0.24, 0.24), true)
			var n_col := Color(1.0, 0.86, 0.35) if is_boss else (Color(0.98, 0.52, 0.36) if bool(m["is_elite"]) else Color(0.92, 0.88, 0.85))
			draw_string(font, Vector2(mpos.x - 50, by - 2), str(m["name"]), HORIZONTAL_ALIGNMENT_CENTER, 100, 8, n_col)
			# Cast bar
			if float(m.get("cast_pct", 0.0)) > 0.01:
				draw_rect(Rect2(bx, by + 4.5, bar_w, 3.0), Color(0.1, 0.1, 0.1, 0.9), true)
				draw_rect(Rect2(bx, by + 4.5, bar_w * float(m["cast_pct"]), 3.0), Color(1.0, 0.55, 0.15), true)

		# 6. Players & AI Allies
		for p in owner_scene._snapshot.get("players", []):
			if not bool(p["alive"]):
				continue
			var ppos := Vector2(float(p["pos"][0]), float(p["pos"][1]))
			var flip: bool = int(p["facing"]) < 0
			var row := _class_row(str(p["class_id"]))
			var col_f := 0
			if float(p["attack_anim"]) > 0.0:
				col_f = 6 + (int(float(p["anim_t"]) * 2.0) % 2)
			elif bool(p["moving"]):
				col_f = 2 + (int(float(p["anim_t"])) % 4)
			else:
				col_f = int(float(p["anim_t"])) % 2
			var dst := Rect2(ppos.x - 12, ppos.y - 16, 24, 24)
			if flip:
				dst = Rect2(ppos.x + 12, ppos.y - 16, -24, 24)
			if bool(p.get("is_ai", false)):
				draw_texture_rect_region(owner_scene._chars_tex, dst, Rect2((6 + (int(float(p["anim_t"])) % 2)) * 24, 4 * 24, 24, 24))
			else:
				draw_texture_rect_region(owner_scene._chars_tex, dst, Rect2(col_f * 24, row * 24, 24, 24))

			var bar_w := 26.0
			var hp_pct := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
			var bx := ppos.x - bar_w * 0.5
			var by := ppos.y - 22.0
			draw_rect(Rect2(bx, by, bar_w, 3.5), Color(0.08, 0.08, 0.1, 0.9), true)
			var is_local := int(p["id"]) == owner_scene._local_peer_id()
			draw_rect(Rect2(bx, by, bar_w * hp_pct, 3.5), Color(0.28, 0.88, 0.42) if is_local else Color(0.35, 0.78, 0.96), true)
			draw_string(font, Vector2(ppos.x - 50, by - 2), "[%d] %s" % [int(p["level"]), str(p["name"])], HORIZONTAL_ALIGNMENT_CENTER, 100, 8, Color(0.95, 0.96, 0.88))
			if float(p.get("cast_pct", 0.0)) > 0.01:
				draw_rect(Rect2(bx, by + 4.5, bar_w, 3.0), Color(0.1, 0.1, 0.1, 0.9), true)
				draw_rect(Rect2(bx, by + 4.5, bar_w * float(p["cast_pct"]), 3.0), Color(0.35, 0.82, 1.0), true)

		# 7. Projectiles
		for pr in owner_scene._snapshot.get("projectiles", []):
			var pr_pos := Vector2(float(pr["pos"][0]), float(pr["pos"][1]))
			var pcol := Color.from_string(str(pr.get("color", "#ffaa44")), Color.ORANGE)
			draw_circle(pr_pos, 4.0, pcol)
			draw_circle(pr_pos, 2.0, Color.WHITE)

		# 8. Transient VFX
		for v in owner_scene._vfx_list:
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

		# 9. Floating Combat Popups
		for pop in owner_scene._popups:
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


class MinimapCanvas extends Control:
	var owner_scene: MMOWorldScene

	func _init(sc: MMOWorldScene) -> void:
		owner_scene = sc
		custom_minimum_size = Vector2(180, 140)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.04, 0.06, 0.92), true)
		var zdata: Dictionary = owner_scene._built_zones.get(owner_scene._current_zone_id, {})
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
		for npc in zdef.get("npcs", []):
			var np: Array = npc["pos"]
			draw_circle(Vector2(float(np[0]) * sx, float(np[1]) * sy), 3.0, Color(0.98, 0.84, 0.30))

		for m in owner_scene._snapshot.get("monsters", []):
			var mx: float = float(m["pos"][0]) / TILE_PX * sx
			var my: float = float(m["pos"][1]) / TILE_PX * sy
			if bool(m["is_boss"]):
				draw_circle(Vector2(mx, my), 4.0, Color(1.0, 0.82, 0.20))
			else:
				draw_circle(Vector2(mx, my), 2.0, Color(0.92, 0.25, 0.25))

		for p in owner_scene._snapshot.get("players", []):
			if not bool(p["alive"]):
				continue
			var px: float = float(p["pos"][0]) / TILE_PX * sx
			var py: float = float(p["pos"][1]) / TILE_PX * sy
			var is_me := int(p["id"]) == owner_scene._local_peer_id()
			var col := Color.WHITE if is_me else (Color(0.45, 0.95, 0.55) if bool(p.get("is_ai", false)) else Color(0.35, 0.82, 1.0))
			draw_circle(Vector2(px, py), 3.0 if is_me else 2.2, col)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if not is_dedicated_server:
		Engine.max_fps = 60
		_tiles_tex = _load_tex("res://assets/art/rpg_tiles.png")
		_chars_tex = _load_tex("res://assets/art/rpg_characters.png")
		_mobs_tex = _load_tex("res://assets/art/rpg_monsters.png")

	for zdef in GameSession.data.zones_list:
		_built_zones[str(zdef["id"])] = MMOZoneBuilder.build_zone(zdef)

	if not is_dedicated_server:
		_build_hud()

	if NetworkManager.is_authority():
		_server_world = MMOServerWorld.new()
		_server_world.initialize(GameSession.data, 4242, NetworkManager.spawn_ai_allies)
		NetworkManager.peer_connected_id.connect(_on_server_peer_joined)
		NetworkManager.peer_disconnected_id.connect(_on_server_peer_left)
		if is_dedicated_server:
			print("[DEDICATED SERVER] Hosting Emberwatch: Ashen Veil on port %d" % NetworkManager.host_port)
		else:
			var saved := SaveService.load_mmo_character() if NetworkManager.load_saved_character else {}
			_server_world.register_player(1, NetworkManager.local_player_name, NetworkManager.local_class_id, saved)
			rpc_reliable_snapshot(_server_world.build_zone_snapshot("emberwatch_hub", 1))
			_push_chat("SYSTEM", "Hosting Emberwatch: Ashen Veil on port %d." % NetworkManager.host_port)
	else:
		NetworkManager.server_disconnected.connect(func() -> void:
			_push_chat("SYSTEM", "Disconnected from server.")
		)
		rpc_client_hello.rpc_id(1, NetworkManager.local_player_name, NetworkManager.local_class_id)

	if not is_dedicated_server:
		_sync_hud()


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var t: Texture2D = ResourceLoader.load(path)
		if t != null:
			return t
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img != null:
		return ImageTexture.create_from_image(img)
	return ImageTexture.new()


func _local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()


func _on_server_peer_joined(_pid: int) -> void:
	pass


func _on_server_peer_left(pid: int) -> void:
	if _server_world != null:
		_server_world.unregister_player(pid)


func _kick_if_abusive(peer_id: int) -> void:
	if _server_world == null or not _server_world.guard.should_kick(peer_id):
		return
	if multiplayer.multiplayer_peer != null and multiplayer.get_peers().has(peer_id):
		print("[SERVER] Disconnecting abusive peer %d" % peer_id)
		multiplayer.multiplayer_peer.disconnect_peer(peer_id, true)
	_server_world.unregister_player(peer_id)


func _send_reliable_snap(peer_id: int, snap: Dictionary) -> void:
	if peer_id == 1:
		if not is_dedicated_server:
			rpc_reliable_snapshot(snap)
	else:
		rpc_reliable_snapshot.rpc_id(peer_id, snap)


@rpc("any_peer", "call_local", "reliable")
func rpc_client_hello(p_name: String, class_id: String) -> void:
	if not NetworkManager.is_authority() or _server_world == null:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not _server_world.handle_hello_rpc(sender_id, p_name, class_id):
		_kick_if_abusive(sender_id)
		return
	var snap := _server_world.build_zone_snapshot("emberwatch_hub", sender_id)
	_send_reliable_snap(sender_id, snap)


@rpc("any_peer", "call_local", "unreliable_ordered")
func rpc_submit_input(move_vec: Vector2, aim_pos: Vector2, cast_slot: int, dash: bool, interact: bool, potion: bool) -> void:
	if not NetworkManager.is_authority() or _server_world == null:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not _server_world.handle_input_rpc(sender_id, move_vec, aim_pos, cast_slot, dash, interact, potion):
		_kick_if_abusive(sender_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_send_chat(text: String) -> void:
	if not NetworkManager.is_authority() or _server_world == null:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	var clean := _server_world.handle_chat_rpc(sender_id, text)
	if clean.is_empty():
		_kick_if_abusive(sender_id)
		return
	var p_name := str(_server_world.players.get(sender_id, {}).get("name", "Player"))
	var ev := [{"type": "chat", "zone_id": "all", "sender": p_name, "text": clean}]
	if multiplayer.multiplayer_peer != null and multiplayer.get_peers().size() > 0:
		rpc_receive_events.rpc(ev)
	elif not is_dedicated_server:
		rpc_receive_events(ev)


@rpc("any_peer", "call_local", "reliable")
func rpc_inventory_action(act: Dictionary) -> void:
	if not NetworkManager.is_authority() or _server_world == null:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not _server_world.handle_inventory_action(sender_id, act, true):
		_kick_if_abusive(sender_id)
		return
	var zid := str(_server_world.players.get(sender_id, {}).get("zone_id", "emberwatch_hub"))
	_send_reliable_snap(sender_id, _server_world.build_zone_snapshot(zid, sender_id))


@rpc("any_peer", "call_local", "reliable")
func rpc_npc_action(act: Dictionary) -> void:
	if not NetworkManager.is_authority() or _server_world == null:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if not _server_world.handle_npc_action(sender_id, act, true, true):
		_kick_if_abusive(sender_id)
		return
	var zid := str(_server_world.players.get(sender_id, {}).get("zone_id", "emberwatch_hub"))
	_send_reliable_snap(sender_id, _server_world.build_zone_snapshot(zid, sender_id))


@rpc("authority", "call_local", "reliable")
func rpc_reliable_snapshot(snap: Dictionary) -> void:
	rpc_zone_snapshot(snap)


@rpc("authority", "call_local", "unreliable_ordered")
func rpc_zone_snapshot(snap: Dictionary) -> void:
	if is_dedicated_server:
		return
	_snapshot = snap
	_current_zone_id = str(snap.get("zone_id", _current_zone_id))
	if snap.has("me") and not (snap["me"] as Dictionary).is_empty():
		_me_data = snap["me"]
	var zdef: Dictionary = _built_zones.get(_current_zone_id, {}).get("def", {})
	if _canvas_mod != null:
		_canvas_mod.color = Color.from_string(str(zdef.get("ambient", "#908882")), Color(0.6, 0.6, 0.6))


@rpc("authority", "call_local", "reliable")
func rpc_receive_events(events: Array) -> void:
	var my_id := _local_peer_id()
	for ev in events:
		var etype := str(ev.get("type", ""))
		var ez := str(ev.get("zone_id", "all"))
		if ev.has("peer_id") and int(ev["peer_id"]) != my_id:
			continue
		if ez != "all" and ez != _current_zone_id and etype != "chat":
			continue

		match etype:
			"chat":
				_push_chat(str(ev.get("sender", "SYS")), str(ev.get("text", "")))
			"combat_text":
				var kind := str(ev.get("kind", "dmg"))
				var col := Color(0.96, 0.95, 0.88)
				if kind == "crit":
					col = Color(1.0, 0.82, 0.22)
					AudioBus.play_sfx("crit")
				elif kind == "dmg":
					AudioBus.play_sfx("hit")
				elif kind == "player_hurt":
					col = Color(1.0, 0.25, 0.25)
					AudioBus.play_sfx("hurt")
				elif kind == "heal":
					col = Color(0.35, 0.92, 0.48)
				elif kind == "xp":
					col = Color(0.68, 0.78, 1.0)
				elif kind == "loot":
					col = Color(1.0, 0.88, 0.40)
					AudioBus.play_sfx("pickup")
				_popups.append({"pos": Vector2(float(ev["pos"][0]), float(ev["pos"][1])) + Vector2(-40, -14), "text": str(ev["text"]), "color": col, "ttl": 0.85})
			"vfx":
				var v: Dictionary = ev.duplicate(true)
				v["ttl"] = 0.24
				v["max_ttl"] = 0.24
				_vfx_list.append(v)
			"level_up":
				AudioBus.play_sfx("levelup")
				_popups.append({"pos": Vector2(float(ev["pos"][0]), float(ev["pos"][1])) + Vector2(-40, -24), "text": "LEVEL %d!" % int(ev["level"]), "color": Color(1.0, 0.9, 0.35), "ttl": 1.3})
			"zone_changed":
				_current_zone_id = str(ev["zone_id"])
				AudioBus.play_sfx("step")
			"open_npc":
				_open_npc_modal(str(ev["role"]), str(ev["name"]))


func _physics_process(delta: float) -> void:
	_local_time += delta

	# 1. Authoritative server tick
	if NetworkManager.is_authority() and _server_world != null:
		var evs := _server_world.step(delta)
		if not evs.is_empty():
			for ev in evs:
				if str(ev.get("type", "")) == "zone_changed":
					var z_pid: int = int(ev.get("peer_id", 1))
					var z_id: String = str(ev.get("zone_id", "emberwatch_hub"))
					_send_reliable_snap(z_pid, _server_world.build_zone_snapshot(z_id, z_pid))
			if multiplayer.multiplayer_peer != null and multiplayer.get_peers().size() > 0:
				rpc_receive_events.rpc(evs)
			elif not is_dedicated_server:
				rpc_receive_events(evs)

		_net_sync_accum += delta
		var tick_dt: float = 1.0 / maxf(5.0, float(GameSession.data.mmo_balance.get("server", {}).get("tick_rate_hz", 20)))
		if _net_sync_accum >= tick_dt:
			_net_sync_accum = 0.0
			for pid in _server_world.players.keys():
				if is_dedicated_server and pid == 1:
					continue
				var zid := str(_server_world.players[pid]["zone_id"])
				var snap := _server_world.build_zone_snapshot(zid, pid)
				if pid == 1:
					rpc_zone_snapshot(snap)
				else:
					rpc_zone_snapshot.rpc_id(pid, snap)

		if not is_dedicated_server:
			_autosave_accum += delta
			var autosave_dt: float = float(GameSession.data.mmo_balance.get("server", {}).get("autosave_interval_sec", 12.0))
			if _autosave_accum >= autosave_dt and not _me_data.is_empty():
				_autosave_accum = 0.0
				SaveService.save_mmo_character(_me_data)

	if is_dedicated_server:
		return

	# 2. Local client input gathering
	var modal_open := _modal_layer.get_child_count() > 0 or _chat_input.has_focus()
	var move_vec := Vector2.ZERO
	if not modal_open:
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): move_vec.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): move_vec.y += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): move_vec.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): move_vec.x += 1.0

	var aim_world := _get_mouse_world_pos()
	if not modal_open and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _local_cast_request < 0:
		_local_cast_request = 0

	_input_send_accum += delta
	if _input_send_accum >= 0.05 or _local_cast_request >= 0 or _local_dash_req or _local_interact_req or _local_potion_req:
		_input_send_accum = 0.0
		if NetworkManager.is_authority():
			rpc_submit_input(move_vec, aim_world, _local_cast_request, _local_dash_req, _local_interact_req, _local_potion_req)
		elif NetworkManager.is_connected_client:
			rpc_submit_input.rpc_id(1, move_vec, aim_world, _local_cast_request, _local_dash_req, _local_interact_req, _local_potion_req)
		_local_cast_request = -1
		_local_dash_req = false
		_local_interact_req = false
		_local_potion_req = false

	# 3. Update transient VFX & Popups
	for i in range(_vfx_list.size() - 1, -1, -1):
		_vfx_list[i]["ttl"] = float(_vfx_list[i]["ttl"]) - delta
		if float(_vfx_list[i]["ttl"]) <= 0.0:
			_vfx_list.remove_at(i)
	for i in range(_popups.size() - 1, -1, -1):
		_popups[i]["ttl"] = float(_popups[i]["ttl"]) - delta
		_popups[i]["pos"] = _popups[i]["pos"] + Vector2(0, -24.0 * delta)
		if float(_popups[i]["ttl"]) <= 0.0:
			_popups.remove_at(i)

	# 4. Track local player camera & redraw
	var my_p := _find_local_player_in_snapshot()
	if not my_p.is_empty():
		var ppos := Vector2(float(my_p["pos"][0]), float(my_p["pos"][1]))
		_camera.position = _camera.position.lerp(ppos, clampf(delta * 12.0, 0.0, 1.0))
		if _player_light != null:
			_player_light.position = ppos
			_player_light.energy = 1.15 + sin(_local_time * 8.0) * 0.05

	_world_canvas.queue_redraw()
	_minimap.queue_redraw()
	_sync_hud()


func _unhandled_input(event: InputEvent) -> void:
	if is_dedicated_server:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if _chat_input.has_focus():
			if event.keycode == KEY_ESCAPE:
				_chat_input.release_focus()
			return
		if _modal_layer.get_child_count() > 0:
			if event.keycode == KEY_ESCAPE:
				_close_modals()
			return
		match event.keycode:
			KEY_1: _local_cast_request = 1
			KEY_2: _local_cast_request = 2
			KEY_3: _local_cast_request = 3
			KEY_4: _local_cast_request = 4
			KEY_SPACE: _local_dash_req = true
			KEY_Q: _local_potion_req = true
			KEY_F, KEY_E: _local_interact_req = true
			KEY_I: _open_inventory_modal()
			KEY_L: _open_quest_modal()
			KEY_P: _open_party_modal()
			KEY_ENTER: _chat_input.grab_focus()
			KEY_ESCAPE: open_settings_requested.emit()


func _get_mouse_world_pos() -> Vector2:
	var vp_size := Vector2(_world_viewport.size)
	var mpos := get_viewport().get_mouse_position()
	var screen_size := get_viewport_rect().size
	if screen_size.x <= 0 or screen_size.y <= 0:
		return _camera.position
	var normalized := mpos / screen_size
	var vp_pt := normalized * vp_size
	return _camera.position + (vp_pt - vp_size * 0.5) / _camera.zoom


func _find_local_player_in_snapshot() -> Dictionary:
	var my_id := _local_peer_id()
	for p in _snapshot.get("players", []):
		if int(p["id"]) == my_id:
			return p
	return {}


func _build_hud() -> void:
	# Full-screen SubViewport for crisp 2D Pixel-Art World
	var vpc := SubViewportContainer.new()
	vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
	vpc.stretch = true
	vpc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vpc)

	_world_viewport = SubViewport.new()
	_world_viewport.size = Vector2i(1280, 720)
	_world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_world_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	vpc.add_child(_world_viewport)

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

	# HUD Root (Overlay)
	var hud := Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)

	# 1. Top-Left Unit Frame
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
	hud.add_child(unit_panel)

	# 2. Top-Center Target / Boss Frame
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
	hud.add_child(_target_panel)

	# 3. Top-Right Minimap & Quest Tracker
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
	hud.add_child(map_panel)

	# 4. Bottom-Left Chat & Combat Log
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
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "Press Enter to chat..."
	_chat_input.custom_minimum_size = Vector2(0, 32)
	_chat_input.text_submitted.connect(_on_chat_submitted)
	cv.add_child(_chat_input)
	hud.add_child(chat_panel)

	# 5. Bottom-Center Skill Hotbar + XP Bar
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
		sb.pressed.connect(func() -> void: _local_cast_request = i)
		btn_row.add_child(sb)
		_skill_buttons.append(sb)

	_dash_btn = Button.new()
	_dash_btn.text = "SPC\nDash"
	_dash_btn.custom_minimum_size = Vector2(56, 50)
	_dash_btn.add_theme_font_size_override("font_size", 11)
	_dash_btn.pressed.connect(func() -> void: _local_dash_req = true)
	btn_row.add_child(_dash_btn)

	_pot_btn = Button.new()
	_pot_btn.text = "Q\nHeal"
	_pot_btn.custom_minimum_size = Vector2(56, 50)
	_pot_btn.add_theme_font_size_override("font_size", 11)
	_pot_btn.pressed.connect(func() -> void: _local_potion_req = true)
	btn_row.add_child(_pot_btn)

	_interact_btn = Button.new()
	_interact_btn.text = "F\nAct"
	_interact_btn.custom_minimum_size = Vector2(56, 50)
	_interact_btn.add_theme_font_size_override("font_size", 11)
	_interact_btn.pressed.connect(func() -> void: _local_interact_req = true)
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
	hud.add_child(hotbar_panel)

	# 6. Bottom-Right Micro Menu
	var menu_panel := PanelContainer.new()
	menu_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	menu_panel.offset_left = -310
	menu_panel.offset_right = -12
	menu_panel.offset_top = -66
	menu_panel.offset_bottom = -12
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 6)
	menu_panel.add_child(mrow)
	for entry in [["Bag [I]", _open_inventory_modal], ["Quests [L]", _open_quest_modal], ["Online [P]", _open_party_modal], ["Menu", func() -> void: open_settings_requested.emit()]]:
		var mb := Button.new()
		mb.text = entry[0]
		mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mb.add_theme_font_size_override("font_size", 12)
		mb.pressed.connect(entry[1])
		mrow.add_child(mb)
	hud.add_child(menu_panel)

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
	hud.add_child(brand_lbl)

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
	hud.add_child(_dead_banner)

	_modal_layer = Control.new()
	_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_modal_layer)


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


func _sync_hud() -> void:
	var my_p := _find_local_player_in_snapshot()
	var zdef: Dictionary = _built_zones.get(_current_zone_id, {}).get("def", {})
	if not my_p.is_empty():
		_unit_name_lbl.text = "%s  [Lv.%d %s]" % [str(my_p["name"]), int(my_p["level"]), str(my_p["class_id"]).capitalize()]
		_unit_zone_lbl.text = "%s — %s" % [str(zdef.get("name", "")), str(zdef.get("subtitle", ""))]
		_hp_bar.max_value = int(my_p["max_hp"])
		_hp_bar.value = int(my_p["hp"])
		_hp_lbl.text = "HP: %d / %d" % [int(my_p["hp"]), int(my_p["max_hp"])]
		_mp_bar.max_value = int(my_p["max_mana"])
		_mp_bar.value = int(my_p["mana"])
		_mp_lbl.text = "MP: %d / %d" % [int(my_p["mana"]), int(my_p["max_mana"])]
		_dead_banner.visible = not bool(my_p["alive"])

		# Update skill hotbar
		var skills: Array = GameSession.data.skills_by_class.get(str(my_p["class_id"]), [])
		var cds: Array = _me_data.get("cooldowns", [0, 0, 0, 0, 0])
		for i in range(mini(5, skills.size())):
			var sk: Dictionary = skills[i]
			var key := "LMB" if i == 0 else str(i)
			var cd := float(cds[i]) if i < cds.size() else 0.0
			var nm := str(sk["name"]).substr(0, 7)
			_skill_buttons[i].text = "%s\n%.1fs" % [key, cd] if cd > 0.05 else "%s\n%s" % [key, nm]
			_skill_buttons[i].disabled = cd > 0.05 or int(my_p["mana"]) < int(sk.get("mana_cost", 0))

	_gold_lbl.text = "Gold: %d  |  Gear +%d/+%d" % [int(_me_data.get("gold", 0)), int(_me_data.get("weapon_upgrade", 0)), int(_me_data.get("armour_upgrade", 0))]
	_xp_bar.max_value = maxi(1, int(_me_data.get("xp_to_next", 40)))
	_xp_bar.value = int(_me_data.get("xp", 0))
	_xp_lbl.text = "XP %d / %d" % [int(_me_data.get("xp", 0)), int(_me_data.get("xp_to_next", 40))]

	var dcd := float(_me_data.get("dash_cd", 0.0))
	_dash_btn.text = "SPC\n%.1fs" % dcd if dcd > 0.05 else "SPC\nDash"
	_dash_btn.disabled = dcd > 0.05

	# Quest HUD
	var qs: Dictionary = _me_data.get("quests", {})
	var qlines: Array[String] = []
	for qid in qs.keys():
		var st: Dictionary = qs[qid]
		var status := str(st.get("status", ""))
		if status == "active" or status == "ready":
			var qdef: Dictionary = GameSession.data.quests.get(qid, {})
			var mark := "[DONE]" if status == "ready" else "%d/%d" % [int(st.get("count", 0)), int(qdef.get("required_count", 1))]
			qlines.append("• %s: %s" % [str(qdef.get("title", qid)), mark])
	_quest_hud_lbl.text = "\n".join(qlines) if not qlines.is_empty() else "Speak to Marshal Vance in Emberwatch for quests."

	# Target / Boss Frame
	var boss_or_near: Dictionary = {}
	var best_d := 200.0
	if not my_p.is_empty():
		var ppos := Vector2(float(my_p["pos"][0]), float(my_p["pos"][1]))
		for m in _snapshot.get("monsters", []):
			if bool(m["is_boss"]):
				boss_or_near = m
				break
			var d: float = (Vector2(float(m["pos"][0]), float(m["pos"][1])) - ppos).length()
			if d < best_d:
				best_d = d
				boss_or_near = m
	if boss_or_near.is_empty():
		_target_panel.visible = false
	else:
		_target_panel.visible = true
		_target_lbl.text = "%s (%d/%d)" % [str(boss_or_near["name"]), int(boss_or_near["hp"]), int(boss_or_near["max_hp"])]
		_target_hp.max_value = int(boss_or_near["max_hp"])
		_target_hp.value = int(boss_or_near["hp"])
		var cname := str(boss_or_near.get("cast_name", ""))
		_target_cast_lbl.text = "Casting: %s..." % cname if not cname.is_empty() else ""


func _push_chat(sender: String, text: String) -> void:
	_chat_lines.append("[%s] %s" % [sender, text])
	if _chat_lines.size() > 8:
		_chat_lines.pop_front()
	if _chat_lbl != null:
		_chat_lbl.text = "\n".join(_chat_lines)


func _on_chat_submitted(txt: String) -> void:
	_chat_input.text = ""
	_chat_input.release_focus()
	if txt.strip_edges().is_empty():
		return
	if NetworkManager.is_authority():
		rpc_send_chat(txt)
	elif NetworkManager.is_connected_client:
		rpc_send_chat.rpc_id(1, txt)


func _close_modals() -> void:
	for c in _modal_layer.get_children():
		c.queue_free()


func _send_inv_act(act: Dictionary) -> void:
	if NetworkManager.is_authority():
		rpc_inventory_action(act)
	elif NetworkManager.is_connected_client:
		rpc_inventory_action.rpc_id(1, act)


func _send_npc_act(act: Dictionary) -> void:
	if NetworkManager.is_authority():
		rpc_npc_action(act)
	elif NetworkManager.is_connected_client:
		rpc_npc_action.rpc_id(1, act)


func _open_inventory_modal() -> void:
	_close_modals()
	if _me_data.is_empty():
		return
	var core := Player.from_dict(_me_data.get("player_core", {}))
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -360
	panel.offset_right = 360
	panel.offset_top = -270
	panel.offset_bottom = 270
	_modal_layer.add_child(panel)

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
		_send_inv_act({"kind": "auto_pack"})
		_close_modals()
	)
	hdr.add_child(auto_b)
	var close_b := Button.new()
	close_b.text = "Close [Esc]"
	close_b.pressed.connect(_close_modals)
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
			_send_inv_act({"kind": "unequip", "slot": sk})
			_close_modals()
		)
		eq_row.add_child(b)
	vb.add_child(eq_row)

	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	var uids := core.inventory.items_by_uid.keys()
	uids.sort()
	for uid in uids:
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
				_send_inv_act({"kind": "equip", "uid": uid})
				_close_modals()
			)
			row.add_child(eb)
		elif it.category == "consumable":
			var ub := Button.new()
			ub.text = "Use"
			ub.pressed.connect(func() -> void:
				_send_inv_act({"kind": "use", "uid": uid})
				_close_modals()
			)
			row.add_child(ub)
		list.add_child(row)
	vb.add_child(sc)

	var syn_lbl := Label.new()
	syn_lbl.text = "Synergies: " + (", ".join(core.inventory.active_synergies) if not core.inventory.active_synergies.is_empty() else "None active")
	syn_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	vb.add_child(syn_lbl)


func _is_near_npc(role: String) -> bool:
	var my_p := _find_local_player_in_snapshot()
	if my_p.is_empty():
		return false
	var ppos := Vector2(float(my_p["pos"][0]), float(my_p["pos"][1]))
	var zdef: Dictionary = _built_zones.get(_current_zone_id, {}).get("def", {})
	var npc_range: float = float(GameSession.data.mmo_balance.get("server", {}).get("npc_interact_range_px", 72.0))
	for npc in zdef.get("npcs", []):
		if str(npc.get("role", "")) != role:
			continue
		var np: Array = npc.get("pos", [0, 0])
		var npos := Vector2((float(np[0]) + 0.5) * TILE_PX, (float(np[1]) + 0.5) * TILE_PX)
		if (npos - ppos).length() <= npc_range:
			return true
	return false


func _open_quest_modal() -> void:
	_open_npc_modal("quest", "Marshal Vance — Quest Log", _is_near_npc("quest"))


func _open_npc_modal(role: String, npc_name: String, allow_actions: bool = true) -> void:
	_close_modals()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -310
	panel.offset_right = 310
	panel.offset_top = -220
	panel.offset_bottom = 220
	_modal_layer.add_child(panel)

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
	cb.pressed.connect(_close_modals)
	hdr.add_child(cb)
	vb.add_child(hdr)

	if role == "quest":
		var qs: Dictionary = _me_data.get("quests", {})
		for qdef in GameSession.data.quests_list:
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
					_send_npc_act({"kind": "accept_quest", "quest_id": qid})
					_close_modals()
				)
				row.add_child(ab)
			elif status == "ready" and allow_actions:
				var tb := Button.new()
				tb.text = "Turn In"
				tb.pressed.connect(func() -> void:
					_send_npc_act({"kind": "turnin_quest", "quest_id": qid})
					_close_modals()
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
		var gold := int(_me_data.get("gold", 0))
		var w_cost := (int(_me_data.get("weapon_upgrade", 0)) + 1) * 40
		var a_cost := (int(_me_data.get("armour_upgrade", 0)) + 1) * 40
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
				_send_npc_act({"kind": act[1]})
				_close_modals()
			)
			vb.add_child(b)
	else:
		var info := Label.new()
		info.text = "Switch Class Archetype (keeps level, gear & backpack):"
		vb.add_child(info)
		for cls in GameSession.data.classes_list:
			var cid := str(cls["id"])
			var b := Button.new()
			b.text = "Train as %s" % str(cls["name"])
			b.custom_minimum_size = Vector2(0, 44)
			b.pressed.connect(func() -> void:
				_send_npc_act({"kind": "switch_class", "class_id": cid})
				_close_modals()
			)
			vb.add_child(b)


func _open_party_modal() -> void:
	_close_modals()
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_right = 280
	panel.offset_top = -200
	panel.offset_bottom = 200
	_modal_layer.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var hdr := Label.new()
	hdr.text = "ONLINE REALM & ROSTER"
	hdr.add_theme_font_size_override("font_size", 18)
	vb.add_child(hdr)

	var net_lbl := Label.new()
	net_lbl.text = "Mode: %s | Zone: %s" % [("Host (Port %d)" % NetworkManager.host_port) if NetworkManager.is_authority() else ("Connected to %s:%d" % [NetworkManager.join_address, NetworkManager.host_port]), _current_zone_id]
	vb.add_child(net_lbl)

	var plist := Label.new()
	var lines: Array[String] = []
	for p in _snapshot.get("players", []):
		lines.append("• %s (Lv.%d %s)" % [str(p["name"]), int(p["level"]), str(p["class_id"]).capitalize()])
	plist.text = "Players in Zone:\n" + "\n".join(lines)
	plist.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(plist)

	var leave_btn := Button.new()
	leave_btn.text = "Save & Return to Title"
	leave_btn.custom_minimum_size = Vector2(0, 46)
	leave_btn.pressed.connect(func() -> void:
		if NetworkManager.is_authority() and not _me_data.is_empty():
			SaveService.save_mmo_character(_me_data)
		NetworkManager.disconnect_net()
		exit_to_title_requested.emit()
	)
	vb.add_child(leave_btn)

	var close_b := Button.new()
	close_b.text = "Close"
	close_b.custom_minimum_size = Vector2(0, 42)
	close_b.pressed.connect(_close_modals)
	vb.add_child(close_b)
