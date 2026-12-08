## Placebo Sprinkle — matzal · Fluid · mini · mini (5) · [change weakness, damage, recover actions]
## MECHANIC: everyone takes damage; next turn, random individuals lose their weakness and get
## all their actions and abilities back.
##
## "All their actions and abilities back" lifts every restriction, ban and lost action on them
## (`action_rules.gd`), and does so at once rather than next turn: what it lifts would otherwise
## still weigh on the turn it is meant to free.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	for f in ctx.all_individuals:
		if not f.is_dissolved():
			ctx.deal_damage(f, ctx.base_damage())
	for f in ctx.others():
		if ctx.rng.randf() < 0.5:
			ctx.remove_weakness(f)
			ctx.recover_actions(f, ctx.ALL_ACTIONS)
