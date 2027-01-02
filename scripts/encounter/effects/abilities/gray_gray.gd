## Gray-Gray — basipik · Arcane · single use · [damage reduction/immunity]
## MECHANIC: the rivals can no longer see the user's DEN or weakness (a UI effect) for the rest
## of the encounter; the user is immune to Arcane damage until its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.hide_weakness(ctx.user, EncounterIndividual.FOR_ENCOUNTER)
	ctx.hide_den(ctx.user, EncounterIndividual.FOR_ENCOUNTER)
	ctx.grant_immunity(ctx.user, [GameEnums.Energy.ARCANE])
