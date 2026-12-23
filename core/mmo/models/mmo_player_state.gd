class_name MMOPlayerState
extends RefCounted

## Typed state for an active MMORPG player (or synced remote/AI avatar).

var peer_id: int = 0
var player_id: String = "" # server-only authenticated identity (not broadcast publicly)
var player_name: String = "Hero"
var class_id: String = "warden"
var core: Player = Player.new()
var zone_id: String = "emberwatch_hub"
var pos: Vector2 = Vector2.ZERO
var facing: int = 1
var move_vec: Vector2 = Vector2.ZERO
var aim_pos: Vector2 = Vector2.ZERO
var hp: int = 100
var max_hp: int = 100
var mana: float = 100.0
var max_mana: float = 100.0
var gold: int = 50
var weapon_upgrade: int = 0
var armour_upgrade: int = 0
var cooldowns: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
var dash_cd: float = 0.0
var invuln_timer: float = 0.0
var cast_timer: float = 0.0
var cast_max: float = 0.0
var cast_skill_idx: int = -1
var cast_aim: Vector2 = Vector2.ZERO
var cast_pct: float = 0.0
var statuses: Dictionary = {} # status_id -> {"dur": float, "pot": int, "tick": float}
var status_list: Array[String] = [] # populated on client from snapshot
var buffs: Dictionary = {} # buff_id -> {"dur": float, "mods": Dict}
var quests: Dictionary = {}
var talents: Dictionary = {} # talent_id -> rank int
var unspent_talents: int = 0
var alive: bool = true
var respawn_timer: float = 0.0
var anim_t: float = 0.0
var moving: bool = false
var attack_anim: float = 0.0
var is_ai: bool = false
var level: int = 1
var last_acked_input_seq: int = 0
var party_id: String = ""
var rift_instance_id: String = ""
var rift_summary: Dictionary = {}
var onboarding: Dictionary = {"step": 0, "completed": false, "skipped": false}


func to_snapshot() -> Dictionary:
	var c_pct: float = clampf(1.0 - cast_timer / maxf(0.01, cast_max), 0.0, 1.0) if cast_timer > 0.0 else 0.0
	var st_arr: Array = statuses.keys()
	return {
		"i": peer_id,
		"n": player_name,
		"c": class_id,
		"p": [int(round(pos.x)), int(round(pos.y))],
		"f": facing,
		"h": hp,
		"mh": max_hp,
		"m": int(mana),
		"mm": int(max_mana),
		"l": core.level if core != null else level,
		"a": 1 if alive else 0,
		"mv": 1 if moving else 0,
		"at": (int(anim_t) % 4) if (moving or attack_anim > 0.0) else 0,
		"aa": snappedf(attack_anim, 0.05),
		"cp": snappedf(c_pct, 0.05),
		"s": st_arr,
		"ai": 1 if is_ai else 0,
	}


static func from_snapshot(d: Dictionary) -> MMOPlayerState:
	var p := MMOPlayerState.new()
	p.peer_id = int(d.get("i", d.get("id", 0)))
	p.player_name = str(d.get("n", d.get("name", "Hero")))
	p.class_id = str(d.get("c", d.get("class_id", "warden")))
	var pa: Array = d.get("p", d.get("pos", [0, 0]))
	p.pos = Vector2(float(pa[0]), float(pa[1]))
	p.facing = int(d.get("f", d.get("facing", 1)))
	p.hp = int(d.get("h", d.get("hp", 100)))
	p.max_hp = int(d.get("mh", d.get("max_hp", 100)))
	p.mana = float(d.get("m", d.get("mana", 100)))
	p.max_mana = float(d.get("mm", d.get("max_mana", 100)))
	p.level = int(d.get("l", d.get("level", 1)))
	p.alive = bool(d.get("a", d.get("alive", true)))
	p.moving = bool(d.get("mv", d.get("moving", false)))
	p.anim_t = float(d.get("at", d.get("anim_t", 0.0)))
	p.attack_anim = float(d.get("aa", d.get("attack_anim", 0.0)))
	p.cast_pct = float(d.get("cp", d.get("cast_pct", 0.0)))
	p.is_ai = bool(d.get("ai", d.get("is_ai", false)))
	p.status_list.clear()
	for s in d.get("s", d.get("statuses", [])):
		p.status_list.append(str(s))
	return p


func to_me_dict() -> Dictionary:
	return {
		"zone_id": zone_id,
		"px": int(round(pos.x)),
		"py": int(round(pos.y)),
		"ak": last_acked_input_seq,
		"gold": gold,
		"xp": core.xp,
		"xp_to_next": core.xp_to_next,
		"cooldowns": cooldowns.duplicate(),
		"dash_cd": dash_cd,
		"weapon_upgrade": weapon_upgrade,
		"armour_upgrade": armour_upgrade,
		"quests": quests.duplicate(true),
		"talents": talents.duplicate(true),
		"unspent_talents": unspent_talents,
		"party_id": party_id,
		"rift": rift_summary.duplicate(true),
		"onboarding": onboarding.duplicate(true),
		"player_core": core.to_dict(),
		"stats": core.stats.get_all(),
	}
