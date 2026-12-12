class_name CombatResolver
extends RefCounted

## Deterministic combat formulas and combat preview calculator.


static func preview_attack(
	attacker: Actor,
	defender: Actor,
	dmg_range: Vector2i,
	balance: Dictionary,
	skill_multiplier: float = 1.0
) -> Dictionary:
	var cfg: Dictionary = balance.get("combat", {})
	var base_acc: float = float(cfg.get("base_accuracy", 80.0))
	var min_hit: float = float(cfg.get("min_hit_chance", 5.0))
	var max_hit: float = float(cfg.get("max_hit_chance", 95.0))
	var armour_k: float = float(cfg.get("armour_k", 100.0))
	var crit_mult: float = float(cfg.get("default_crit_multiplier", 1.5))

	var att_acc: float = attacker.stats.get_stat("accuracy", 0.0)
	var def_eva: float = defender.stats.get_stat("evasion", 0.0)
	var hit_chance: float = clampf(base_acc + att_acc - def_eva, min_hit, max_hit)

	var att_power: float = attacker.stats.get_stat("power", 0.0)
	var def_armour: float = maxf(0.0, defender.stats.get_stat("armour", 0.0))
	var crit_chance: float = clampf(attacker.stats.get_stat("crit_chance", 5.0), 0.0, 95.0)
	var mitigation: float = armour_k / (armour_k + def_armour)

	var min_raw: float = float(dmg_range.x) * maxf(0.25, 1.0 + att_power / 100.0) * skill_multiplier
	var max_raw: float = float(dmg_range.y) * maxf(0.25, 1.0 + att_power / 100.0) * skill_multiplier

	var min_dmg: int = maxi(1, int(round(min_raw * mitigation)))
	var max_dmg: int = maxi(min_dmg, int(round(max_raw * mitigation)))

	var crit_ignore: float = float(cfg.get("crit_armour_ignore", 0.5))
	var crit_mitigation: float = armour_k / (armour_k + def_armour * (1.0 - crit_ignore))
	var crit_dmg_max: int = maxi(max_dmg, int(round(max_raw * crit_mult * crit_mitigation)))

	return {
		"hit_chance": int(round(hit_chance)),
		"crit_chance": int(round(crit_chance)),
		"min_dmg": min_dmg,
		"max_dmg": max_dmg,
		"crit_max_dmg": crit_dmg_max,
	}


static func resolve_attack(
	rng: RandomNumberGenerator,
	attacker: Actor,
	defender: Actor,
	dmg_range: Vector2i,
	balance: Dictionary,
	skill_multiplier: float = 1.0,
	extra_status: Dictionary = {}
) -> Dictionary:
	var cfg: Dictionary = balance.get("combat", {})
	var base_acc: float = float(cfg.get("base_accuracy", 80.0))
	var min_hit: float = float(cfg.get("min_hit_chance", 5.0))
	var max_hit: float = float(cfg.get("max_hit_chance", 95.0))
	var armour_k: float = float(cfg.get("armour_k", 100.0))
	var crit_mult: float = float(cfg.get("default_crit_multiplier", 1.5))
	var crit_ignore: float = float(cfg.get("crit_armour_ignore", 0.5))

	var hit_chance: float = clampf(
		base_acc + attacker.stats.get_stat("accuracy", 0.0) - defender.stats.get_stat("evasion", 0.0),
		min_hit,
		max_hit
	)
	if rng.randf_range(0.0, 100.0) >= hit_chance:
		return {
			"hit": false,
			"crit": false,
			"damage": 0,
			"statuses_applied": [],
		}

	var crit_chance: float = attacker.stats.get_stat("crit_chance", 5.0)
	var is_crit: bool = rng.randf_range(0.0, 100.0) < crit_chance
	var roll: int = rng.randi_range(dmg_range.x, dmg_range.y)
	var att_power: float = attacker.stats.get_stat("power", 0.0)
	var raw: float = float(roll) * maxf(0.25, 1.0 + att_power / 100.0) * skill_multiplier
	if is_crit:
		raw *= crit_mult

	var def_armour: float = maxf(0.0, defender.stats.get_stat("armour", 0.0))
	if is_crit:
		def_armour *= (1.0 - crit_ignore)
	var mitigation: float = armour_k / (armour_k + def_armour)
	var final_dmg: int = maxi(1, int(round(raw * mitigation)))

	defender.hp = maxi(0, defender.hp - final_dmg)

	var applied: Array = []
	var def_res: float = clampf(defender.stats.get_stat("resistance", 0.0) / 100.0, 0.0, 0.85)

	# On-hit status modifiers from attacker gear/affixes/perks
	var on_hit_checks := [
		["bleed", attacker.stats.get_stat("bleed_on_hit", 0.0), 3, 2],
		["poison", attacker.stats.get_stat("poison_on_hit", 0.0), 3, 2],
		["burn", attacker.stats.get_stat("burn_on_hit", 0.0), 3, 3],
	]
	for entry in on_hit_checks:
		var chance_pct: float = float(entry[1])
		if chance_pct > 0.0:
			var eff_chance: float = (chance_pct / 100.0) * (1.0 - def_res)
			if rng.randf() < eff_chance:
				defender.apply_status(str(entry[0]), int(entry[2]), int(entry[3]))
				applied.append(str(entry[0]))

	if not extra_status.is_empty():
		var sid := str(extra_status.get("id", extra_status.get("status", "")))
		var s_chance: float = float(extra_status.get("chance", 0.5)) * (1.0 - def_res)
		if not sid.is_empty() and rng.randf() < s_chance:
			var dur: int = int(extra_status.get("duration", 3))
			var pot: int = int(extra_status.get("potency", 2))
			defender.apply_status(sid, dur, pot)
			applied.append(sid)

	return {
		"hit": true,
		"crit": is_crit,
		"damage": final_dmg,
		"statuses_applied": applied,
	}
