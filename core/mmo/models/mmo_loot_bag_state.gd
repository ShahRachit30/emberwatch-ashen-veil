class_name MMOLootBagState
extends RefCounted

## Typed state for a physical ground loot bag drop.

var id: int = 0
var zone_id: String = ""
var pos: Vector2 = Vector2.ZERO
var gold: int = 0
var item_dict: Dictionary = {}
var ttl: float = 90.0
var has_item: bool = false


func to_snapshot() -> Dictionary:
	return {
		"i": id,
		"p": [int(round(pos.x)), int(round(pos.y))],
		"hi": 1 if not item_dict.is_empty() else 0,
	}


static func from_snapshot(d: Dictionary) -> MMOLootBagState:
	var bag := MMOLootBagState.new()
	bag.id = int(d.get("i", d.get("id", 0)))
	var pa: Array = d.get("p", d.get("pos", [0, 0]))
	bag.pos = Vector2(float(pa[0]), float(pa[1]))
	bag.has_item = bool(d.get("hi", d.get("has_item", false)))
	return bag
