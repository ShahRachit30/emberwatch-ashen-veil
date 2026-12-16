class_name MMOMonsterState
extends RefCounted

## Typed state for an active MMORPG monster or boss.

var id: int = 0
var def_id: String = ""
var monster_name: String = "Fiend"
var zone_id: String = ""
var pos: Vector2 = Vector2.ZERO
var spawn_pos: Vector2 = Vector2.ZERO
var facing: int = 1
var hp: int = 20
var max_hp: int = 20
var dmg_min: int = 3
var dmg_max: int = 6
var armour: int = 2
var evasion: int = 5
var speed: float = 70.0
var attack_range: float = 40.0
var ai_behaviour: String = "melee_chaser"
var xp_reward: int = 12
var loot_chance: float = 0.35
var depth: int = 1
var is_elite: bool = false
var is_boss: bool = false
var boss_phase: int = 1
var alive: bool = true
var respawn_timer: float = 0.0
var attack_cd: float = 0.0
var special_cd: float = 4.0
var cast_timer: float = 0.0
var cast_max: float = 0.0
var cast_name: String = ""
var cast_target: Vector2 = Vector2.ZERO
var cast_pct: float = 0.0
var aggro: Dictionary = {} # peer_id -> float threat
var statuses: Dictionary = {}
var status_list: Array[String] = []
var anim_t: float = 0.0


func to_snapshot() -> Dictionary:
	var c_pct: float = clampf(1.0 - cast_timer / maxf(0.01, cast_max), 0.0, 1.0) if cast_timer > 0.0 else 0.0
	return {
		"i": id,
		"d": def_id,
		"n": monster_name,
		"p": [int(round(pos.x)), int(round(pos.y))],
		"f": facing,
		"h": hp,
		"mh": max_hp,
		"e": 1 if is_elite else 0,
		"b": 1 if is_boss else 0,
		"at": (int(anim_t) % 2) if (not aggro.is_empty() or cast_timer > 0.0) else 0,
		"cn": cast_name,
		"cp": snappedf(c_pct, 0.05),
		"s": statuses.keys(),
	}


static func from_snapshot(d: Dictionary) -> MMOMonsterState:
	var m := MMOMonsterState.new()
	m.id = int(d.get("i", d.get("id", 0)))
	m.def_id = str(d.get("d", d.get("def_id", "")))
	m.monster_name = str(d.get("n", d.get("name", "Fiend")))
	var pa: Array = d.get("p", d.get("pos", [0, 0]))
	m.pos = Vector2(float(pa[0]), float(pa[1]))
	m.facing = int(d.get("f", d.get("facing", 1)))
	m.hp = int(d.get("h", d.get("hp", 20)))
	m.max_hp = int(d.get("mh", d.get("max_hp", 20)))
	m.is_elite = bool(d.get("e", d.get("is_elite", false)))
	m.is_boss = bool(d.get("b", d.get("is_boss", false)))
	m.anim_t = float(d.get("at", d.get("anim_t", 0.0)))
	m.cast_name = str(d.get("cn", d.get("cast_name", "")))
	m.cast_pct = float(d.get("cp", d.get("cast_pct", 0.0)))
	m.status_list.clear()
	for s in d.get("s", d.get("statuses", [])):
		m.status_list.append(str(s))
	return m
