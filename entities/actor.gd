class_name Actor
extends RefCounted

## Base actor in the deterministic world state (no Node dependencies).

var id: int = 0
var actor_name: String = "Actor"
var pos: Vector2i = Vector2i.ZERO
var hp: int = 10
var energy: int = 0
var stats: StatBlock = StatBlock.new()
var statuses: Array[StatusEffect] = []


func is_alive() -> bool:
	return hp > 0


func get_max_hp() -> int:
	return maxi(1, int(round(stats.get_stat("max_hp", 10.0))))


func get_speed() -> int:
	return maxi(25, int(round(stats.get_stat("speed", 100.0))))


func has_status(status_id: String) -> bool:
	for s in statuses:
		if s.id == status_id and s.duration > 0:
			return true
	return false


func apply_status(status_id: String, duration: int, potency: int = 1) -> void:
	var tenacity: float = stats.get_stat("tenacity", 0.0)
	var final_dur: int = maxi(1, int(round(float(duration) * (1.0 - tenacity / 100.0))))
	for s in statuses:
		if s.id == status_id:
			s.merge(final_dur, potency)
			refresh_status_modifiers()
			return
	var se := StatusEffect.new(status_id, final_dur, potency)
	statuses.append(se)
	refresh_status_modifiers()


func remove_status(status_id: String) -> void:
	for i in range(statuses.size() - 1, -1, -1):
		if statuses[i].id == status_id:
			statuses.remove_at(i)
	refresh_status_modifiers()


func clear_negative_statuses() -> void:
	for i in range(statuses.size() - 1, -1, -1):
		var sid: String = statuses[i].id
		if sid != "buff_armour" and sid != "buff_evasion":
			statuses.remove_at(i)
	refresh_status_modifiers()


func refresh_status_modifiers() -> void:
	var combined: Dictionary = {}
	for s in statuses:
		var mods := s.get_stat_modifiers()
		for k in mods.keys():
			combined[k] = float(combined.get(k, 0.0)) + float(mods[k])
	stats.set_layer("statuses", combined)
