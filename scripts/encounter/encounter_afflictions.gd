## What the afflictions carried in from the map do during an encounter: disarray and poison.
## Split from [EncounterManager], which calls these from its loop.
##
## No `class_name`: reached by preload.
extends RefCounted


## Disarray: every action counts as a move of the afflicted ("each player action count as a
## movement and has 35% or 100% chance of being a different one than chosen" - the design doc),
## and a deflected one is swapped for a DIFFERENT KIND of action, whatever else the individual
## could do this turn: Use Ability, Talk, Examine or Meditate for a player character, Use Ability
## or Meditate for a rival (the two the doc leaves it). Objects are never the replacement, since
## the manager knows no inventory, nor are Flee and Steal, which a talent adds and which a
## stumble should not trigger. With no other kind possible the action stands, and the move is
## spent all the same. A pass costs no move: nothing was chosen.
static func disarrayed(
	m: EncounterManager, individual: EncounterIndividual, action: EncounterAction
) -> EncounterAction:
	var aff = individual.affliction
	if aff == null or action.kind == EncounterAction.Kind.PASS:
		return action
	if not aff.consume_move():
		return action
	var options: Array = []
	var kinds := m.menu_kinds(individual)
	if action.kind != EncounterAction.Kind.ABILITY and kinds.has(EncounterAction.Kind.ABILITY):
		var abilities := m.usable_abilities(individual).filter(
			func(a): return not EffectCatalog.script_for(a).takes_user_away()
		)
		if not abilities.is_empty():
			var ability: AbilityData = abilities[m.rng.randi() % abilities.size()]
			var targets := m.candidate_targets(individual, ability)
			if not targets.is_empty():
				options.append(
					EncounterAction.use_ability(ability, [targets[m.rng.randi() % targets.size()]])
				)
	if individual.is_player:
		if action.kind != EncounterAction.Kind.TALK and kinds.has(EncounterAction.Kind.TALK):
			var talkable := m.talk_targets(individual)
			if not talkable.is_empty():
				options.append(
					EncounterAction.of_kind(
						EncounterAction.Kind.TALK, [talkable[m.rng.randi() % talkable.size()]]
					)
				)
		if action.kind != EncounterAction.Kind.EXAMINE and kinds.has(EncounterAction.Kind.EXAMINE):
			var foes := m.living_opponents(individual)
			if not foes.is_empty():
				options.append(
					EncounterAction.of_kind(
						EncounterAction.Kind.EXAMINE, [foes[m.rng.randi() % foes.size()]]
					)
				)
	if action.kind != EncounterAction.Kind.MEDITATE:
		options.append(EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [individual]))
	if options.is_empty():
		return action
	var swapped: EncounterAction = options[m.rng.randi() % options.size()]
	m.affliction_noted.emit(individual, m._tr("LOG_DISARRAY_DEFLECTED") % individual.display_name())
	return swapped


## Elapses poison once a round (every [member BalanceData.affliction_poison_round_interval]th),
## once per affliction however many individuals hold it, and takes its DEN off each of them still
## in the encounter, the whole duo on the player side, as it does on the map. Returns whether any
## DEN was taken.
static func tick_poison(m: EncounterManager) -> bool:
	var interval := maxi(BalanceData.current().affliction_poison_round_interval, 1)
	if m.round_number % interval != 0:
		return false
	var everyone := m.all_players + m.all_rivals
	var seen: Array = []
	var hurt := false
	for f in everyone:
		var aff = f.affliction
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
