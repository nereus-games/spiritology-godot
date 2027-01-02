## How a rival chooses its action: every action it could play gets a score from the situation,
## and one is drawn in proportion to those scores.
##
## The design doc settles two things, and the rest is invented here (see docs/roadmap.md,
## section 5, "Rival decisions"):
##  - "Rivals have a default chance of initiating Talk during an encounter, which then can be
##    affected by the species Talker chance" — [method talk_chance];
##  - how often each ability is played: "commonly", "sometimes", "rarely" — [method frequency],
##    a multiplier on the ability's draw weight.
##
## Every draw comes from the encounter's rng, so a fixed seed still replays the same encounter.
## Static functions, no state: what happened before is read from [member EncounterManager.history].
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const EncounterObjects := preload("res://scripts/encounter/encounter_objects.gd")
const Mood := preload("res://scripts/moods/mood.gd")


## The chance the rival opens a dialogue this turn, before any ability's weighting: the default
## chance plus a share of its Talker chance ([method EncounterManager.talker_chance]), all of it
## multiplied by its mood: open twice as much, closed never ([method Mood.talk_factor]). The talents
## of the other side then have their say (Slick Merchant), except on a closed rival.
static func talk_chance(individual: EncounterIndividual, manager: EncounterManager) -> float:
	var b := BalanceData.current()
	var talker := manager.talker_chance(individual)
	var factor := individual.mood.talk_factor() if individual.mood != null else 1.0
	if factor <= 0.0:
		return 0.0
	var chance := (b.rival_talk_chance_base + talker * b.rival_talker_weight) * factor
	for t in manager._talents:
		if t.owner.is_player != individual.is_player and not t.owner.has_left():
			chance = t.modify_rival_talk_chance(manager, individual, chance)
	return clampf(chance, 0.0, 1.0)


## How many times likelier the rival's mood makes this action ("Choosing an action"): hostile
## favours offensive abilities; fearful, Meditate and running away. An open mood favours Talk
## through [method talk_chance].
static func mood_weight(
	individual: EncounterIndividual, action: EncounterAction, manager: EncounterManager
) -> float:
	if individual.mood == null:
		return 1.0
	var b := BalanceData.current()
	match individual.mood.adjective():
		Mood.Adjective.HOSTILE:
			if action.kind == EncounterAction.Kind.ABILITY and manager.is_offensive(action.ability):
				return b.mood_offence_weight
		Mood.Adjective.FEARFUL:
			if action.kind in [EncounterAction.Kind.MEDITATE, EncounterAction.Kind.FLEE]:
				return b.mood_retreat_weight
	return 1.0


static func _is_fearful(individual: EncounterIndividual) -> bool:
	return individual.mood != null and individual.mood.adjective() == Mood.Adjective.FEARFUL


## Every action worth considering, as {action, score}: each usable ability on each legal target,
## the objects it carries ([method _object_options]) and Meditate. Abilities that take the user
## out of the encounter are left out, and so are all of them while a talent has taken Use Ability
## off the menu (Slick Merchant on round 1). What the restrictions and bans on the rival forbid is
## left out too; the list may then be empty.
static func options(individual: EncounterIndividual, manager: EncounterManager) -> Array:
	var out: Array = []
	var abilities: Array = []
	if manager.menu_kinds(individual).has(EncounterAction.Kind.ABILITY):
		abilities = manager.usable_abilities(individual)
	for a in abilities:
		if EffectCatalog.script_for(a).takes_user_away():
			continue
		var targets := manager.candidate_targets(individual, a)
		if targets.is_empty():
			# Nothing to pick: the ability finds its own targets. It is scored as if aimed at the
			# first rival standing, which is what a damaging one most likely hits.
			var foes := manager.living_opponents(individual)
			var scored_on: EncounterIndividual = foes[0] if not foes.is_empty() else individual
			out.append(
				_option(
					EncounterAction.use_ability(a, []),
					ability_score(individual, a, scored_on, manager),
					frequency(individual, a)
				)
			)
			continue
		for t in targets:
			out.append(
				_option(
					EncounterAction.use_ability(a, [t]),
					ability_score(individual, a, t, manager),
					frequency(individual, a)
				)
			)
	out.append_array(_object_options(individual, manager))
	var meditate := EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [individual])
	if manager.action_allowed(individual, meditate):
		out.append(_option(meditate, meditate_score(individual)))
	# Running away is no option for a rival, unless it is fearful and its talent allows it.
	var flee := EncounterAction.of_kind(EncounterAction.Kind.FLEE, [individual])
	if (
		_is_fearful(individual)
		and manager.menu_kinds(individual).has(EncounterAction.Kind.FLEE)
		and individual.eth >= manager.flee_cost(individual)
		and manager.action_allowed(individual, flee)
	):
		out.append(_option(flee, BalanceData.current().rival_flee_score))
	for o in out:
		o.frequency *= mood_weight(individual, o.action, manager)
	return out


## "Rivals can use the following actions: [...] Use / Give Object" (design doc, "Pursuits +
## Encounters"). Each kind of object the rival carries, used on itself, when it would do something
## now: a rune stone is worth what a healing ability is, a tea drop what any useful ability is, and
## a smoke bomb what running away is, for a fearful rival only. What it gives the players, it gives
## in a dialogue.
static func _object_options(individual: EncounterIndividual, manager: EncounterManager) -> Array:
	var out: Array = []
	if (
		not manager.object_provider.is_valid()
		or not manager.kind_allowed(individual, EncounterAction.Kind.USE_OBJECT)
	):
		return out
	var b := BalanceData.current()
	var seen: Array = []
	for id in individual.carried_objects:
		var obj: ObjectData = manager.object_provider.call(id)
		if seen.has(id) or obj == null or not EncounterObjects.helps(obj, individual):
			continue
		seen.append(id)
		var score := 0.0
		match obj.effect:
			GameEnums.ObjectEffect.HEAL_DEN:
				score = _missing(individual.den, individual.max_den) * b.rival_support_need
			GameEnums.ObjectEffect.CURE_POISON:
				score = b.rival_utility_score
			GameEnums.ObjectEffect.FLEE_ENCOUNTER when _is_fearful(individual):
				score = b.rival_flee_score
		if score > 0.0:
			var use := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [individual])
			use.object_id = id
			out.append(_option(use, score))
	return out


## How the examined rival reacts to a player character's Examine (see
## [method EncounterManager.examine_reaction]): a Talk to the examiner on the rival's own chance of
## opening a dialogue ([method talk_chance]), otherwise the scored draw among its abilities aimed
## at the examiner. Falls back on the one possible when the other is not; null when neither is.
static func examine_reaction(
	individual: EncounterIndividual,
	examiner: EncounterIndividual,
	manager: EncounterManager,
	rng: RandomNumberGenerator
) -> EncounterAction:
	var talk: EncounterAction = null
	if (
		manager.menu_kinds(individual).has(EncounterAction.Kind.TALK)
		and manager.talk_targets(individual).has(examiner)
	):
		talk = EncounterAction.of_kind(EncounterAction.Kind.TALK, [examiner])
		if not manager.action_allowed(individual, talk):
			talk = null
	var challenges: Array = []
	for o in options(individual, manager):
		var action: EncounterAction = o.action
		if action.kind == EncounterAction.Kind.ABILITY and action.targets == [examiner]:
			challenges.append(o)
	if challenges.is_empty():
		return talk if talk_chance(individual, manager) > 0.0 else null
	if talk != null and rng.randf() < talk_chance(individual, manager):
		return talk
	return choose(challenges, rng)


static func _option(action: EncounterAction, score: float, freq := 1.0) -> Dictionary:
	return {"action": action, "score": score, "frequency": freq}


## How often a rival plays `ability`, as a multiplier on its draw weight (design doc, "Rivals"):
## [member BalanceData.rival_weight_commonly] for its natives (its variety's origin abilities),
## [member BalanceData.rival_weight_rarely] for the Forlorn ability of an ORDINARY rival, and
## [member BalanceData.rival_weight_sometimes] for what it learned from other varieties. A Forlorn
## rival's Forlorn ability is one of its 3 natives. 1 for a player character.
static func frequency(individual: EncounterIndividual, ability: AbilityData) -> float:
	var b := BalanceData.current()
	if individual.is_player or individual.species == null:
		return 1.0
	if ability.id == individual.species.forlorn_ability and not individual.is_forlorn:
		return b.rival_weight_rarely
	if individual.species.origin_abilities.has(ability.id):
		return b.rival_weight_commonly
	return b.rival_weight_sometimes


## Picks one of [method options] at random, each in proportion to its score raised to
## [member BalanceData.rival_choice_sharpness], times its [method frequency]: the higher the
## sharpness, the more the best option dominates; the frequencies keep their ratios whatever it is.
static func choose(options_list: Array, rng: RandomNumberGenerator) -> EncounterAction:
	if options_list.is_empty():
		# Everything forbidden: the doc's "…", which passes without giving up its place.
		return EncounterAction.of_kind(EncounterAction.Kind.PASS)
	var sharpness := BalanceData.current().rival_choice_sharpness
	var weights: Array[float] = []
	var total := 0.0
	for o in options_list:
		var w := pow(maxf(o.score, 0.0), sharpness) * float(o.get("frequency", 1.0))
		weights.append(w)
		total += w
	if total <= 0.0:
		return options_list.back().action  # Meditate, last when it is allowed
	var draw := rng.randf() * total
	for i in options_list.size():
		draw -= weights[i]
		if draw < 0.0:
			return options_list[i].action
	return options_list.back().action


## An ability on one target: what it does (damage, help, hindrance) weighed by how much the
## situation needs it, then the repetition penalty. How often its kind is played is apart, see
## [method frequency].
static func ability_score(
	individual: EncounterIndividual,
	ability: AbilityData,
	target: EncounterIndividual,
	manager: EncounterManager
) -> float:
	var b := BalanceData.current()
	var score := 0.0
	if ability.tags.has("damage") and target != individual:
		score += _damage_score(individual, ability, target, manager)
	var missing_den := _missing(individual.den, individual.max_den)
	var missing_eth := _missing(individual.eth, individual.max_eth)
	if ability.tags.has("recover DEN"):
		score += missing_den * b.rival_support_need
	if ability.tags.has("recover ETH"):
		score += missing_eth * b.rival_support_need
	if (
		ability.tags.has("damage reduction/increase or immunity")
		or ability.tags.has("redirect next damage received")
	):
		score += b.rival_utility_score + missing_den * b.rival_support_need * 0.5
	for tag in [
		"change weakness",
		"limit actions",
		"ETH loss",
		"change next TO",
		"force Talk",
		"gives info/Examine bonus",
		"recover actions"
	]:
		if ability.tags.has(tag):
			score += b.rival_utility_score
			break
	# An ability with no tag the score knows still gets played now and then.
	if score <= 0.0:
		score = b.rival_utility_score * 0.5
	var before = manager.history.previous_turn(individual)
	if before != null and before.ability_id == ability.id:
		score *= 1.0 - clampf(b.rival_repeat_malus, 0.0, 1.0)
	return score


## Damage, relative to an ordinary hit, raised by the conditions the doc rewards (the target's
## exposed weakness, a shared Spiricosm, the same variety), and more when it would finish the
## target off. A weakness or a DEN the individual cannot see counts for nothing: it does not guess.
static func _damage_score(
	individual: EncounterIndividual,
	ability: AbilityData,
	target: EncounterIndividual,
	manager: EncounterManager
) -> float:
	var b := BalanceData.current()
	var base := ability.base_damage if ability.base_damage > 0 else b.damage_normal
	var conditions := 0
	var pos := GameEnums.TurnPosition.MIDDLE
	if manager.timeline:
		pos = manager.timeline.position_of(target)
	var weakness := target.active_weakness(pos)
	if (
		ability.energy != GameEnums.Energy.NONE
		and ability.energy == weakness
		and manager.sight.sees_weakness(individual.is_player, target, weakness)
	):
		conditions += 1
	if individual.species and target.species:
		if individual.species.spiricosm == target.species.spiricosm:
			conditions += 1
		if individual.species.id == target.species.id:
			conditions += 1
	var expected := base * (1.0 + b.modifier_per_condition * conditions)
	var score := expected / float(b.damage_normal)
	if expected >= target.den and manager.sight.sees_den(individual.is_player, target):
		score *= 1.0 + b.rival_finish_bonus
	return score


## Meditate: worth little with a full ETH, much when the rival can hardly pay for anything.
static func meditate_score(individual: EncounterIndividual) -> float:
	var b := BalanceData.current()
	var missing := _missing(individual.eth, individual.max_eth)
	return b.rival_meditate_base + missing * b.rival_support_need


## The missing share of a gauge, 0 when full and 1 when empty.
static func _missing(value: int, maximum: int) -> float:
	if maximum <= 0:
		return 0.0
	return clampf(1.0 - float(value) / float(maximum), 0.0, 1.0)
