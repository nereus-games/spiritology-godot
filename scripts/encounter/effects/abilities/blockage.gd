## Blockage — spodra · Fluid · mini · single use · [ETH loss, change weakness]
## MECHANIC: the target has no weakness until its next turn; if it is a teammate or a rival, it
## also loses X ETH.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.ANYONE


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t == null:
		return
	ctx.remove_weakness(t)
	if t != ctx.user:
		ctx.drain_eth(t, ctx.dmg(&"small"))
