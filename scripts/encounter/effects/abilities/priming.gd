## Priming — fopin · Variable · medium · [change next TO, change weakness, immunity]
## MECHANIC: a targeted teammate moves first next turn and takes this ability's energy as its
## weakness; until the user's next turn, the teammates' damage steps up one tier
## (mini to small to normal to big) and they get more info.
##
## The tier step is a modifier on the teammates, the user excepted ("teammates" is
## [method EncounterContext.allies]) and applied to the base damage of whatever they deal.
## "They get more info" raises the IFP of the teammates' Examines until the user's next turn, by
## `EXAMINE_BONUS_POINTS` points of info bonus (`examine_yield.gd`); the doc gives no figure.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const NextTurnModifiers := preload("res://scripts/encounter/effects/next_turn_modifiers.gd")
const ExamineYield := preload("res://scripts/encounter/effects/examine_yield.gd")

## Placeholder: "more info", with no amount in the doc.
const EXAMINE_BONUS_POINTS := 2


func targeting() -> Targeting:
	return Targeting.TEAMMATE


func execute(ctx: EncounterContext) -> void:
	# The teammate picked; a pick that is not a teammate (an automatic agent's) falls back on one
	# at random.
	var t = ctx.chosen_or(null)
	if not ctx.is_ally(t):
		t = ctx.random_of(ctx.allies())
	if t:
		ctx.move_to_first(t)
		ctx.set_weakness(t, ctx.energy())
	for ally in ctx.allies():
		NextTurnModifiers.step_up_damage(ctx, ally)
		ExamineYield.boost(ctx, ally, EXAMINE_BONUS_POINTS)
