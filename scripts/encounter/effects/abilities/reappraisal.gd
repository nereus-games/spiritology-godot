## Reappraisal — hibulus · Arcane · [change weakness, recover ETH]
## MECHANIC: unusable on turn 1. The user's weakness is hidden from the rivals until its next
## turn; it picks a new weakness out of 2, hidden and stable; and it gains X ETH.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return OneOffs.past_first_turn(ctx)


func choices(ctx: EncounterContext) -> Array:
	return AbilityChoices.new_weaknesses(ctx, ctx.user, 2)


func choice_prompt(ctx: EncounterContext) -> String:
	return AbilityChoices.prompt(ctx, "UI_CHOICE_WEAKNESS_UNTIL_NEXT", ctx.user)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	var picked: GameEnums.Energy = AbilityChoices.taken(ctx, choices(ctx))
	ctx.hide_weakness(ctx.user)
	ctx.change_weakness(ctx.user, EncounterIndividual.UNTIL_NEXT_TURN, false, picked)
	ctx.recover_eth(ctx.user, ctx.dmg(&"small"))
