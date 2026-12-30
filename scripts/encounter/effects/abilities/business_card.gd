## Business Card — hibulus · Variable · single use · [force Talk, recover DEN]
## MECHANIC: during next turn, rivals sharing the user's origin are 25 % likelier to Talk to it (25
## points of probability added to their chance, and their Talk is aimed at the user); the user gains
## 7 DEN (the small tier) each time any rival Talks to it.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const ActionWeights := preload("res://scripts/encounter/effects/action_weights.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	OneOffs.at_next_turn(ctx)


func next_turn(ctx: EncounterContext, _kept) -> void:
	if ctx.user.is_dissolved() or ctx.user.has_left():
		return  # nobody left to Talk to
	ctx.watch_reactions(EncounterIndividual.THIS_TURN)
	for r in ActionWeights.same_origin_opponents(ctx):
		ActionWeights.weigh(
			ctx,
			r,
			EncounterAction.Kind.TALK,
			BalanceData.current().business_card_talk_bonus,
			EncounterIndividual.THIS_TURN,
			ctx.user
		)


func react(ctx: EncounterContext, event) -> void:
	if ctx.is_opponent(event.actor) and event.is_action_of(EncounterAction.Kind.TALK):
		if event.targeted(ctx.user):
			ctx.recover_den(ctx.user, ctx.dmg(&"small"))
