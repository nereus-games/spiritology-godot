## Hardening — firulis · Crystal · normal · [damage reduction/immunity]
## MECHANIC: a target on the team becomes immune to Crystal damage and has all damage it takes
## halved until its next turn. In following turns, what the whole team's Talks yield in IFP is cut
## by [member BalanceData.hardening_talk_penalty], except if they used Active Listening.
##
## "In following turns" is from next turn to the end of the encounter, as in the other abilities
## that say so; used again, the penalty does not add up. "If they used Active Listening" is read
## Talk by Talk: the one Active Listening turns into an Examine yields all of it, the next ones are
## cut again.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const NextTurnModifiers := preload("res://scripts/encounter/effects/next_turn_modifiers.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.TEAM


func execute(ctx: EncounterContext) -> void:
	var t = ctx.chosen_or(ctx.user)  # a target on the team
	ctx.grant_immunity(t, [GameEnums.Energy.CRYSTAL], t)
	ctx.scale_all_damage(t, 0.5, EncounterIndividual.UNTIL_NEXT_TURN, t)
	OneOffs.at_next_turn(ctx, ctx.team())


func next_turn(ctx: EncounterContext, _kept) -> void:
	for member in ctx.targets:
		NextTurnModifiers.penalize_talks(
			ctx, member, 1.0 - BalanceData.current().hardening_talk_penalty
		)
