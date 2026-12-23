class_name OnboardingManager
extends RefCounted

## Guided first-five-minutes onboarding state machine persisted on character saves.

const STEPS: Array[String] = [
	"move",
	"attack",
	"dodge",
	"skill",
	"loot",
	"open_bag",
	"place_item",
	"equip_item",
	"use_potion",
	"accept_quest",
	"enter_rift",
]

var step_index: int = 0
var completed: bool = false
var skipped: bool = false


func is_active() -> bool:
	return not completed and not skipped and step_index >= 0 and step_index < STEPS.size()


func current_step() -> String:
	if not is_active():
		return "done"
	return STEPS[step_index]


func record_action(action_id: String) -> bool:
	if not is_active():
		return false
	if STEPS[step_index] != action_id:
		return false
	step_index += 1
	if step_index >= STEPS.size():
		completed = true
	return true


func skip() -> void:
	skipped = true


func replay() -> void:
	step_index = 0
	completed = false
	skipped = false


func to_dict() -> Dictionary:
	return {
		"step": step_index,
		"completed": completed,
		"skipped": skipped,
	}


func load_from_dict(d: Dictionary) -> void:
	if d.is_empty():
		step_index = 0
		completed = false
		skipped = false
		return
	step_index = clampi(int(d.get("step", 0)), 0, STEPS.size())
	completed = bool(d.get("completed", false))
	skipped = bool(d.get("skipped", false))
	if step_index >= STEPS.size():
		completed = true


static func prompt_key_for_step(step_id: String, is_touch: bool) -> String:
	var suffix: String = "_TOUCH" if is_touch else "_KB"
	return "ONBOARD_%s%s" % [step_id.to_upper(), suffix]
