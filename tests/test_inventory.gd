extends RefCounted

## Tests InventoryGrid Tetris placement, rotation, collision, and adjacent synergies.


func run(data: GameData, t: TestContext) -> void:
	print("[Inventory] Testing InventoryGrid Tetris, Rotation & Synergies...")
	var inv := InventoryGrid.new()
	var sword := LootGenerator.create_item_by_id(1, "iron_shortsword", data)
	var whet := LootGenerator.create_item_by_id(2, "whetstone", data)
	t.check(inv.place_item(sword, Vector2i(0, 0), 0), "Sword fits at 0,0")
	t.check(not inv.place_item(whet, Vector2i(0, 1), 0), "Collision at 0,1 must fail")
	t.check(inv.place_item(whet, Vector2i(1, 0), 0), "Whetstone adjacent at 1,0 fits")
	t.check(inv.active_synergies.size() >= 1, "Adjacent iron items must trigger Ironclad synergy")
	t.check(int(inv.synergy_modifiers.get("armour", 0)) >= 3, "Ironclad synergy grants +3 armour")
	t.check(inv.rotate_item(sword.uid), "Sword should rotate when space is free below/right")
