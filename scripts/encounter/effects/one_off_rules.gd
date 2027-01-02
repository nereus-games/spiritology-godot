## What a few abilities ask of the encounter, kept apart from [EncounterContext]: Shuffle trades ETH
## by position, Deflection doubles the damage that matches a weakness, Tactical Retreat turns
## damage into ETH, Self-Denial drains at the start of every turn, some effects only start next turn
## and some abilities are for the first of a team to act.
##
## Static functions taking the ability's own context. They live here because the context is at the
## limit of public methods the linter allows, and because nothing else uses them. The rules they
## set up are applied elsewhere: Deflection and Tactical Retreat in
## [method EncounterContext.deal_damage], the recurring drain in [EncounterManager].
extends RefCounted

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


## Shuffle: throws the turn order into disarray, everyone changing place, and every living
## individual ends up with the ETH of whoever stood where it will stand. The trade is made at once,
## with the ETH everyone has now, while the new order only takes hold at the end of the round.
static func shuffle_trading_eth(ctx: EncounterContext) -> void:
	if ctx.timeline == null or ctx.rng == null:
		ctx.change_turn_order()
		return
	var before: Array = ctx.timeline.living()
	var ahead: Array = ctx.timeline.request_derangement(ctx.rng)
	var after: Array = []
	for f in ahead:
		if not f.is_dissolved():
			after.append(f)
	var eth_of_place: Array = []
	for f in before:
		eth_of_place.append(f.eth)
	for i in mini(after.size(), eth_of_place.size()):
		# A lock against losing ETH holds against a trade as well.
		after[i].eth = (
			maxi(eth_of_place[i], after[i].eth) if after[i].eth_locked else eth_of_place[i]
		)
	ctx.note(_tr("LOG_TURN_ORDER_SHUFFLED"))
	ctx.note(_tr("LOG_ETH_TRADED"))


## Deflection: during this turn, the damage that matches an individual's exposed
## weakness is multiplied for every individual standing.
static func amplify_weakness_damage(ctx: EncounterContext, factor: float) -> void:
	for f in ctx.all_individuals:
		f.amplify_weakness_damage(factor, ctx.user, EncounterIndividual.THIS_TURN)
	ctx.note(_tr("LOG_WEAKNESS_DAMAGE_AMPLIFIED") % factor)


## Tactical Retreat: until the user's next turn, the target gets ETH instead of taking the damage
## of these energies.
static func convert_damage_to_eth(ctx: EncounterContext, target, energies: Array) -> void:
	if not (target is EncounterIndividual):
		return
	var names: Array = []
	for e in energies:
		target.convert_damage_to_eth(e, ctx.user)
		names.append(ctx._energy_name(e))
	ctx.note(_tr("LOG_DAMAGE_TO_ETH_ARMED") % [target.display_name(), ", ".join(names)])


## Self-Denial: from now on, [method AbilityScript.recur] runs at the start of each of the
## target's turns, until [method AbilityScript.on_meditated] ends it. `kept` is the ability's own
## bookkeeping, read back with [method kept_by].
static func recur_each_turn(ctx: EncounterContext, target, kept := {}) -> void:
	if target is EncounterIndividual and ctx.ability != null:
		target.add_recurring(ctx.ability, ctx.user, kept)


## What the ability keeps about its recurring effect on `bearer`, to be read and written; empty
## when the effect is not running.
static func kept_by(ctx: EncounterContext, bearer: EncounterIndividual) -> Dictionary:
	return bearer.recurring[ctx.ability.id][2] if bearer.recurring.has(ctx.ability.id) else {}


## "Next turn": [method AbilityScript.next_turn] runs as the next round begins, with those of
## `targets` that are still there and with `kept`.
static func at_next_turn(ctx: EncounterContext, targets: Array = [], kept = null) -> void:
	if ctx.user is EncounterIndividual and ctx.ability != null:
		var ids := targets.map(func(t): return t.get_instance_id())
		ctx.user.next_round.append([ctx.ability, ids, kept])


## Sublimation: the user goes second next turn, right after whoever would otherwise be first.
static func move_to_second(ctx: EncounterContext) -> void:
	ctx.reached.append(ctx.user)
	if ctx.timeline:
		ctx.timeline.request_move_after(ctx.user, [ctx.timeline.next_first_besides(ctx.user)])
	ctx.note(_tr("LOG_MOVED_SECOND") % ctx.user.display_name())


## Sublimation: the user goes right after the last of its allies next turn.
static func move_after_allies(ctx: EncounterContext) -> void:
	ctx.reached.append(ctx.user)
	if ctx.timeline:
		ctx.timeline.request_move_after(ctx.user, ctx.allies())
	ctx.note(_tr("LOG_MOVED_AFTER_ALLIES") % ctx.user.display_name())


## "Only usable by the first team member to act in a turn" (Banner, Dark Gambit, Dark Caroussel):
## whether none of the user's allies stands before it in the order.
static func is_first_of_team(ctx: EncounterContext) -> bool:
	if ctx.timeline == null:
		return true
	for f in ctx.timeline.order:
		if f == ctx.user:
			return true
		if ctx.is_ally(f) and not f.is_dissolved():
			return false
	return true


## "Not usable the first turn of an encounter" (Shadow Work, Reappraisal).
static func past_first_turn(ctx: EncounterContext) -> bool:
	return ctx.history.completed_rounds() > 0


## The line of an ability used without the condition the doc gives it.
static func note_unmet(ctx: EncounterContext) -> void:
	ctx.note(_tr("LOG_CONDITION_UNMET"))


static func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))
