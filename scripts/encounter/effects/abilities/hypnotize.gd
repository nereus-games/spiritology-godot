## Hypnotize — jézal · Fluid · [ETH loss, limit actions]
## MECHANIC: the targeted rival loses a random action on its next turn, and loses X ETH.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.drain_eth(t, ctx.dmg(&"small"))
		ctx.limit_actions(t, 1)
