## Radiant Secret — forlorn fliritus · Heat · normal · [change weakness, force Talk]
## MECHANIC: the user's and its allies' weakness becomes Heat until their next turn; on later
## turns the targeted rival talks more readily: until the user's next turn, each targeted rival
## is likelier to Talk by the balance step (the doc gives no figure).
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const ActionWeights := preload("res://scripts/encounter/effects/action_weights.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	for m in ctx.team():
		ctx.set_weakness(m, GameEnums.Energy.HEAT, 1, m)  # until THEIR next turn
	for t in ctx.targets:
		if ctx.is_opponent(t):
			ActionWeights.weigh(
				ctx, t, EncounterAction.Kind.TALK, BalanceData.current().action_weight_bonus
			)
