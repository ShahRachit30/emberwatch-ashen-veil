class_name Player
extends Actor

## Player state: class, XP/level, perks, equipment slots, quick slots, backpack, torch.

var class_id: String = "warden"
var level: int = 1
var xp: int = 0
var xp_to_next: int = 20
var perks: Array = [] # Array of perk dicts
var pending_perk_choices: Array = [] # Non-empty while waiting for ChoosePerk command

var equipment: Dictionary = {
	"weapon": null,
	"armour": null,
	"trinket_1": null,
	"trinket_2": null,
}
var quick_slots: Array = [null, null, null, null] # 4 slots of ItemInstance or null
var inventory: InventoryGrid = InventoryGrid.new()

var torch_fuel: int = 120
var max_torch_fuel: int = 120
var ability: Dictionary = {}
var ability_cooldown: int = 0
var permanent_bonus_hp: int = 0
var kills: int = 0
var damage_dealt_total: int = 0
var damage_taken_total: int = 0


func _init() -> void:
	id = 1
	actor_name = "Wanderer"


func get_vision_radius(balance: Dictionary) -> int:
	var t_cfg: Dictionary = balance.get("torch", {})
	var base_rad: int = int(t_cfg.get("dark_radius", 2))
	if torch_fuel > int(max_torch_fuel * 0.35):
		base_rad = int(t_cfg.get("bright_radius", 7))
	elif torch_fuel > 0:
		base_rad = int(t_cfg.get("dim_radius", 4))
	return clampi(base_rad + int(round(stats.get_stat("torch_radius", 0.0))), 2, 11)


func get_weapon_damage_range() -> Vector2i:
	var w: ItemInstance = equipment.get("weapon", null)
	if w != null:
		return Vector2i(maxi(1, w.damage_min), maxi(1, w.damage_max))
	return Vector2i(3, 5)


func get_attack_range() -> int:
	var w: ItemInstance = equipment.get("weapon", null)
	if w != null:
		return maxi(1, w.attack_range)
	return 1


func recompute_all_modifiers() -> void:
	# Equipment layer
	var eq_mods: Dictionary = {}
	var eq_keys := ["weapon", "armour", "trinket_1", "trinket_2"]
	for slot_name in eq_keys:
		var it: ItemInstance = equipment.get(slot_name, null)
		if it != null:
			var mods := it.get_total_modifiers()
			for k in mods.keys():
				eq_mods[k] = float(eq_mods.get(k, 0.0)) + float(mods[k])
	stats.set_layer("equipment", eq_mods)

	# Perks + permanent HP bonus layer
	var pk_mods: Dictionary = {"max_hp": permanent_bonus_hp + (level - 1) * 5}
	var bag_bonus: int = 0
	for pk in perks:
		var mods: Dictionary = pk.get("modifiers", {})
		for k in mods.keys():
			if k == "bag_bonus":
				bag_bonus += int(mods[k])
			elif k != "instant_heal":
				pk_mods[k] = float(pk_mods.get(k, 0.0)) + float(mods[k])
	stats.set_layer("perks", pk_mods)

	# Backpack passive relics + synergies
	var relic_mods := inventory.get_passive_relic_modifiers()
	if relic_mods.has("bag_bonus"):
		bag_bonus += int(relic_mods["bag_bonus"])
	inventory.set_bonus_cells(bag_bonus)
	stats.set_layer("relics", relic_mods)
	stats.set_layer("synergies", inventory.synergy_modifiers)

	refresh_status_modifiers()
	hp = mini(hp, get_max_hp())


func equip_item(item: ItemInstance, target_slot: String = "") -> ItemInstance:
	item.identified = true
	var slot_key := target_slot
	if slot_key.is_empty():
		if item.slot == "trinket":
			slot_key = "trinket_1" if equipment["trinket_1"] == null else ("trinket_2" if equipment["trinket_2"] == null else "trinket_1")
		elif item.slot == "weapon" or item.slot == "armour":
			slot_key = item.slot
		else:
			return null
	var prev: ItemInstance = equipment.get(slot_key, null)
	equipment[slot_key] = item
	recompute_all_modifiers()
	return prev


func to_dict() -> Dictionary:
	var eq_dict: Dictionary = {}
	for k in equipment.keys():
		eq_dict[k] = equipment[k].to_dict() if equipment[k] != null else null
	var qs_arr: Array = []
	for q in quick_slots:
		qs_arr.append(q.to_dict() if q != null else null)
	var st_arr: Array = []
	for s in statuses:
		st_arr.append(s.to_dict())
	return {
		"id": id,
		"actor_name": actor_name,
		"class_id": class_id,
		"pos": [pos.x, pos.y],
		"hp": hp,
		"energy": energy,
		"base_stats": stats.base_stats.duplicate(true),
		"level": level,
		"xp": xp,
		"xp_to_next": xp_to_next,
		"perks": perks.duplicate(true),
		"pending_perk_choices": pending_perk_choices.duplicate(true),
		"equipment": eq_dict,
		"quick_slots": qs_arr,
		"inventory": inventory.to_dict(),
		"torch_fuel": torch_fuel,
		"max_torch_fuel": max_torch_fuel,
		"ability": ability.duplicate(true),
		"ability_cooldown": ability_cooldown,
		"permanent_bonus_hp": permanent_bonus_hp,
		"kills": kills,
		"damage_dealt_total": damage_dealt_total,
		"damage_taken_total": damage_taken_total,
		"statuses": st_arr,
	}


static func from_dict(d: Dictionary) -> Player:
	var p := Player.new()
	p.id = int(d.get("id", 1))
	p.actor_name = str(d.get("actor_name", "Wanderer"))
	p.class_id = str(d.get("class_id", "warden"))
	var pos_arr: Array = d.get("pos", [0, 0])
	p.pos = Vector2i(int(pos_arr[0]), int(pos_arr[1]))
	p.hp = int(d.get("hp", 30))
	p.energy = int(d.get("energy", 0))
	p.stats.set_base(d.get("base_stats", {}))
	p.level = int(d.get("level", 1))
	p.xp = int(d.get("xp", 0))
	p.xp_to_next = int(d.get("xp_to_next", 20))
	p.perks = d.get("perks", []).duplicate(true)
	p.pending_perk_choices = d.get("pending_perk_choices", []).duplicate(true)
	var eq_d: Dictionary = d.get("equipment", {})
	for k in ["weapon", "armour", "trinket_1", "trinket_2"]:
		var val = eq_d.get(k, null)
		p.equipment[k] = ItemInstance.from_dict(val) if val is Dictionary else null
	var qs_arr: Array = d.get("quick_slots", [null, null, null, null])
	for i in range(4):
		if i < qs_arr.size() and qs_arr[i] is Dictionary:
			p.quick_slots[i] = ItemInstance.from_dict(qs_arr[i])
		else:
			p.quick_slots[i] = null
	p.inventory = InventoryGrid.from_dict(d.get("inventory", {}))
	p.torch_fuel = int(d.get("torch_fuel", 120))
	p.max_torch_fuel = int(d.get("max_torch_fuel", 120))
	p.ability = d.get("ability", {}).duplicate(true)
	p.ability_cooldown = int(d.get("ability_cooldown", 0))
	p.permanent_bonus_hp = int(d.get("permanent_bonus_hp", 0))
	p.kills = int(d.get("kills", 0))
	p.damage_dealt_total = int(d.get("damage_dealt_total", 0))
	p.damage_taken_total = int(d.get("damage_taken_total", 0))
	p.statuses.clear()
	for sd in d.get("statuses", []):
		p.statuses.append(StatusEffect.from_dict(sd))
	p.recompute_all_modifiers()
	return p
