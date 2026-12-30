## Hyping Up — ravbak · Arcane · medium · mini (5) · [damage, force Talk]
## MECHANIC: every rival takes damage; then a 50% chance that EVERYONE takes damage; from next
## turn to the end of the encounter, every rival is likelier to Talk to the user, by the balance
## step (the doc gives no figure), whether or not the 50% roll hit everyone. Used again, that part
## does not add up.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const ActionWeights := preload("res://scripts/encounter/effects/action_weights.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	for r in ctx.opponents():
		ctx.deal_damage(r, ctx.base_damage())
	if ctx.rng.randf() < 0.5:
		for f in ctx.all_individuals:
			if not f.is_dissolved():
				ctx.deal_damage(f, ctx.base_damage())
	OneOffs.at_next_turn(ctx)


func next_turn(ctx: EncounterContext, _kept) -> void:
	for r in ctx.opponents():
		ActionWeights.weigh_from_now_on(ctx, r, [EncounterAction.Kind.TALK], ctx.user)
