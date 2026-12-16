class_name TouchInventoryGrid
extends Control

## Touch-friendly interactive Backpack Tetris grid with drag-to-move and snap-to-fit.

signal item_selected(uid: int)
signal move_requested(uid: int, gx: int, gy: int, rot: int)

const CELL_PX := 42

var inventory: InventoryGrid = null
var selected_uid: int = -1

var _dragging_uid: int = -1
var _drag_touch_idx: int = -99
var _hover_cell: Vector2i = Vector2i(-1, -1)
var _hover_valid: bool = false


func _init() -> void:
	custom_minimum_size = Vector2(InventoryGrid.WIDTH * CELL_PX, InventoryGrid.HEIGHT * CELL_PX)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_STOP


func set_inventory(inv: InventoryGrid, p_selected_uid: int = -1) -> void:
	inventory = inv
	selected_uid = p_selected_uid
	if selected_uid >= 0 and (inventory == null or not inventory.items_by_uid.has(selected_uid)):
		selected_uid = -1
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if inventory == null:
		return
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed and _drag_touch_idx == -99:
			_begin_drag(st.position, st.index)
		elif not st.pressed and st.index == _drag_touch_idx:
			_end_drag(st.position)
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event
		if sd.index == _drag_touch_idx:
			_update_drag(sd.position)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and _drag_touch_idx == -99:
				_begin_drag(mb.position, -1)
			elif not mb.pressed and _drag_touch_idx == -1:
				_end_drag(mb.position)
	elif event is InputEventMouseMotion and _drag_touch_idx == -1:
		_update_drag((event as InputEventMouseMotion).position)


func _begin_drag(local_pos: Vector2, touch_idx: int) -> void:
	var cell := _pos_to_cell(local_pos)
	var uid := _uid_at_cell(cell)
	if uid < 0:
		return
	selected_uid = uid
	_dragging_uid = uid
	_drag_touch_idx = touch_idx
	_update_hover_snap(local_pos)
	item_selected.emit(uid)
	queue_redraw()


func _update_drag(local_pos: Vector2) -> void:
	if _dragging_uid < 0:
		return
	_update_hover_snap(local_pos)
	queue_redraw()


func _end_drag(local_pos: Vector2) -> void:
	var uid := _dragging_uid
	_dragging_uid = -1
	_drag_touch_idx = -99
	if uid >= 0 and inventory != null and inventory.items_by_uid.has(uid):
		_update_hover_snap(local_pos)
		var it: ItemInstance = inventory.items_by_uid[uid]
		if _hover_valid and _hover_cell != it.bag_pos:
			move_requested.emit(uid, _hover_cell.x, _hover_cell.y, it.rotation)
	_hover_cell = Vector2i(-1, -1)
	_hover_valid = false
	queue_redraw()


func _update_hover_snap(local_pos: Vector2) -> void:
	if inventory == null or not inventory.items_by_uid.has(_dragging_uid):
		_hover_valid = false
		return
	var it: ItemInstance = inventory.items_by_uid[_dragging_uid]
	var base := _pos_to_cell(local_pos)
	# Snap-to-fit: try exact cell first, then immediate 8 neighbors closest to touch
	var candidates: Array[Vector2i] = [base]
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			candidates.append(Vector2i(base.x + dx, base.y + dy))
	for c in candidates:
		if inventory.can_place(it, c, it.rotation, _dragging_uid):
			_hover_cell = c
			_hover_valid = true
			return
	_hover_cell = base
	_hover_valid = false


func _pos_to_cell(local_pos: Vector2) -> Vector2i:
	return Vector2i(
		clampi(int(floor(local_pos.x / CELL_PX)), 0, InventoryGrid.WIDTH - 1),
		clampi(int(floor(local_pos.y / CELL_PX)), 0, InventoryGrid.HEIGHT - 1)
	)


func _uid_at_cell(cell: Vector2i) -> int:
	if inventory == null:
		return -1
	var it := inventory.get_item_at(cell)
	return it.uid if it != null else -1


func _rarity_color(rarity: String) -> Color:
	match rarity:
		"uncommon": return Color(0.24, 0.64, 0.34, 0.78)
		"rare": return Color(0.25, 0.48, 0.88, 0.82)
		"epic": return Color(0.66, 0.32, 0.84, 0.85)
		"legendary": return Color(0.92, 0.62, 0.18, 0.90)
		_: return Color(0.32, 0.31, 0.35, 0.78)


func _draw() -> void:
	# Grid background
	for y in range(InventoryGrid.HEIGHT):
		for x in range(InventoryGrid.WIDTH):
			var r := Rect2(x * CELL_PX + 1, y * CELL_PX + 1, CELL_PX - 2, CELL_PX - 2)
			var unlocked := inventory == null or inventory.is_cell_unlocked(Vector2i(x, y))
			draw_rect(r, Color(0.08, 0.08, 0.10, 0.95) if unlocked else Color(0.03, 0.03, 0.04, 0.95), true)
			draw_rect(r, Color(0.22, 0.21, 0.24, 0.9) if unlocked else Color(0.14, 0.10, 0.12, 0.6), false, 1.0)

	if inventory == null:
		return

	var font := ThemeDB.fallback_font
	for uid_v in inventory.items_by_uid.keys():
		var uid: int = int(uid_v)
		if uid == _dragging_uid:
			continue
		var it: ItemInstance = inventory.items_by_uid[uid]
		var col := _rarity_color(it.rarity)
		var is_sel := uid == selected_uid
		for off in it.get_rotated_cells(it.rotation):
			var cx: int = it.bag_pos.x + off.x
			var cy: int = it.bag_pos.y + off.y
			var r := Rect2(cx * CELL_PX + 2, cy * CELL_PX + 2, CELL_PX - 4, CELL_PX - 4)
			draw_rect(r, col, true)
			draw_rect(r, Color(1.0, 0.88, 0.38) if is_sel else Color(0.75, 0.72, 0.68, 0.7), false, 2.0 if is_sel else 1.0)
		var tl := Vector2(it.bag_pos.x * CELL_PX + 5, it.bag_pos.y * CELL_PX + 16)
		draw_string(font, tl, it.get_display_name().substr(0, 6), HORIZONTAL_ALIGNMENT_LEFT, CELL_PX * 2, 10, Color(0.96, 0.96, 0.92))

	# Snap-to-fit drag ghost
	if _dragging_uid >= 0 and inventory.items_by_uid.has(_dragging_uid):
		var dit: ItemInstance = inventory.items_by_uid[_dragging_uid]
		var gcol := Color(0.32, 0.92, 0.45, 0.45) if _hover_valid else Color(0.95, 0.25, 0.25, 0.45)
		for off in dit.get_rotated_cells(dit.rotation):
			var gx: int = _hover_cell.x + off.x
			var gy: int = _hover_cell.y + off.y
			if gx >= 0 and gx < InventoryGrid.WIDTH and gy >= 0 and gy < InventoryGrid.HEIGHT:
				draw_rect(Rect2(gx * CELL_PX + 2, gy * CELL_PX + 2, CELL_PX - 4, CELL_PX - 4), gcol, true)
