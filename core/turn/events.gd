class_name GameEvents
extends RefCounted

## Event constructors emitted by TurnManager for presentation playback.

const ENTITY_MOVED := "entity_moved"
const DAMAGE_DEALT := "damage_dealt"
const ATTACK_MISSED := "attack_missed"
const STATUS_APPLIED := "status_applied"
const STATUS_TICKED := "status_ticked"
const ITEM_PICKED_UP := "item_picked_up"
const ITEM_DROPPED := "item_dropped"
const ITEM_USED := "item_used"
const ENTITY_DIED := "entity_died"
const LEVEL_UP := "level_up"
const FLOOR_CHANGED := "floor_changed"
const DOOR_OPENED := "door_opened"
const TRAP_TRIGGERED := "trap_triggered"
const SHRINE_USED := "shrine_used"
const CHEST_OPENED := "chest_opened"
const MESSAGE_LOGGED := "message_logged"
const GAME_OVER := "game_over"


static func make(kind: String, payload: Dictionary = {}) -> Dictionary:
	var ev := payload.duplicate(true)
	ev["type"] = kind
	return ev
