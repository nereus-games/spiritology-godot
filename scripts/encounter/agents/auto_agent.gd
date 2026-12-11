## Plays an individual automatically — every rival, and players in headless runs.
##
## A RIVAL weighs its options: a chance to open a dialogue, then a draw among its abilities on
## each target and Meditate, each scored from the situation ([code]rival_tactics.gd[/code]).
##
## A PLAYER character played headless keeps the SCAFFOLDING, so that the checks' replays stay
## readable: the first usable offensive ability, else the first usable one at all, aimed at the
## first legal target.
##
## Neither ever plays an ability that takes its user out of the encounter: picking the first
## damaging ability, ravbak would open every encounter with Opening up Closing and be gone by the
## second turn.
##
## Neither ever picks what the restrictions and bans on it forbid ([method
## EncounterManager.action_allowed]); with nothing left, it passes — the doc's "…".
##
## Targeting goes through the manager's shared rule
## ([method EncounterManager.candidate_targets]), the same one the player's menu uses, so the two
## cannot drift apart.
extends "res://scripts/encounter/agents/encounter_agent.gd"

const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const RivalTactics := preload("res://scripts/encounter/agents/rival_tactics.gd")


func decide(individual: EncounterIndividual, manager: EncounterManager) -> EncounterAction:
	var weighted := _weighted_action(individual, manager)
	if weighted != null:
		return weighted
	if not individual.is_player:
		return _rival_decision(individual, manager)
	var ability := _choose_ability(individual, manager)
	if ability == null:
		# Nothing playable left — all spent, too expensive or forbidden. Meditate costs nothing
		# and needs no target: better to rebuild ETH than to waste the turn.
		return _fallback(individual, manager)
	var targets := manager.candidate_targets(individual, ability)
	return EncounterAction.use_ability(ability, [targets[0]] if not targets.is_empty() else [])


## Meditate if allowed, else an Examine or a Talk on the first rival, else the "…".
func _fallback(individual: EncounterIndividual, manager: EncounterManager) -> EncounterAction:
	var foes := manager.living_opponents(individual)
	var candidates: Array = [EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [individual])]
	if not foes.is_empty():
		for kind in [EncounterAction.Kind.EXAMINE, EncounterAction.Kind.TALK]:
			if manager.menu_kinds(individual).has(kind):
				candidates.append(EncounterAction.of_kind(kind, [foes[0]]))
	for action in candidates:
		if manager.action_allowed(individual, action):
			return action
	return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


## A rival's turn: Talk on its variety's chance, otherwise the scored draw.
func _rival_decision(individual: EncounterIndividual, manager: EncounterManager) -> EncounterAction:
	var talk_targets: Array = manager.talk_targets(individual)
	if (
		manager.menu_kinds(individual).has(EncounterAction.Kind.TALK)
		and manager.kind_allowed(individual, EncounterAction.Kind.TALK)
		and not talk_targets.is_empty()
	):
		if manager.rng.randf() < RivalTactics.talk_chance(individual, manager):
			var target = talk_targets[manager.rng.randi_range(0, talk_targets.size() - 1)]
			return EncounterAction.of_kind(EncounterAction.Kind.TALK, [target])
	return RivalTactics.choose(RivalTactics.options(individual, manager), manager.rng)


func _choose_ability(individual: EncounterIndividual, manager: EncounterManager) -> AbilityData:
	if not manager.menu_kinds(individual).has(EncounterAction.Kind.ABILITY):
		return null
	var fallback: AbilityData = null
	for a in manager.usable_abilities(individual):
		if EffectCatalog.script_for(a).takes_user_away():
			continue
		if fallback == null:
			fallback = a
		if a.base_damage > 0:
			return a
	return fallback


## The action an ability made likelier (Hyping Up, Misty Secret, One's Ethos...), or null when
## the turn goes on as usual. Draws once from the encounter's rng, and only when some weight
## applies to an action that can be played: an individual with no weight consumes no random
## number, which keeps every earlier replay as it was. A weight is a probability added to the
## chance of that action; together they stop at 1. The remainder is the usual choice.
##
## Using an object is played when the individual carries one: the first it holds, on itself.
func _weighted_action(
	individual: EncounterIndividual, manager: EncounterManager
) -> EncounterAction:
	if individual.action_weights.is_empty():
		return null
	var talk_targets: Array = manager.talk_targets(individual)
	var talk := 0.0
	if (
		manager.menu_kinds(individual).has(EncounterAction.Kind.TALK)
		and manager.kind_allowed(individual, EncounterAction.Kind.TALK)
		and not talk_targets.is_empty()
	):
		talk = individual.action_bonus(EncounterAction.Kind.TALK)
	var meditate := 0.0
	if manager.kind_allowed(individual, EncounterAction.Kind.MEDITATE):
		meditate = individual.action_bonus(EncounterAction.Kind.MEDITATE)
	var use := 0.0
	if (
		not individual.carried_objects.is_empty()
		and manager.kind_allowed(individual, EncounterAction.Kind.USE_OBJECT)
	):
		use = individual.action_bonus(EncounterAction.Kind.USE_OBJECT)
	if talk <= 0.0 and meditate <= 0.0 and use <= 0.0:
		return null
	var draw := manager.rng.randf()
	if draw < minf(talk, 1.0):
		var target = individual.weight_focus(EncounterAction.Kind.TALK, talk_targets)
		if target == null:
			target = talk_targets[0]
		return EncounterAction.of_kind(EncounterAction.Kind.TALK, [target])
	if draw < minf(talk + meditate, 1.0):
		return EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [individual])
	if draw < minf(talk + meditate + use, 1.0):
		var action := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [individual])
		action.object_id = individual.carried_objects[0]
		return action
	return null
