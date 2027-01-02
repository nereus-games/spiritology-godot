## Unavailability — skorpis · Toxic · [ETH loss, redirect next damage received]
## MECHANIC: until the user's next turn, any individual that targets it loses X ETH, and damage
## aimed at it is redirected to a random other individual. "Targets it" is an action that names
## the user among its targets; an ability that simply hits everyone does not.
extends "res://scripts/encounter/effects/ability_script.gd"

const DamageRules := preload("res://scripts/encounter/effects/damage_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EthLossEffect := preload("res://scripts/encounter/effects/eth_loss_effect.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	DamageRules.redirect_every_hit(ctx, EncounterIndividual.Redirect.ANYONE)
	ctx.watch_reactions()


func react(ctx: EncounterContext, event) -> void:
	if event.actor != ctx.user and event.targeted(ctx.user):
		ctx.drain_eth(event.actor, EthLossEffect.DEFAULT_AMOUNT)
