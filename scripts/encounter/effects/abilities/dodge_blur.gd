## Dodge Blur — podargolo · Toxic · medium · mini/small · [damage, damage reduction]
## MECHANIC: the user takes small damage; any rival that uses Talk before the end of the turn
## takes damage; all other damage dealt before the end of the turn is halved, whoever takes it.
extends "res://scripts/encounter/effects/ability_script.gd"

const DamageRules := preload("res://scripts/encounter/effects/damage_rules.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.deal_damage(ctx.user, ctx.dmg(&"mini"))
	DamageRules.scale_for_everyone(ctx, 0.5)
	ctx.watch_reactions(EncounterIndividual.THIS_TURN)


func react(ctx: EncounterContext, event) -> void:
	if event.is_action_of(EncounterAction.Kind.TALK) and ctx.is_opponent(event.actor):
		ctx.spares_turn_factor = true
		ctx.deal_damage(event.actor, ctx.dmg(&"small"))
