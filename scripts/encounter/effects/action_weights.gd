## What the abilities that make rivals Talk, Meditate or use objects "more often" ask for.
##
## Kept out of [EncounterContext] on purpose: it is at its limit of public methods, and this is
## one small, self-contained rule. Everything is anchored to the ability's user and lasts until
## its next turn, unless `turns` says otherwise ([constant EncounterIndividual.FOR_ENCOUNTER]
## for the rest of the encounter). The weight itself lives on the individual, see
## [method EncounterIndividual.add_action_weight]; the choice it changes is made by [AutoAgent].

## Makes `target` likelier to pick the base action `kind` by `bonus`, a probability added on top
## of what it already has. A `focus` aims the Talk at someone. Logs it through the context.

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


static func weigh(
	ctx: EncounterContext,
	target,
	kind: int,
	bonus: float,
	turns := EncounterIndividual.UNTIL_NEXT_TURN,
	focus = null
) -> void:
	if not (target is EncounterIndividual) or target.is_dissolved():
		return
	ctx.reached.append(target)
	var focus_who: EncounterIndividual = focus if focus is EncounterIndividual else null
	var anchor: EncounterIndividual = ctx.user if ctx.user is EncounterIndividual else null
	var source := ctx.ability.id if ctx.ability != null else &""
	target.add_action_weight(kind, bonus, anchor, turns, focus_who, source)
	var key := "LOG_WEIGHT_TALK"
	if kind == EncounterAction.Kind.MEDITATE:
		key = "LOG_WEIGHT_MEDITATE"
	elif kind == EncounterAction.Kind.USE_OBJECT:
		key = "LOG_WEIGHT_OBJECT"
	ctx.note(TranslationServer.translate(key) % target.display_name())


## "In following turns", as the doc settled it: from next turn to the end of the encounter, unless
## another effect changes it. To be called from [method AbilityScript.next_turn]. Makes `target`
## likelier to pick each of `kinds` by the balance step, once: used again, the same ability does
## not add up with itself, and the log says so.
static func weigh_from_now_on(ctx: EncounterContext, target, kinds: Array, focus = null) -> void:
	if not (target is EncounterIndividual) or target.is_dissolved():
		return
	for w in target.action_weights:
		if w[4] == ctx.ability.id:
			var ability := TranslationServer.translate(ctx.ability.name_key())
			var said := TranslationServer.translate("LOG_WEIGHT_ALREADY")
			ctx.note(said % [ability, target.display_name()])
			return
	var bonus := BalanceData.current().action_weight_bonus
	for kind in kinds:
		weigh(ctx, target, kind, bonus, EncounterIndividual.FOR_ENCOUNTER, focus)


## The opponents sharing the user's origin, its Spiricosm.
static func same_origin_opponents(ctx: EncounterContext) -> Array:
	var out: Array = []
	for f in ctx.opponents():
		if f.species and ctx.user.species and f.species.spiricosm == ctx.user.species.spiricosm:
			out.append(f)
	return out
