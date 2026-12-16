class_name MMOProjectileState
extends RefCounted

## Typed state for a live MMORPG projectile.

var id: int = 0
var owner_id: int = 0
var is_player: bool = true
var zone_id: String = ""
var pos: Vector2 = Vector2.ZERO
var vel: Vector2 = Vector2.ZERO
var range_left: float = 200.0
var mult: float = 1.0
var status_id: String = ""
var status_dur: float = 0.0
var color: String = "#ffaa44"


func to_snapshot() -> Dictionary:
	return {
		"i": id,
		"p": [int(round(pos.x)), int(round(pos.y))],
		"c": color,
	}


static func from_snapshot(d: Dictionary) -> MMOProjectileState:
	var pr := MMOProjectileState.new()
	pr.id = int(d.get("i", d.get("id", 0)))
	var pa: Array = d.get("p", d.get("pos", [0, 0]))
	pr.pos = Vector2(float(pa[0]), float(pa[1]))
	pr.color = str(d.get("c", d.get("color", "#ffaa44")))
	return pr
