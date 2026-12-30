## Black Soaking — forlorn malcouli · Arcane · normal · [change weakness, immunity]
## MECHANIC: the user picks a new weakness from 3 random ones, for this turn and the next, and
## is immune to Arcane damage until its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	# Picked automatically among 3.
	ctx.change_weakness(ctx.user, EncounterIndividual.THIS_TURN_AND_NEXT)
	ctx.grant_immunity(ctx.user, [GameEnums.Energy.ARCANE])
