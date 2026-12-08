## Anomaly — kalilk · small (7) · [damage, limit actions]
## MECHANIC: small damage to one rival; the user loses one of its actions next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.deal_damage(t, ctx.dmg(&"small"))
	ctx.limit_actions(ctx.user, 1)
