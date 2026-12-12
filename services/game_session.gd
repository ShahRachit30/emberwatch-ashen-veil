extends Node

## Orchestrates active WorldState, TurnManager commands, auto-saving, and meta-progression.

signal world_updated(events: Array)
signal run_finished(summary: Dictionary)

var data: GameData = GameData.new()
var world: WorldState = null
var profile: Dictionary = {}
var last_run_summary: Dictionary = {}


func _ready() -> void:
	data.load_all("res://data")
	profile = SaveService.load_profile()


func start_new_run(seed_val: int, class_id: String) -> void:
	var actual_seed := seed_val
	if actual_seed <= 0:
		actual_seed = int(Time.get_unix_time_from_system()) & 0x7FFFFFFF
		if actual_seed <= 0:
			actual_seed = 1337
	world = TurnManager.new_run(actual_seed, class_id, data, SettingsService.hard_mode_unidentified)
	SaveService.save_run(world)
	var theme := data.get_theme_for_depth(world.floor_index)
	AudioBus.set_drone_frequency(float(theme.get("drone_freq", 55.0)))
	world_updated.emit([])


func continue_run() -> bool:
	var loaded := SaveService.load_run()
	if loaded == null:
		return false
	world = loaded
	FieldOfView.compute_fov(world.floor_map, world.player.pos, world.player.get_vision_radius(data.balance))
	var theme := data.get_theme_for_depth(world.floor_index)
	AudioBus.set_drone_frequency(float(theme.get("drone_freq", 55.0)))
	world_updated.emit([])
	return true


func submit_command(cmd: Dictionary) -> Array:
	if world == null or world.run_ended:
		return []
	var prev_floor := world.floor_index
	var events := TurnManager.submit(world, cmd, data)
	if world.floor_index != prev_floor:
		var theme := data.get_theme_for_depth(world.floor_index)
		AudioBus.set_drone_frequency(float(theme.get("drone_freq", 55.0)))

	if world.run_ended:
		_finalize_run()
	else:
		# Auto-save at the start of the next player turn boundary
		SaveService.save_run(world)

	world_updated.emit(events)
	if world.run_ended:
		run_finished.emit(last_run_summary)
	return events


func get_combat_preview(monster: Monster) -> Dictionary:
	if world == null or monster == null:
		return {}
	return CombatResolver.preview_attack(world.player, monster, world.player.get_weapon_damage_range(), data.balance)


func is_class_unlocked(class_id: String) -> bool:
	var unlocked: Array = profile.get("unlocked_classes", ["warden", "rogue"])
	if unlocked.has(class_id):
		return true
	var cls: Dictionary = data.classes.get(class_id, {})
	return bool(cls.get("unlocked_by_default", false))


func try_unlock_class(class_id: String) -> bool:
	if is_class_unlocked(class_id):
		return true
	var cls: Dictionary = data.classes.get(class_id, {})
	var cost: int = int(cls.get("unlock_cost", 9999))
	var embers: int = int(profile.get("embers", 0))
	if embers < cost:
		return false
	profile["embers"] = embers - cost
	var unlocked: Array = profile.get("unlocked_classes", ["warden", "rogue"])
	unlocked.append(class_id)
	profile["unlocked_classes"] = unlocked
	SaveService.save_profile(profile)
	return true


func _finalize_run() -> void:
	SaveService.clear_active_run()
	var p := world.player
	var earned_embers: int = world.floor_index * 15 + p.kills * 4 + (120 if world.victory else 0)
	profile["embers"] = int(profile.get("embers", 0)) + earned_embers
	profile["total_runs"] = int(profile.get("total_runs", 0)) + 1
	if world.victory:
		profile["victories"] = int(profile.get("victories", 0)) + 1
	profile["best_depth"] = maxi(int(profile.get("best_depth", 0)), world.floor_index)
	profile["total_kills"] = int(profile.get("total_kills", 0)) + p.kills

	var journal := _build_journal_entry(earned_embers)
	var entries: Array = profile.get("journal_entries", [])
	entries.push_front({
		"seed": world.run_seed,
		"class": p.actor_name,
		"floor": world.floor_index,
		"victory": world.victory,
		"cause": world.cause_of_death,
		"journal": journal,
	})
	if entries.size() > 15:
		entries.resize(15)
	profile["journal_entries"] = entries
	SaveService.save_profile(profile)

	last_run_summary = {
		"seed": world.run_seed,
		"class_name": p.actor_name,
		"level": p.level,
		"floor": world.floor_index,
		"turns": world.turn_count,
		"kills": p.kills,
		"damage_dealt": p.damage_dealt_total,
		"damage_taken": p.damage_taken_total,
		"victory": world.victory,
		"cause": world.cause_of_death,
		"embers_earned": earned_embers,
		"journal": journal,
		"replay_commands": world.command_log.size(),
	}


func _build_journal_entry(earned_embers: int) -> String:
	var p := world.player
	var theme := data.get_theme_for_depth(world.floor_index)
	var weapon_inst: ItemInstance = p.equipment.get("weapon", null)
	var weapon_name: String = weapon_inst.get_display_name() if weapon_inst != null else "bare fists"
	var torch_note := "their torch guttering out in the pitch black" if p.torch_fuel <= 0 else "by faint, steady torchlight"
	if world.victory:
		return (
			"JOURNAL — SEED %d\n"
			+ "The %s (Lv.%d) descended through all %d floors wielding %s, "
			+ "cutting down %d foes across %d turns. In the %s, Malakor fell, "
			+ "and the survivor emerged with +%d Embers."
		) % [world.run_seed, p.actor_name, p.level, world.floor_index, weapon_name, p.kills, world.turn_count, str(theme.get("name", "Sanctum")), earned_embers]
	return (
		"JOURNAL — SEED %d\n"
		+ "On Turn %d, in the %s (Floor %d), the %s (Lv.%d) fought with %s, %s. "
		+ "After slaying %d creatures and dealing %d damage, the run ended: %s. (+%d Embers)"
	) % [world.run_seed, world.turn_count, str(theme.get("name", "Crypt")), world.floor_index, p.actor_name, p.level, weapon_name, torch_note, p.kills, p.damage_dealt_total, world.cause_of_death, earned_embers]
