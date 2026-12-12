class_name StatusEffect
extends RefCounted

## Status effects with distinct stacking rules:
## - poison: stacks intensity (potency), refreshes duration if longer
## - bleed: stacks duration, keeps max potency
## - burn: refreshes duration, does not stack potency
## - stun / slow / weakness / buff_armour / buff_evasion: refreshes duration

var id: String = ""
var duration: int = 1
var potency: int = 1
var stacks: int = 1


func _init(p_id: String = "", p_duration: int = 1, p_potency: int = 1) -> void:
	id = p_id
	duration = p_duration
	potency = p_potency
	stacks = 1


func merge(new_duration: int, new_potency: int) -> void:
	match id:
		"poison":
			stacks += 1
			potency += new_potency
			duration = maxi(duration, new_duration)
		"bleed":
			duration += new_duration
			potency = maxi(potency, new_potency)
		"burn":
			duration = maxi(duration, new_duration)
			potency = maxi(potency, new_potency)
		_:
			duration = maxi(duration, new_duration)
			potency = maxi(potency, new_potency)


func get_stat_modifiers() -> Dictionary:
	match id:
		"slow":
			return {"speed": -30}
		"weakness":
			return {"power": -20}
		"buff_armour":
			return {"armour": potency}
		"buff_evasion":
			return {"evasion": potency}
		_:
			return {}


func is_dot() -> bool:
	return id == "poison" or id == "bleed" or id == "burn"


func tick_damage() -> int:
	if is_dot():
		return maxi(1, potency)
	return 0


func display_label() -> String:
	match id:
		"poison":
			return "PSN(%d/%dt)" % [potency, duration]
		"bleed":
			return "BLD(%d/%dt)" % [potency, duration]
		"burn":
			return "BRN(%d/%dt)" % [potency, duration]
		"stun":
			return "STN(%dt)" % duration
		"slow":
			return "SLW(%dt)" % duration
		"weakness":
			return "WKN(%dt)" % duration
		"buff_armour":
			return "WRD(+%d/%dt)" % [potency, duration]
		"buff_evasion":
			return "SMK(+%d/%dt)" % [potency, duration]
		_:
			return "%s(%dt)" % [id.to_upper(), duration]


func to_dict() -> Dictionary:
	return {
		"id": id,
		"duration": duration,
		"potency": potency,
		"stacks": stacks,
	}


static func from_dict(d: Dictionary) -> StatusEffect:
	var se := StatusEffect.new(str(d.get("id", "")), int(d.get("duration", 1)), int(d.get("potency", 1)))
	se.stacks = int(d.get("stacks", 1))
	return se
