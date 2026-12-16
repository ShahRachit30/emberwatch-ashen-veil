class_name MMOTelegraphState
extends RefCounted

## Typed state for a timed AoE ground telegraph.

var id: int = 0
var zone_id: String = ""
var pos: Vector2 = Vector2.ZERO
var radius: float = 48.0
var timer: float = 0.5
var max_timer: float = 0.5
var pct: float = 0.0
var is_player: bool = false
var owner_id: int = 0
var damage: int = 10
var status_id: String = ""
var status_dur: float = 0.0
var color: String = "#ff3838"


func to_snapshot() -> Dictionary:
	var p_val: float = clampf(1.0 - timer / maxf(0.01, max_timer), 0.0, 1.0)
	return {
		"i": id,
		"p": [int(round(pos.x)), int(round(pos.y))],
		"r": int(round(radius)),
		"pc": snappedf(p_val, 0.02),
		"c": color,
	}


static func from_snapshot(d: Dictionary) -> MMOTelegraphState:
	var tg := MMOTelegraphState.new()
	tg.id = int(d.get("i", d.get("id", 0)))
	var pa: Array = d.get("p", d.get("pos", [0, 0]))
	tg.pos = Vector2(float(pa[0]), float(pa[1]))
	tg.radius = float(d.get("r", d.get("radius", 48.0)))
	tg.pct = float(d.get("pc", d.get("pct", 0.0)))
	tg.color = str(d.get("c", d.get("color", "#ff3838")))
	return tg
