## Black Soaking — forlorn malcouli · Arcane · normal · [change weakness, immunity]
## MECHANIC: the user picks a new weakness from 3 random ones, for this turn and the next, and
## is immune to Arcane damage until its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func choices(ctx: EncounterContext) -> Array:
	return AbilityChoices.new_weaknesses(ctx, ctx.user, 3)


func choice_prompt(ctx: EncounterContext) -> String:
	return AbilityChoices.prompt(ctx, "UI_CHOICE_WEAKNESS_TWO_TURNS", ctx.user)


func execute(ctx: EncounterContext) -> void:
	var picked: GameEnums.Energy = AbilityChoices.taken(ctx, choices(ctx))
	ctx.change_weakness(ctx.user, EncounterIndividual.THIS_TURN_AND_NEXT, false, picked)
	ctx.grant_immunity(ctx.user, [GameEnums.Energy.ARCANE])
