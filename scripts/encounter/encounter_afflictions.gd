## The afflictions carried in from the map, as the encounter plays them: disarray swapping an
## action, poison elapsing. Static functions on the [EncounterManager] handed in, kept out of its
## file for size.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")


## Disarray: every action counts as a move of the afflicted ("each player action count as a
## movement and has 35% or 100% chance of being a different one than chosen" - the design doc),
## and a deflected one is swapped for a DIFFERENT KIND of action, whatever else the individual
## could do this turn: Use Ability, Talk, Examine, Use Object or Meditate for a player character,
## Use Ability or Meditate for a rival (the two the doc leaves it). Use Object is a random object
## the players own ([member EncounterManager.inventory_view]), on the character itself or its
## teammate, never given to a rival and never one that runs away from the encounter. Flee and
## Steal, which a talent adds, are never the replacement — a stumble should not trigger them —
## nor is a Meditate that PSY forbids, nor anything the restrictions and bans on the individual
## forbid. With no other kind possible the action stands, and the move is spent all the same. A
## pass costs no move: nothing was chosen.
static func disarrayed(
	m, individual: EncounterIndividual, action: EncounterAction
) -> EncounterAction:
	var aff = individual.affliction
	if aff == null or action.kind == EncounterAction.Kind.PASS:
		return action
	if not aff.consume_move():
		return action
	var options: Array = []
	var kinds: Array = m.menu_kinds(individual)
	if action.kind != EncounterAction.Kind.ABILITY and kinds.has(EncounterAction.Kind.ABILITY):
		var abilities: Array = m.usable_abilities(individual).filter(
			func(a): return not EffectCatalog.script_for(a).takes_user_away()
		)
		if not abilities.is_empty():
			var ability: AbilityData = abilities[m.rng.randi() % abilities.size()]
			var targets: Array = m.candidate_targets(individual, ability)
			# An ability with nothing to pick finds its own targets.
			var aimed: Array = (
				[] if targets.is_empty() else [targets[m.rng.randi() % targets.size()]]
			)
			options.append(EncounterAction.use_ability(ability, aimed))
	if individual.is_player:
		if action.kind != EncounterAction.Kind.TALK and kinds.has(EncounterAction.Kind.TALK):
			var talkable: Array = m.talk_targets(individual)
			if not talkable.is_empty():
				options.append(
					EncounterAction.of_kind(
						EncounterAction.Kind.TALK, [talkable[m.rng.randi() % talkable.size()]]
					)
				)
		if action.kind != EncounterAction.Kind.EXAMINE and kinds.has(EncounterAction.Kind.EXAMINE):
			var foes: Array = m.living_opponents(individual)
			if not foes.is_empty():
				options.append(
					EncounterAction.of_kind(
						EncounterAction.Kind.EXAMINE, [foes[m.rng.randi() % foes.size()]]
					)
				)
		if action.kind != EncounterAction.Kind.USE_OBJECT:
			var use := _random_use(m, individual)
			if use != null:
				options.append(use)
	if action.kind != EncounterAction.Kind.MEDITATE and not meditate_forbidden(m, individual):
		options.append(EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [individual]))
	options = options.filter(func(o): return m.action_allowed(individual, o))
	if options.is_empty():
		return action
	var swapped: EncounterAction = options[m.rng.randi() % options.size()]
	# Held until the swapped action is announced, so that the line sits under its own turn.
	m._deflection_note = m._tr("LOG_DISARRAY_DEFLECTED") % individual.display_name()
	return swapped


## A player character using one of the players' objects at random on itself or its teammate, or
## null when they own none the encounter can use: nothing to read the inventory with, or only
## objects that would take the character out of the encounter. The draws come from the
## encounter's rng, and only when there is an object to draw.
static func _random_use(m, individual: EncounterIndividual) -> EncounterAction:
	if not m.inventory_view.is_valid() or not m.object_provider.is_valid():
		return null
	var owned: Dictionary = m.inventory_view.call()
	var ids: Array = []
	for id in owned:
		var obj: ObjectData = m.object_provider.call(id)
		if obj != null and owned[id] > 0 and obj.effect != GameEnums.ObjectEffect.FLEE_ENCOUNTER:
			ids.append(id)
	if ids.is_empty():
		return null
	ids.sort()  # a Dictionary's order is not one to draw from reproducibly
	var side: Array = m.allies_of(individual).filter(
		func(f): return not f.is_dissolved() and not f.has_left()
	)
	if side.is_empty():
		side = [individual]
	var action := EncounterAction.of_kind(
		EncounterAction.Kind.USE_OBJECT, [side[m.rng.randi() % side.size()]]
	)
	action.object_id = ids[m.rng.randi() % ids.size()]
	return action


## Whether PSY forbids `individual` to Meditate right now: a player character, poisoned, above
## the fourth rung. The menu refuses it; disarray must not hand it one either.
static func meditate_forbidden(m: EncounterManager, individual: EncounterIndividual) -> bool:
	var aff = individual.affliction
	return individual.is_player and aff != null and aff.has_poison() and m.psy_above(4)


## Elapses poison once a round (every [member BalanceData.affliction_poison_round_interval]th),
## once per affliction however many individuals hold it, and takes its DEN off each of them still
## in the encounter, the whole duo on the player side, as it does on the map. Returns whether any
## DEN was taken.
static func tick(m) -> bool:
	var interval := maxi(BalanceData.current().affliction_poison_round_interval, 1)
	if m.round_number % interval != 0:
		return false
	var everyone: Array = m.all_players + m.all_rivals
	var seen: Array = []
	var hurt := false
	for participant in everyone:
		var aff = participant.affliction
		if aff == null or seen.has(aff):
			continue
		seen.append(aff)
		var dmg: int = aff.tick_poison()
		if dmg <= 0:
			continue
		for g in everyone:
			if g.affliction != aff or g.is_dissolved() or g.has_left():
				continue
			g.apply_damage(dmg)
			hurt = true
			m.affliction_noted.emit(g, m._tr("LOG_POISON_DAMAGE") % [g.display_name(), dmg])
	return hurt
