## Appeal to Popularity — granop · Toxic · a lot · normal (10) · [damage]
## MECHANIC: requires at least 2 individuals sharing a weakness; one rival takes the damage as
## many times as the largest same-weakness group is big.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func is_usable(ctx: EncounterContext) -> bool:
	return ctx.largest_same_weakness_group() >= 2


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	var t = ctx.primary()
	if t:
		ctx.deal_damage(t, ctx.base_damage() * ctx.largest_same_weakness_group())
