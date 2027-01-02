## Placebo Sprinkle — matzal · Fluid · mini · mini (5) · [change weakness, damage, recover actions]
## MECHANIC: everyone takes damage; next turn, random individuals, the user among them, lose their
## weakness and get all their actions and abilities back.
##
## "All their actions and abilities back" lifts every restriction, ban and lost action on them
## (`action_rules.gd`) as the next turn begins, those that were to weigh on it included.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	for f in ctx.all_individuals:
		if not f.is_dissolved():
			ctx.deal_damage(f, ctx.base_damage())
	var standing := ctx.all_individuals.filter(func(f): return not f.is_dissolved())
	OneOffs.at_next_turn(ctx, standing.filter(func(_f): return ctx.rng.randf() < 0.5))


func next_turn(ctx: EncounterContext, _kept) -> void:
	for f in ctx.targets:
		ctx.remove_weakness(f)
		ctx.recover_actions(f, ctx.ALL_ACTIONS)
