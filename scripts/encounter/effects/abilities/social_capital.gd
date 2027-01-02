## Social Capital — oléni · normal · [change weakness, recover ETH]
## MECHANIC: a targeted teammate gains X ETH per individual in the encounter, not counting itself
## or the user; the user may, or may not, pick it a new weakness out of 2,
## even if the target's weakness is locked; the lock then continues as normal.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.TEAMMATE


func execute(ctx: EncounterContext) -> void:
	var allies := ctx.allies()
	var t = ctx.chosen_or(null)
	if not ctx.is_ally(t):
		t = ctx.random_of(allies) if not allies.is_empty() else ctx.user
	var n := ctx.others().filter(func(f): return f != t).size()
	ctx.recover_eth(t, ctx.dmg(&"small") * n)
	ctx.change_weakness(t, EncounterIndividual.THIS_TURN, true)
