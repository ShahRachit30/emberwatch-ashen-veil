class_name TurnManager
extends RefCounted

## Deterministic command processor and energy-based turn scheduler.


static func new_run(
	seed_val: int,
	class_id: String,
	data: GameData,
	hard_mode_unidentified: bool = false
) -> WorldState:
	var ws := WorldState.new()
	ws.run_seed = seed_val
	ws.rng.reseed(seed_val)
	ws.hard_mode_unidentified = hard_mode_unidentified

	var cls: Dictionary = data.classes.get(class_id, data.classes_list[0])
	var p := Player.new()
	p.class_id = str(cls["id"])
	p.actor_name = str(cls["name"])
	p.stats.set_base(cls.get("stats", {}))
	p.ability = cls.get("ability", {}).duplicate(true)
	p.energy = 100
	p.max_torch_fuel = int(data.balance.get("torch", {}).get("max_fuel", 120))
	p.torch_fuel = p.max_torch_fuel
	p.xp_to_next = _calc_xp_to_next(1, data.balance)

	# Grant starting gear and items
	for item_id in cls.get("starting_items", []):
		var it := LootGenerator.create_item_by_id(ws.allocate_uid(), str(item_id), data, "common", true)
		if it == null:
			continue
		if it.slot == "weapon" and p.equipment["weapon"] == null:
			p.equip_item(it, "weapon")
		elif it.slot == "armour" and p.equipment["armour"] == null:
			p.equip_item(it, "armour")
		elif it.category == "consumable":
			var placed_qs := false
			for qi in range(4):
				if p.quick_slots[qi] == null:
					p.quick_slots[qi] = it
					placed_qs = true
					break
			if not placed_qs:
				p.inventory.add_auto(it)
		else:
			p.inventory.add_auto(it)

	p.recompute_all_modifiers()
	p.hp = p.get_max_hp()
	ws.player = p

	DungeonGenerator.generate_floor(ws, data, 1)
	var theme := data.get_theme_for_depth(1)
	ws.add_message("Entered Floor 1: %s (Seed %d)." % [str(theme.get("name", "Crypt")), seed_val])
	return ws


static func submit(ws: WorldState, cmd: Dictionary, data: GameData) -> Array:
	var events: Array = []
	if ws.run_ended:
		return events

	var cmd_type := str(cmd.get("type", ""))
	ws.command_log.append(cmd.duplicate(true))

	# While waiting for perk selection, only allow CHOOSE_PERK or inventory inspection commands
	if not ws.player.pending_perk_choices.is_empty() and cmd_type != GameCommands.CHOOSE_PERK:
		events.append(GameEvents.make(GameEvents.MESSAGE_LOGGED, {"text": "Choose a level-up perk first."}))
		return events

	var turn_consumed := false

	match cmd_type:
		GameCommands.CHOOSE_PERK:
			_handle_choose_perk(ws, str(cmd.get("perk_id", "")), events)
			return events
		GameCommands.MOVE_BAG_ITEM:
			var it := _find_owned_item(ws.player, int(cmd.get("uid", 0)))
			if it != null:
				ws.player.inventory.place_item(it, Vector2i(int(cmd.get("x", 0)), int(cmd.get("y", 0))), int(cmd.get("rot", it.rotation)))
				ws.player.recompute_all_modifiers()
			return events
		GameCommands.ROTATE_BAG_ITEM:
			ws.player.inventory.rotate_item(int(cmd.get("uid", 0)))
			ws.player.recompute_all_modifiers()
			return events
		GameCommands.ASSIGN_QUICK_SLOT:
			_handle_assign_quick_slot(ws.player, int(cmd.get("uid", 0)), int(cmd.get("quick_index", 0)))
			return events
		GameCommands.EQUIP:
			_handle_equip(ws, int(cmd.get("uid", 0)), str(cmd.get("slot", "")), events)
			return events
		GameCommands.UNEQUIP:
			_handle_unequip(ws, str(cmd.get("slot", "")), events)
			return events
		GameCommands.DROP_ITEM:
			_handle_drop_item(ws, int(cmd.get("uid", 0)), events)
			return events
		GameCommands.MOVE_STEP:
			turn_consumed = _handle_move_step(ws, Vector2i(int(cmd.get("dx", 0)), int(cmd.get("dy", 0))), data, events)
		GameCommands.ATTACK:
			turn_consumed = _handle_attack(ws, Vector2i(int(cmd.get("x", 0)), int(cmd.get("y", 0))), data, events)
		GameCommands.USE_ABILITY:
			turn_consumed = _handle_use_ability(ws, Vector2i(int(cmd.get("x", 0)), int(cmd.get("y", 0))), data, events)
		GameCommands.USE_ITEM:
			turn_consumed = _handle_use_item(ws, int(cmd.get("uid", 0)), Vector2i(int(cmd.get("x", -1)), int(cmd.get("y", -1))), data, events)
		GameCommands.PICKUP:
			turn_consumed = _handle_pickup(ws, events)
		GameCommands.INTERACT:
			turn_consumed = _handle_interact(ws, Vector2i(int(cmd.get("x", 0)), int(cmd.get("y", 0))), data, events)
		GameCommands.DESCEND:
			turn_consumed = _handle_descend(ws, data, events)
		GameCommands.WAIT:
			turn_consumed = true
			events.append(GameEvents.make(GameEvents.MESSAGE_LOGGED, {"text": "You wait and listen in the dark."}))

	if not turn_consumed:
		return events

	# Advance energy-based turns and end-of-turn ticks
	ws.turn_count += 1
	ws.player.energy -= 100
	if ws.player.ability_cooldown > 0:
		ws.player.ability_cooldown -= 1

	# Torch burn
	var burn: int = int(data.balance.get("torch", {}).get("burn_per_turn", 1))
	ws.player.torch_fuel = maxi(0, ws.player.torch_fuel - burn)
	if ws.player.torch_fuel == 25:
		_log(ws, events, "Your torch flickers low.")
	elif ws.player.torch_fuel == 0 and burn > 0:
		_log(ws, events, "Your torch dies! Darkness presses in.")

	# Status ticks on player
	_tick_actor_statuses(ws, ws.player, events)
	if not ws.player.is_alive():
		_finish_death(ws, "Succumbed to afflictions", events)
		return events

	# Run monster turns until player reaches >= 100 energy
	var safety: int = 0
	while ws.player.energy < 100 and not ws.run_ended and safety < 40:
		safety += 1
		ws.player.energy += ws.player.get_speed()
		for m in ws.monsters:
			if m.is_alive():
				m.energy += m.get_speed()

		# Collect ready monsters and sort deterministically
		var acting_loop: int = 0
		while acting_loop < 12 and not ws.run_ended:
			acting_loop += 1
			var ready: Array[Monster] = []
			for m in ws.monsters:
				if m.is_alive() and m.energy >= 100:
					ready.append(m)
			if ready.is_empty():
				break
			ready.sort_custom(func(a: Monster, b: Monster) -> bool:
				if a.energy != b.energy:
					return a.energy > b.energy
				return a.id < b.id
			)
			for m in ready:
				if not m.is_alive() or ws.run_ended:
					continue
				m.energy -= 100
				_execute_monster_turn(ws, m, data, events)
				_tick_actor_statuses(ws, m, events)
				if not m.is_alive():
					_handle_monster_death(ws, m, data, events)
				if not ws.player.is_alive():
					_finish_death(ws, m.actor_name, events)
					return events

	ws.remove_dead_monsters()
	if not ws.run_ended:
		FieldOfView.compute_fov(ws.floor_map, ws.player.pos, ws.player.get_vision_radius(data.balance))

	return events


static func _handle_move_step(ws: WorldState, dir: Vector2i, data: GameData, events: Array) -> bool:
	if dir == Vector2i.ZERO:
		return false
	var target: Vector2i = ws.player.pos + dir
	var fm := ws.floor_map
	if not fm.in_bounds(target):
		return false

	# Bump to attack monster
	var mon := ws.get_monster_at(target)
	if mon != null:
		return _perform_player_attack(ws, mon, data, 1.0, {}, events)

	# Bump closed door to open
	if fm.get_tile(target) == TileTypes.Kind.DOOR_CLOSED:
		fm.set_tile(target, TileTypes.Kind.DOOR_OPEN)
		events.append(GameEvents.make(GameEvents.DOOR_OPENED, {"pos": target}))
		_log(ws, events, "You push open the heavy door.")
		return true

	if not fm.is_walkable(target):
		return false

	# Prevent diagonal corner-cutting
	if dir.x != 0 and dir.y != 0:
		if not fm.is_walkable(Vector2i(ws.player.pos.x + dir.x, ws.player.pos.y)) or not fm.is_walkable(Vector2i(ws.player.pos.x, ws.player.pos.y + dir.y)):
			return false

	var old_pos := ws.player.pos
	ws.player.pos = target
	events.append(GameEvents.make(GameEvents.ENTITY_MOVED, {"actor_id": ws.player.id, "from": old_pos, "to": target, "is_player": true}))

	# Check trap trigger
	if fm.get_tile(target) == TileTypes.Kind.TRAP and not fm.is_feature_used(target):
		fm.mark_feature_used(target)
		var dmg: int = 4 + ws.floor_index * 2
		ws.player.hp = maxi(0, ws.player.hp - dmg)
		ws.player.damage_taken_total += dmg
		ws.player.apply_status("bleed", 3, 2)
		events.append(GameEvents.make(GameEvents.TRAP_TRIGGERED, {"pos": target, "damage": dmg}))
		events.append(GameEvents.make(GameEvents.DAMAGE_DEALT, {"target_id": ws.player.id, "pos": target, "damage": dmg, "crit": false, "is_player": true}))
		_log(ws, events, "A hidden trap springs! You take %d damage and bleed." % dmg)
		if not ws.player.is_alive():
			_finish_death(ws, "Dungeon Trap", events)
			return true

	# Report items at feet
	var pile := fm.get_items_at(target)
	if not pile.is_empty():
		var top: ItemInstance = pile[pile.size() - 1]
		_log(ws, events, "You see %s on the floor." % top.get_display_name())
	elif target == fm.stairs_pos:
		_log(ws, events, "Stairs lead deeper down.")

	return true


static func _handle_attack(ws: WorldState, target_pos: Vector2i, data: GameData, events: Array) -> bool:
	var mon := ws.get_monster_at(target_pos)
	if mon == null:
		return false
	var dist: int = maxi(abs(ws.player.pos.x - mon.pos.x), abs(ws.player.pos.y - mon.pos.y))
	var atk_range: int = ws.player.get_attack_range()
	if dist > atk_range:
		_log(ws, events, "Target out of range (max %d)." % atk_range)
		return false
	if dist > 1 and not FieldOfView.has_los(ws.floor_map, ws.player.pos, mon.pos, atk_range):
		_log(ws, events, "No line of sight.")
		return false
	return _perform_player_attack(ws, mon, data, 1.0, {}, events)


static func _handle_use_ability(ws: WorldState, target_pos: Vector2i, data: GameData, events: Array) -> bool:
	if ws.player.ability_cooldown > 0:
		_log(ws, events, "Ability on cooldown (%d turns)." % ws.player.ability_cooldown)
		return false
	var ab: Dictionary = ws.player.ability
	if ab.is_empty():
		return false
	var mon := ws.get_monster_at(target_pos)
	if mon == null:
		# Auto-pick nearest visible monster in ability range if none specified
		var ab_range: int = int(ab.get("range", 1))
		var best_dist: int = 999
		for m in ws.monsters:
			if not m.is_alive():
				continue
			var d: int = maxi(abs(ws.player.pos.x - m.pos.x), abs(ws.player.pos.y - m.pos.y))
			if d <= ab_range and FieldOfView.has_los(ws.floor_map, ws.player.pos, m.pos, ab_range):
				if d < best_dist:
					best_dist = d
					mon = m
	if mon == null:
		_log(ws, events, "No target in range for %s." % str(ab.get("name", "Ability")))
		return false
	var ab_range2: int = int(ab.get("range", 1))
	var dist: int = maxi(abs(ws.player.pos.x - mon.pos.x), abs(ws.player.pos.y - mon.pos.y))
	if dist > ab_range2 or (dist > 1 and not FieldOfView.has_los(ws.floor_map, ws.player.pos, mon.pos, ab_range2)):
		_log(ws, events, "Target out of range for %s." % str(ab.get("name", "Ability")))
		return false

	ws.player.ability_cooldown = int(ab.get("cooldown", 3)) + 1 # +1 because decremented this turn
	var mult: float = float(ab.get("skill_multiplier", 1.25))
	var st: Dictionary = ab.get("status", {})
	_log(ws, events, "You use %s!" % str(ab.get("name", "Ability")))
	return _perform_player_attack(ws, mon, data, mult, st, events)


static func _perform_player_attack(
	ws: WorldState,
	mon: Monster,
	data: GameData,
	skill_mult: float,
	extra_status: Dictionary,
	events: Array
) -> bool:
	var dmg_range := ws.player.get_weapon_damage_range()
	var res := CombatResolver.resolve_attack(ws.rng.combat_rng, ws.player, mon, dmg_range, data.balance, skill_mult, extra_status)
	if not bool(res["hit"]):
		events.append(GameEvents.make(GameEvents.ATTACK_MISSED, {"attacker_id": ws.player.id, "target_id": mon.id, "pos": mon.pos}))
		_log(ws, events, "You miss %s." % mon.actor_name)
		return true

	var dmg: int = int(res["damage"])
	var is_crit: bool = bool(res["crit"])
	ws.player.damage_dealt_total += dmg
	events.append(GameEvents.make(GameEvents.DAMAGE_DEALT, {"attacker_id": ws.player.id, "target_id": mon.id, "pos": mon.pos, "damage": dmg, "crit": is_crit, "is_player": false}))
	var crit_str := " CRIT!" if is_crit else ""
	_log(ws, events, "You hit %s for %d%s" % [mon.actor_name, dmg, crit_str])

	for st_id in res["statuses_applied"]:
		events.append(GameEvents.make(GameEvents.STATUS_APPLIED, {"target_id": mon.id, "pos": mon.pos, "status": st_id}))
		_log(ws, events, "%s is afflicted with %s." % [mon.actor_name, str(st_id)])

	if not mon.is_alive():
		_handle_monster_death(ws, mon, data, events)
	return true


static func _execute_monster_turn(ws: WorldState, mon: Monster, data: GameData, events: Array) -> void:
	var decision := AIController.decide(mon, ws)
	var act := str(decision.get("action", "wait"))
	if act == "move":
		var to: Vector2i = decision["to"]
		var from := mon.pos
		mon.pos = to
		events.append(GameEvents.make(GameEvents.ENTITY_MOVED, {"actor_id": mon.id, "from": from, "to": to, "is_player": false}))
	elif act == "open_door":
		var to: Vector2i = decision["to"]
		ws.floor_map.set_tile(to, TileTypes.Kind.DOOR_OPEN)
		events.append(GameEvents.make(GameEvents.DOOR_OPENED, {"pos": to}))
	elif act == "attack":
		var extra_st: Dictionary = {}
		if not mon.abilities.is_empty() and ws.rng.combat_rng.randf() < 0.45:
			var ab: Dictionary = mon.abilities[ws.rng.combat_rng.randi_range(0, mon.abilities.size() - 1)]
			extra_st = ab
		var dmg_range := Vector2i(mon.damage_min, mon.damage_max)
		var res := CombatResolver.resolve_attack(ws.rng.combat_rng, mon, ws.player, dmg_range, data.balance, 1.0, extra_st)
		if not bool(res["hit"]):
			events.append(GameEvents.make(GameEvents.ATTACK_MISSED, {"attacker_id": mon.id, "target_id": ws.player.id, "pos": ws.player.pos}))
			_log(ws, events, "%s attacks and misses!" % mon.actor_name)
		else:
			var dmg: int = int(res["damage"])
			var is_crit: bool = bool(res["crit"])
			ws.player.damage_taken_total += dmg
			events.append(GameEvents.make(GameEvents.DAMAGE_DEALT, {"attacker_id": mon.id, "target_id": ws.player.id, "pos": ws.player.pos, "damage": dmg, "crit": is_crit, "is_player": true}))
			_log(ws, events, "%s strikes you for %d%s" % [mon.actor_name, dmg, " (CRIT!)" if is_crit else ""])
			for st_id in res["statuses_applied"]:
				events.append(GameEvents.make(GameEvents.STATUS_APPLIED, {"target_id": ws.player.id, "pos": ws.player.pos, "status": st_id}))
				_log(ws, events, "You suffer %s!" % str(st_id))


static func _tick_actor_statuses(ws: WorldState, actor: Actor, events: Array) -> void:
	var changed := false
	for i in range(actor.statuses.size() - 1, -1, -1):
		var se: StatusEffect = actor.statuses[i]
		if se.is_dot() and actor.is_alive():
			var dot_dmg: int = se.tick_damage()
			actor.hp = maxi(0, actor.hp - dot_dmg)
			if actor.id == ws.player.id:
				ws.player.damage_taken_total += dot_dmg
			events.append(GameEvents.make(GameEvents.STATUS_TICKED, {"target_id": actor.id, "pos": actor.pos, "status": se.id, "damage": dot_dmg, "is_player": actor.id == ws.player.id}))
			_log(ws, events, "%s takes %d %s damage." % [actor.actor_name, dot_dmg, se.id])
		se.duration -= 1
		if se.duration <= 0:
			actor.statuses.remove_at(i)
			changed = true
	if changed:
		actor.refresh_status_modifiers()


static func _handle_monster_death(ws: WorldState, mon: Monster, data: GameData, events: Array) -> void:
	ws.player.kills += 1
	events.append(GameEvents.make(GameEvents.ENTITY_DIED, {"actor_id": mon.id, "pos": mon.pos, "name": mon.actor_name, "is_player": false}))
	_log(ws, events, "%s is slain! (+%d XP)" % [mon.actor_name, mon.xp_reward])

	# Drop loot
	if ws.rng.loot_rng.randf() < mon.loot_chance:
		var drop := LootGenerator.roll_loot(ws.rng.loot_rng, ws, data, ws.floor_index, mon.is_elite or mon.tags.has("boss"), 1 if mon.tags.has("boss") else 0)
		if drop != null:
			ws.floor_map.add_item_at(mon.pos, drop)
			events.append(GameEvents.make(GameEvents.ITEM_DROPPED, {"pos": mon.pos, "item_name": drop.get_display_name()}))
			_log(ws, events, "%s dropped %s." % [mon.actor_name, drop.get_display_name()])

	# Victory check if Floor 10 boss defeated!
	if mon.def_id == "ashen_archon_boss":
		ws.victory = true
		ws.run_ended = true
		ws.cause_of_death = "Victory: Ashen Archon Slain"
		_log(ws, events, "Malakor falls! The Abyssal Sanctum yields to your torchlight.")
		events.append(GameEvents.make(GameEvents.GAME_OVER, {"victory": true, "cause": ws.cause_of_death}))
		return

	# Grant XP & check level-ups
	ws.player.xp += mon.xp_reward
	while ws.player.xp >= ws.player.xp_to_next:
		ws.player.xp -= ws.player.xp_to_next
		ws.player.level += 1
		ws.player.xp_to_next = _calc_xp_to_next(ws.player.level, data.balance)
		ws.player.recompute_all_modifiers()
		ws.player.hp = mini(ws.player.get_max_hp(), ws.player.hp + 6)
		if ws.player.pending_perk_choices.is_empty():
			ws.player.pending_perk_choices = _roll_perk_choices(ws.rng.loot_rng, ws.player, data.perks_list)
		events.append(GameEvents.make(GameEvents.LEVEL_UP, {"level": ws.player.level, "choices": ws.player.pending_perk_choices}))
		_log(ws, events, "Level Up! You reached level %d." % ws.player.level)


static func _roll_perk_choices(rng: RandomNumberGenerator, player: Player, all_perks: Array) -> Array:
	var owned: Dictionary = {}
	for pk in player.perks:
		owned[str(pk["id"])] = true
	var avail: Array = []
	for pk in all_perks:
		if not owned.has(str(pk["id"])):
			avail.append(pk)
	if avail.size() < 3:
		avail = all_perks.duplicate()
	var pool := avail.duplicate()
	var picked: Array = []
	for _i in range(mini(3, pool.size())):
		var idx: int = rng.randi_range(0, pool.size() - 1)
		picked.append((pool[idx] as Dictionary).duplicate(true))
		pool.remove_at(idx)
	return picked


static func _handle_choose_perk(ws: WorldState, perk_id: String, events: Array) -> void:
	for pk in ws.player.pending_perk_choices:
		if str(pk["id"]) == perk_id:
			ws.player.perks.append(pk.duplicate(true))
			var mods: Dictionary = pk.get("modifiers", {})
			if mods.has("instant_heal"):
				ws.player.hp = mini(ws.player.get_max_hp() + int(mods.get("max_hp", 0)), ws.player.hp + int(mods["instant_heal"]))
			ws.player.pending_perk_choices.clear()
			ws.player.recompute_all_modifiers()
			_log(ws, events, "Chosen perk: %s." % str(pk.get("name", perk_id)))
			return


static func _handle_pickup(ws: WorldState, events: Array) -> bool:
	var pile := ws.floor_map.get_items_at(ws.player.pos)
	if pile.is_empty():
		_log(ws, events, "Nothing here to pick up.")
		return false
	var top: ItemInstance = pile[pile.size() - 1]
	# Auto-slot into quick slot if consumable and an empty quick slot exists
	if top.category == "consumable":
		for qi in range(4):
			if ws.player.quick_slots[qi] == null:
				ws.floor_map.pop_top_item_at(ws.player.pos)
				ws.player.quick_slots[qi] = top
				events.append(GameEvents.make(GameEvents.ITEM_PICKED_UP, {"item_name": top.get_display_name(), "pos": ws.player.pos}))
				_log(ws, events, "Picked up %s (Quick Slot %d)." % [top.get_display_name(), qi + 1])
				return true

	if ws.player.inventory.add_auto(top):
		ws.floor_map.pop_top_item_at(ws.player.pos)
		ws.player.recompute_all_modifiers()
		events.append(GameEvents.make(GameEvents.ITEM_PICKED_UP, {"item_name": top.get_display_name(), "pos": ws.player.pos}))
		_log(ws, events, "Packed %s into your bag." % top.get_display_name())
		return true

	_log(ws, events, "No space in backpack for %s!" % top.get_display_name())
	return false


static func _handle_interact(ws: WorldState, pos: Vector2i, data: GameData, events: Array) -> bool:
	var fm := ws.floor_map
	if maxi(abs(ws.player.pos.x - pos.x), abs(ws.player.pos.y - pos.y)) > 1:
		return false
	var kind := fm.get_tile(pos)
	if kind == TileTypes.Kind.DOOR_CLOSED:
		fm.set_tile(pos, TileTypes.Kind.DOOR_OPEN)
		events.append(GameEvents.make(GameEvents.DOOR_OPENED, {"pos": pos}))
		_log(ws, events, "Opened the door.")
		return true
	if kind == TileTypes.Kind.SHRINE and not fm.is_feature_used(pos):
		fm.mark_feature_used(pos)
		var heal_amt: int = maxi(10, int(round(ws.player.get_max_hp() * 0.35)))
		ws.player.hp = mini(ws.player.get_max_hp(), ws.player.hp + heal_amt)
		ws.player.torch_fuel = mini(ws.player.max_torch_fuel, ws.player.torch_fuel + 35)
		ws.player.clear_negative_statuses()
		events.append(GameEvents.make(GameEvents.SHRINE_USED, {"pos": pos, "heal": heal_amt}))
		_log(ws, events, "Shrine blessing! Restored %d HP, cleansed afflictions, +35 Torch." % heal_amt)
		return true
	if kind == TileTypes.Kind.CHEST and not fm.is_feature_used(pos):
		fm.mark_feature_used(pos)
		var count: int = 2 if ws.rng.loot_rng.randf() < 0.45 else 1
		for i in range(count):
			var it := LootGenerator.roll_loot(ws.rng.loot_rng, ws, data, ws.floor_index, i == 0, 1)
			if it != null:
				fm.add_item_at(pos, it)
		events.append(GameEvents.make(GameEvents.CHEST_OPENED, {"pos": pos}))
		_log(ws, events, "You pry open the chest!")
		return true
	if kind == TileTypes.Kind.STAIRS_DOWN and pos == ws.player.pos:
		return _handle_descend(ws, data, events)
	return false


static func _handle_descend(ws: WorldState, data: GameData, events: Array) -> bool:
	if ws.player.pos != ws.floor_map.stairs_pos:
		_log(ws, events, "You must stand on the stairs to descend.")
		return false
	# Ensure floor 5 boss is defeated before descending floor 5
	if ws.floor_index == 5:
		for m in ws.monsters:
			if m.is_alive() and m.def_id == "rot_warden_boss":
				_log(ws, events, "The Marrow Warden blocks the descent!")
				return false
	var max_d: int = int(data.balance.get("scaling", {}).get("max_depth", 10))
	if ws.floor_index >= max_d:
		ws.victory = true
		ws.run_ended = true
		ws.cause_of_death = "Escaped the Sanctum"
		events.append(GameEvents.make(GameEvents.GAME_OVER, {"victory": true, "cause": ws.cause_of_death}))
		return true

	var next_depth: int = ws.floor_index + 1
	DungeonGenerator.generate_floor(ws, data, next_depth)
	var theme := data.get_theme_for_depth(next_depth)
	events.append(GameEvents.make(GameEvents.FLOOR_CHANGED, {"depth": next_depth, "theme": theme}))
	_log(ws, events, "Descended to Floor %d: %s." % [next_depth, str(theme.get("name", "Depths"))])
	return true


static func _handle_use_item(ws: WorldState, uid: int, target_pos: Vector2i, data: GameData, events: Array) -> bool:
	var found := _remove_consumable(ws.player, uid)
	if found == null:
		return false
	var eff: Dictionary = found.use_effect
	var etype := str(eff.get("type", ""))
	var heal_mult: float = 1.0 + ws.player.stats.get_stat("heal_bonus_pct", 0.0) / 100.0
	var consumed := true

	match etype:
		"heal":
			var amt: int = int(round(float(eff.get("amount", 12)) * heal_mult))
			ws.player.hp = mini(ws.player.get_max_hp(), ws.player.hp + amt)
			if eff.has("cleanse"):
				ws.player.remove_status(str(eff["cleanse"]))
			_log(ws, events, "Used %s: restored %d HP." % [found.get_display_name(), amt])
		"torch":
			var tamt: int = int(eff.get("amount", 40))
			ws.player.torch_fuel = mini(ws.player.max_torch_fuel, ws.player.torch_fuel + tamt)
			_log(ws, events, "Used %s: +%d Torch Fuel." % [found.get_display_name(), tamt])
		"cleanse_all":
			ws.player.clear_negative_statuses()
			var hamt: int = int(round(float(eff.get("heal", 5)) * heal_mult))
			ws.player.hp = mini(ws.player.get_max_hp(), ws.player.hp + hamt)
			_log(ws, events, "Used %s: cleansed all afflictions and healed %d HP." % [found.get_display_name(), hamt])
		"cleanse_bleed":
			ws.player.remove_status("bleed")
			var bamt: int = int(round(float(eff.get("heal", 10)) * heal_mult))
			ws.player.hp = mini(ws.player.get_max_hp(), ws.player.hp + bamt)
			_log(ws, events, "Used %s: stopped bleeding and healed %d HP." % [found.get_display_name(), bamt])
		"identify_all":
			for it in ws.player.inventory.items_by_uid.values():
				it.identified = true
			for k in ws.player.equipment.keys():
				if ws.player.equipment[k] != null:
					ws.player.equipment[k].identified = true
			ws.player.inventory.recompute_synergies()
			ws.player.recompute_all_modifiers()
			_log(ws, events, "Scroll of Insight reveals every item in your pack!")
		"buff_armour":
			ws.player.apply_status("buff_armour", int(eff.get("duration", 8)), int(eff.get("amount", 15)))
			_log(ws, events, "Iron Ward surrounds you!")
		"buff_evasion":
			ws.player.apply_status("buff_evasion", int(eff.get("duration", 6)), int(eff.get("amount", 25)))
			_log(ws, events, "Smoke hides your silhouette!")
		"perm_max_hp":
			ws.player.permanent_bonus_hp += int(eff.get("amount", 6))
			ws.player.recompute_all_modifiers()
			ws.player.hp = mini(ws.player.get_max_hp(), ws.player.hp + int(eff.get("heal", 20)))
			_log(ws, events, "Elixir of Vigor permanently increases Max HP!")
		"energy_boost":
			ws.player.energy += int(eff.get("amount", 150))
			_log(ws, events, "Alacrity surges through your veins!")
		"blink":
			var candidates: Array[Vector2i] = []
			for y in range(ws.floor_map.height):
				for x in range(ws.floor_map.width):
					var p := Vector2i(x, y)
					if ws.floor_map.is_visible(p) and ws.floor_map.is_walkable(p) and ws.get_monster_at(p) == null and p != ws.player.pos:
						candidates.append(p)
			if not candidates.is_empty():
				var dest: Vector2i = candidates[ws.rng.combat_rng.randi_range(0, candidates.size() - 1)]
				var from := ws.player.pos
				ws.player.pos = dest
				events.append(GameEvents.make(GameEvents.ENTITY_MOVED, {"actor_id": ws.player.id, "from": from, "to": dest, "is_player": true}))
				_log(ws, events, "You blink across the room!")
		"nova_damage":
			var rad: int = int(eff.get("radius", 3))
			var ndmg: int = int(eff.get("damage", 14))
			var hit_count: int = 0
			for m in ws.monsters:
				if m.is_alive() and maxi(abs(m.pos.x - ws.player.pos.x), abs(m.pos.y - ws.player.pos.y)) <= rad:
					m.hp = maxi(0, m.hp - ndmg)
					ws.player.damage_dealt_total += ndmg
					events.append(GameEvents.make(GameEvents.DAMAGE_DEALT, {"attacker_id": ws.player.id, "target_id": m.id, "pos": m.pos, "damage": ndmg, "crit": false, "is_player": false}))
					hit_count += 1
					if not m.is_alive():
						_handle_monster_death(ws, m, data, events)
			_log(ws, events, "Solar Flare scorches %d foes!" % hit_count)
		"ranged_damage":
			var max_r: int = int(eff.get("range", 4))
			var target_mon := ws.get_monster_at(target_pos)
			if target_mon == null:
				# Nearest visible monster within range
				var best_d := 999
				for m in ws.monsters:
					if m.is_alive():
						var d: int = maxi(abs(m.pos.x - ws.player.pos.x), abs(m.pos.y - ws.player.pos.y))
						if d <= max_r and FieldOfView.has_los(ws.floor_map, ws.player.pos, m.pos, max_r) and d < best_d:
							best_d = d
							target_mon = m
			if target_mon == null:
				# Put back if no valid target
				ws.player.inventory.add_auto(found)
				_log(ws, events, "No visible target in range for %s." % found.get_display_name())
				return false
			var tdmg: int = int(eff.get("damage", 10))
			target_mon.hp = maxi(0, target_mon.hp - tdmg)
			ws.player.damage_dealt_total += tdmg
			events.append(GameEvents.make(GameEvents.DAMAGE_DEALT, {"attacker_id": ws.player.id, "target_id": target_mon.id, "pos": target_mon.pos, "damage": tdmg, "crit": false, "is_player": false}))
			var st_name := str(eff.get("status", ""))
			if not st_name.is_empty() and target_mon.is_alive():
				target_mon.apply_status(st_name, 3, 2)
				events.append(GameEvents.make(GameEvents.STATUS_APPLIED, {"target_id": target_mon.id, "pos": target_mon.pos, "status": st_name}))
			_log(ws, events, "Threw %s at %s for %d damage!" % [found.get_display_name(), target_mon.actor_name, tdmg])
			if not target_mon.is_alive():
				_handle_monster_death(ws, target_mon, data, events)

	if consumed:
		events.append(GameEvents.make(GameEvents.ITEM_USED, {"item_name": found.get_display_name()}))
	return consumed


static func _handle_equip(ws: WorldState, uid: int, slot: String, events: Array) -> void:
	var it := ws.player.inventory.remove_item(uid)
	if it == null:
		return
	if it.slot != "weapon" and it.slot != "armour" and it.slot != "trinket":
		ws.player.inventory.add_auto(it)
		return
	var prev := ws.player.equip_item(it, slot)
	if prev != null:
		if not ws.player.inventory.add_auto(prev):
			ws.floor_map.add_item_at(ws.player.pos, prev)
			_log(ws, events, "Dropped %s (no bag space)." % prev.get_display_name())
	ws.player.recompute_all_modifiers()
	_log(ws, events, "Equipped %s." % it.get_display_name())


static func _handle_unequip(ws: WorldState, slot: String, events: Array) -> void:
	var prev: ItemInstance = ws.player.equipment.get(slot, null)
	if prev == null:
		return
	if ws.player.inventory.add_auto(prev):
		ws.player.equipment[slot] = null
		ws.player.recompute_all_modifiers()
		_log(ws, events, "Unequipped %s." % prev.get_display_name())
	else:
		_log(ws, events, "No bag space to unequip %s." % prev.get_display_name())


static func _handle_assign_quick_slot(player: Player, uid: int, qi: int) -> void:
	if qi < 0 or qi >= 4:
		return
	var it := player.inventory.remove_item(uid)
	if it == null:
		# Check if already in another quick slot
		for i in range(4):
			if player.quick_slots[i] != null and player.quick_slots[i].uid == uid:
				it = player.quick_slots[i]
				player.quick_slots[i] = null
				break
	if it == null or it.category != "consumable":
		if it != null:
			player.inventory.add_auto(it)
		return
	var prev: ItemInstance = player.quick_slots[qi]
	player.quick_slots[qi] = it
	if prev != null:
		player.inventory.add_auto(prev)


static func _handle_drop_item(ws: WorldState, uid: int, events: Array) -> void:
	var it := ws.player.inventory.remove_item(uid)
	if it == null:
		for i in range(4):
			if ws.player.quick_slots[i] != null and ws.player.quick_slots[i].uid == uid:
				it = ws.player.quick_slots[i]
				ws.player.quick_slots[i] = null
				break
	if it != null:
		ws.floor_map.add_item_at(ws.player.pos, it)
		ws.player.recompute_all_modifiers()
		events.append(GameEvents.make(GameEvents.ITEM_DROPPED, {"pos": ws.player.pos, "item_name": it.get_display_name()}))
		_log(ws, events, "Dropped %s." % it.get_display_name())


static func _remove_consumable(player: Player, uid: int) -> ItemInstance:
	for i in range(4):
		if player.quick_slots[i] != null and player.quick_slots[i].uid == uid:
			var it: ItemInstance = player.quick_slots[i]
			player.quick_slots[i] = null
			return it
	return player.inventory.remove_item(uid)


static func _find_owned_item(player: Player, uid: int) -> ItemInstance:
	if player.inventory.items_by_uid.has(uid):
		return player.inventory.items_by_uid[uid]
	for q in player.quick_slots:
		if q != null and q.uid == uid:
			return q
	return null


static func _finish_death(ws: WorldState, killer_name: String, events: Array) -> void:
	ws.run_ended = true
	ws.victory = false
	ws.killed_by = killer_name
	ws.cause_of_death = "Slain by %s on Floor %d" % [killer_name, ws.floor_index]
	events.append(GameEvents.make(GameEvents.ENTITY_DIED, {"actor_id": ws.player.id, "pos": ws.player.pos, "name": ws.player.actor_name, "is_player": true}))
	events.append(GameEvents.make(GameEvents.GAME_OVER, {"victory": false, "cause": ws.cause_of_death}))
	_log(ws, events, "You died: %s." % ws.cause_of_death)


static func _calc_xp_to_next(level: int, balance: Dictionary) -> int:
	var sc: Dictionary = balance.get("scaling", {})
	var base: float = float(sc.get("xp_base", 20.0))
	var exp_val: float = float(sc.get("xp_exponent", 1.6))
	return maxi(10, int(round(base * pow(float(level), exp_val))))


static func _log(ws: WorldState, events: Array, text: String) -> void:
	ws.add_message(text)
	events.append(GameEvents.make(GameEvents.MESSAGE_LOGGED, {"text": text}))
