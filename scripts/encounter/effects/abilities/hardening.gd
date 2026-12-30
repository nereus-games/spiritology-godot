## Hardening — firulis · Crystal · normal · [damage reduction/immunity]
## MECHANIC: a target on the team becomes immune to Crystal damage and has all damage it takes
## halved until its next turn, and (the doc's "info penalty on Talk") what its Talk yields in
## IFP is cut by [member BalanceData.hardening_talk_penalty] through its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const NextTurnModifiers := preload("res://scripts/encounter/effects/next_turn_modifiers.gd")


func targeting() -> Targeting:
	return Targeting.TEAM


func execute(ctx: EncounterContext) -> void:
	var t = ctx.chosen_or(ctx.user)  # a target on the team
	ctx.grant_immunity(t, [GameEnums.Energy.CRYSTAL], t)
	ctx.scale_all_damage(t, 0.5, EncounterIndividual.UNTIL_NEXT_TURN, t)
	# Two turns of the user's: a penalty that ended as its next turn began could never touch the
	# Talk it is meant to weigh on. The doc does not time it; this is the least surprising reading.
	NextTurnModifiers.scale_talk_info(ctx, t, 1.0 - BalanceData.current().hardening_talk_penalty, 2)
