## Ghosting — fliritus · Toxic · mini · normal (10) · [damage]
## MECHANIC: requires the user to have Talked to a rival on the previous turn, and that rival to
## still be around. The user flees the encounter alone, and the rival it spoke to takes damage.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func takes_user_away() -> bool:
	return true


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.deal_damage(t, ctx.base_damage())
	ctx.flee(ctx.user)
