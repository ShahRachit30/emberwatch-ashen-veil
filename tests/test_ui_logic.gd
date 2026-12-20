extends RefCounted

## Tests TouchInventoryGrid snap-to-fit and TouchControls mobile layout mirroring.


func run(data: GameData, t: TestContext) -> void:
	print("[UILogic] Testing TouchInventoryGrid Snap-to-Fit & TouchControls Layout...")
	var grid := InventoryGrid.new()
	var sw := LootGenerator.create_item_by_id(101, "iron_shortsword", data, "common", true)
	t.check(grid.place_item(sw, Vector2i(0, 0), 0), "Place sword at (0,0)")

	var tg := TouchInventoryGrid.new()
	tg.set_inventory(grid, sw.uid)
	tg._begin_drag(Vector2(10, 10), -1)
	tg._update_drag(Vector2(2 * TouchInventoryGrid.CELL_PX + 10, 1 * TouchInventoryGrid.CELL_PX + 10))
	t.check(tg._hover_valid and tg._hover_cell == Vector2i(2, 1), "Touch drag snaps to hovered valid Tetris cell (2,1)")
	tg.free()

	var tc := TouchControls.new()
	tc.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tc.size = Vector2(1280, 720)
	tc._build_buttons()
	tc.apply_layout(false)
	var r_joy_x: float = tc._joy_origin.x
	tc.apply_layout(true)
	var l_joy_x: float = tc._joy_origin.x
	t.check(r_joy_x < 400.0 and l_joy_x > 880.0, "TouchControls mirrors joystick cleanly on left-handed layout")
	for c in tc._action_cluster.get_children():
		if c is Button:
			t.check((c as Button).custom_minimum_size.y >= 48.0, "Touch action button meets >=48dp minimum height")
	tc.free()
