## Critical Mass — gélmi · a lot · [damage, recover DEN]
## MECHANIC: for every completed turn of the encounter, every team member gains X DEN, and then, if
## the whole team is at full DEN, every rival takes damage.
##
## A turn is completed once everyone has played it, so in the first one the ability does nothing.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	var turns := ctx.history.completed_rounds()
	if turns == 0:
		OneOffs.note_unmet(ctx)
	for _turn in turns:
		for m in ctx.team():
			ctx.recover_den(m, ctx.dmg(&"small"))
		if ctx.team().all(func(f): return f.den >= f.max_den):
			for r in ctx.opponents():
				ctx.deal_damage(r, ctx.base_damage())
