## Social Capital — oléni · normal · [change weakness, recover ETH]
## MECHANIC: a targeted teammate gains X ETH per individual in the encounter, not counting itself
## or the user; the user may, or may not, pick it a new weakness out of 2,
## even if the target's weakness is locked; the lock then continues as normal.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.TEAMMATE


func choices(ctx: EncounterContext) -> Array:
	var t = ctx.chosen_or(ctx.user)
	return [AbilityChoices.same_weakness(ctx, t)] + AbilityChoices.new_weaknesses(ctx, t, 2)


func choice_prompt(ctx: EncounterContext) -> String:
	return AbilityChoices.prompt(ctx, "UI_CHOICE_WEAKNESS_THIS_TURN", ctx.chosen_or(ctx.user))


func execute(ctx: EncounterContext) -> void:
	var allies := ctx.allies()
	var t = ctx.chosen_or(null)
	if not ctx.is_ally(t):
		t = ctx.random_of(allies) if not allies.is_empty() else ctx.user
		ctx.targets = [t]
	var n := ctx.others().filter(func(f): return f != t).size()
	ctx.recover_eth(t, ctx.dmg(&"small") * n)
	var picked = AbilityChoices.taken(ctx, choices(ctx))
	if not is_same(picked, AbilityChoices.KEEP):
		ctx.change_weakness(t, EncounterIndividual.THIS_TURN, true, picked)
