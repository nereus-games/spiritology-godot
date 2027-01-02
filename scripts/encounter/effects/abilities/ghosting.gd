## Ghosting — fliritus · Toxic · mini · normal (10) · [damage]
## MECHANIC: requires the user to have Talked to a rival on the previous turn, and that rival to
## still be around. The user flees the encounter alone, and the rival it spoke to takes damage.
##
## That rival is the only target there is. The Talk is the user's own, whatever came of it; one the
## rival opened does not count.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func takes_user_away() -> bool:
	return true


func is_usable(ctx: EncounterContext) -> bool:
	return ctx.opponents().any(func(f): return can_target(ctx, f))


func can_target(ctx: EncounterContext, target) -> bool:
	return ctx.history.talked_to_last_round(ctx.user) == target


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	ctx.deal_damage(ctx.history.talked_to_last_round(ctx.user), ctx.base_damage())
	ctx.flee(ctx.user)
