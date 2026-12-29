## Libation — mastél · Fluid · mini · [change weakness, recover DEN]
## MECHANIC: the user and a targeted rival both gain 7 DEN (the small tier), and their
## weakness becomes Fluid for this turn and the next.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	ctx.recover_den(ctx.user, ctx.dmg(&"small"))
	ctx.set_weakness(ctx.user, GameEnums.Energy.FLUID, 2)
	var t = ctx.primary()
	if t:
		ctx.recover_den(t, ctx.dmg(&"small"))
		ctx.set_weakness(t, GameEnums.Energy.FLUID, 2)
