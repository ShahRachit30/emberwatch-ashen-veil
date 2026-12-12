class_name GameCommands
extends RefCounted

## Command constructors for the deterministic command/event loop.

const MOVE_STEP := "move_step"
const ATTACK := "attack"
const USE_ABILITY := "use_ability"
const USE_ITEM := "use_item"
const EQUIP := "equip"
const UNEQUIP := "unequip"
const MOVE_BAG_ITEM := "move_bag_item"
const ROTATE_BAG_ITEM := "rotate_bag_item"
const ASSIGN_QUICK_SLOT := "assign_quick_slot"
const DROP_ITEM := "drop_item"
const PICKUP := "pickup"
const INTERACT := "interact"
const DESCEND := "descend"
const WAIT := "wait"
const CHOOSE_PERK := "choose_perk"


static func move_step(dir: Vector2i) -> Dictionary:
	return {"type": MOVE_STEP, "dx": dir.x, "dy": dir.y}


static func attack(target_pos: Vector2i) -> Dictionary:
	return {"type": ATTACK, "x": target_pos.x, "y": target_pos.y}


static func use_ability(target_pos: Vector2i) -> Dictionary:
	return {"type": USE_ABILITY, "x": target_pos.x, "y": target_pos.y}


static func use_item(uid: int, target_pos: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	return {"type": USE_ITEM, "uid": uid, "x": target_pos.x, "y": target_pos.y}


static func equip(uid: int, slot: String = "") -> Dictionary:
	return {"type": EQUIP, "uid": uid, "slot": slot}


static func unequip(slot: String) -> Dictionary:
	return {"type": UNEQUIP, "slot": slot}


static func move_bag_item(uid: int, pos: Vector2i, rot: int) -> Dictionary:
	return {"type": MOVE_BAG_ITEM, "uid": uid, "x": pos.x, "y": pos.y, "rot": rot}


static func rotate_bag_item(uid: int) -> Dictionary:
	return {"type": ROTATE_BAG_ITEM, "uid": uid}


static func assign_quick_slot(uid: int, quick_index: int) -> Dictionary:
	return {"type": ASSIGN_QUICK_SLOT, "uid": uid, "quick_index": quick_index}


static func drop_item(uid: int) -> Dictionary:
	return {"type": DROP_ITEM, "uid": uid}


static func pickup() -> Dictionary:
	return {"type": PICKUP}


static func interact(pos: Vector2i) -> Dictionary:
	return {"type": INTERACT, "x": pos.x, "y": pos.y}


static func descend() -> Dictionary:
	return {"type": DESCEND}


static func wait() -> Dictionary:
	return {"type": WAIT}


static func choose_perk(perk_id: String) -> Dictionary:
	return {"type": CHOOSE_PERK, "perk_id": perk_id}
