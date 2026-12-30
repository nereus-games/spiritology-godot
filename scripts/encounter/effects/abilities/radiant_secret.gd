## Radiant Secret — forlorn fliritus · Heat · normal · [change weakness, force Talk]
## MECHANIC: the user's and its allies' weakness becomes Heat until their next turn; from next
## turn to the end of the encounter, the targeted rival is likelier to Talk to the user, by the
## balance step (the doc gives no figure). Used again on it, that part does not add up.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const ActionWeights := preload("res://scripts/encounter/effects/action_weights.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	for m in ctx.team():
		ctx.set_weakness(m, GameEnums.Energy.HEAT, 1, m)  # until THEIR next turn
	OneOffs.at_next_turn(ctx, ctx.targets.filter(ctx.is_opponent))


func next_turn(ctx: EncounterContext, _kept) -> void:
	for t in ctx.targets:
		ActionWeights.weigh_from_now_on(ctx, t, [EncounterAction.Kind.TALK], ctx.user)
