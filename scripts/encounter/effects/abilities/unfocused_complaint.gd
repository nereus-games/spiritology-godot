## Unfocused Complaint — niyat · Toxic · a lot · small (7) · [ETH loss, damage, limit actions]
## MECHANIC: any other individual that uses Meditate this turn takes damage, loses X ETH, and
## cannot Meditate next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.watch_reactions(EncounterIndividual.THIS_TURN)


func react(ctx: EncounterContext, event) -> void:
	if event.actor == ctx.user or not event.is_action_of(EncounterAction.Kind.MEDITATE):
		return
	ctx.deal_damage(event.actor, ctx.base_damage())
	ctx.drain_eth(event.actor, ctx.dmg(&"small"))
	ctx.restrict_to(event.actor, ["UI_ENCOUNTER_ACTION_MEDITATE"], true)
