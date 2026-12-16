class_name MMOAllyState
extends RefCounted

## Typed state for a roaming AI adventurer ally.

var id: int = 0
var ally_name: String = "Ally"
var class_id: String = "warden"
var zone_id: String = "ashen_outskirts"
var pos: Vector2 = Vector2.ZERO
var home_pos: Vector2 = Vector2.ZERO
var facing: int = 1
var hp: int = 140
var max_hp: int = 140
var level: int = 3
var attack_cd: float = 0.0
var alive: bool = true
var respawn_timer: float = 0.0
var anim_t: float = 0.0


func to_snapshot() -> Dictionary:
	return {
		"i": id,
		"n": ally_name + " [AI]",
		"c": class_id,
		"p": [int(round(pos.x)), int(round(pos.y))],
		"f": facing,
		"h": hp,
		"mh": max_hp,
		"m": 100,
		"mm": 100,
		"l": level,
		"a": 1 if alive else 0,
		"mv": 1,
		"at": snappedf(anim_t, 0.05),
		"aa": 0.0,
		"cp": 0.0,
		"s": [],
		"ai": 1,
	}


static func from_snapshot(d: Dictionary) -> MMOAllyState:
	var a := MMOAllyState.new()
	a.id = int(d.get("i", d.get("id", 0)))
	a.ally_name = str(d.get("n", d.get("name", "Ally")))
	a.class_id = str(d.get("c", d.get("class_id", "warden")))
	var pa: Array = d.get("p", d.get("pos", [0, 0]))
	a.pos = Vector2(float(pa[0]), float(pa[1]))
	a.facing = int(d.get("f", d.get("facing", 1)))
	a.hp = int(d.get("h", d.get("hp", 140)))
	a.max_hp = int(d.get("mh", d.get("max_hp", 140)))
	a.level = int(d.get("l", d.get("level", 3)))
	a.alive = bool(d.get("a", d.get("alive", true)))
	a.anim_t = float(d.get("at", d.get("anim_t", 0.0)))
	return a
