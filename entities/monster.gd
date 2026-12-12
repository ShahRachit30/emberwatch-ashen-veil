class_name Monster
extends Actor

## Monster actor with data-driven AI behaviour, scaling, affixes, and boss phase support.

var def_id: String = ""
var glyph: String = "m"
var tags: Array[String] = []
var ai_behaviour: String = "melee_chaser"
var ai_state: String = "idle" # idle, alert, chase, attack, flee
var is_elite: bool = false
var affixes: Array = []
var damage_min: int = 3
var damage_max: int = 5
var attack_range: int = 1
var xp_reward: int = 10
var loot_chance: float = 0.25
var abilities: Array = []
var boss_phase: int = 1
var last_seen_player_pos: Vector2i = Vector2i(-1, -1)


static func create_from_def(
	m_id: int,
	def: Dictionary,
	depth: int,
	balance: Dictionary,
	elite: bool = false,
	rolled_affixes: Array = []
) -> Monster:
	var m := Monster.new()
	m.id = m_id
	m.def_id = str(def["id"])
	m.glyph = str(def.get("glyph", "m"))
	for t in def.get("tags", []):
		m.tags.append(str(t))
	m.ai_behaviour = str(def.get("ai_behaviour", "melee_chaser"))
	m.is_elite = elite
	m.affixes = rolled_affixes.duplicate(true)

	var sc: Dictionary = balance.get("scaling", {})
	var hp_mult: float = 1.0 + float(sc.get("monster_hp_per_depth", 0.14)) * float(depth)
	var dmg_mult: float = 1.0 + float(sc.get("monster_dmg_per_depth", 0.10)) * float(depth)
	if elite:
		hp_mult += float(sc.get("elite_hp_bonus", 0.40))
		dmg_mult += float(sc.get("elite_dmg_bonus", 0.20))

	var base_hp: int = maxi(1, int(round(float(def.get("hp", 12)) * hp_mult)))
	m.damage_min = maxi(1, int(round(float(def.get("damage_min", 3)) * dmg_mult)))
	m.damage_max = maxi(m.damage_min, int(round(float(def.get("damage_max", 5)) * dmg_mult)))
	m.attack_range = int(def.get("range", 1))
	m.xp_reward = int(round(float(def.get("xp", 10)) * (1.6 if elite else 1.0)))
	m.loot_chance = float(def.get("loot_chance", 0.25)) + (0.35 if elite else 0.0)
	m.abilities = def.get("abilities", []).duplicate(true)

	var base_stats := {
		"max_hp": base_hp,
		"power": 0,
		"accuracy": int(def.get("accuracy", 5)) + depth,
		"evasion": int(def.get("evasion", 5)),
		"armour": int(def.get("armour", 0)) + int(depth / 2.0),
		"crit_chance": int(def.get("crit_chance", 5)),
		"speed": int(def.get("speed", 100)),
		"tenacity": 10 if elite else 0,
		"resistance": 10 if elite else 0,
	}
	m.stats.set_base(base_stats)

	var prefix_name := ""
	if not m.affixes.is_empty():
		var af_mods: Dictionary = {}
		for af in m.affixes:
			if prefix_name.is_empty():
				prefix_name = str(af.get("name", "")) + " "
			var mods: Dictionary = af.get("modifiers", {})
			for k in mods.keys():
				af_mods[k] = float(af_mods.get(k, 0.0)) + float(mods[k])
		m.stats.set_layer("affixes", af_mods)

	var title := ("Elite " if elite else "") + prefix_name + str(def.get("name", "Monster"))
	m.actor_name = title.strip_edges()
	m.hp = m.get_max_hp()
	return m


func to_dict() -> Dictionary:
	var st_arr: Array = []
	for s in statuses:
		st_arr.append(s.to_dict())
	return {
		"id": id,
		"def_id": def_id,
		"actor_name": actor_name,
		"glyph": glyph,
		"tags": tags.duplicate(),
		"pos": [pos.x, pos.y],
		"hp": hp,
		"energy": energy,
		"base_stats": stats.base_stats.duplicate(true),
		"ai_behaviour": ai_behaviour,
		"ai_state": ai_state,
		"is_elite": is_elite,
		"affixes": affixes.duplicate(true),
		"damage_min": damage_min,
		"damage_max": damage_max,
		"attack_range": attack_range,
		"xp_reward": xp_reward,
		"loot_chance": loot_chance,
		"abilities": abilities.duplicate(true),
		"boss_phase": boss_phase,
		"last_seen_player_pos": [last_seen_player_pos.x, last_seen_player_pos.y],
		"statuses": st_arr,
	}


static func from_dict(d: Dictionary) -> Monster:
	var m := Monster.new()
	m.id = int(d.get("id", 0))
	m.def_id = str(d.get("def_id", ""))
	m.actor_name = str(d.get("actor_name", "Monster"))
	m.glyph = str(d.get("glyph", "m"))
	for t in d.get("tags", []):
		m.tags.append(str(t))
	var p_arr: Array = d.get("pos", [0, 0])
	m.pos = Vector2i(int(p_arr[0]), int(p_arr[1]))
	m.hp = int(d.get("hp", 10))
	m.energy = int(d.get("energy", 0))
	m.stats.set_base(d.get("base_stats", {}))
	m.ai_behaviour = str(d.get("ai_behaviour", "melee_chaser"))
	m.ai_state = str(d.get("ai_state", "idle"))
	m.is_elite = bool(d.get("is_elite", false))
	m.affixes = d.get("affixes", []).duplicate(true)
	if not m.affixes.is_empty():
		var af_mods: Dictionary = {}
		for af in m.affixes:
			var mods: Dictionary = af.get("modifiers", {})
			for k in mods.keys():
				af_mods[k] = float(af_mods.get(k, 0.0)) + float(mods[k])
		m.stats.set_layer("affixes", af_mods)
	m.damage_min = int(d.get("damage_min", 3))
	m.damage_max = int(d.get("damage_max", 5))
	m.attack_range = int(d.get("attack_range", 1))
	m.xp_reward = int(d.get("xp_reward", 10))
	m.loot_chance = float(d.get("loot_chance", 0.25))
	m.abilities = d.get("abilities", []).duplicate(true)
	m.boss_phase = int(d.get("boss_phase", 1))
	var ls: Array = d.get("last_seen_player_pos", [-1, -1])
	m.last_seen_player_pos = Vector2i(int(ls[0]), int(ls[1]))
	m.statuses.clear()
	for sd in d.get("statuses", []):
		m.statuses.append(StatusEffect.from_dict(sd))
	m.refresh_status_modifiers()
	return m
