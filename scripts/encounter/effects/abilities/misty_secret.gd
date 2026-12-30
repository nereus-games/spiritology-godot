## Misty Secret — vilgane · Fluid · normal · [change weakness, limit actions]
## MECHANIC: everyone's weakness becomes Fluid until their next turn; from next
## turn to the end of the encounter, every rival is 25 points likelier to Meditate and to use an
## object. Used again, that part does not add up with itself. A rival that carries an object plays
## one on itself when the weight wins the draw (see [AutoAgent]); one that carries none has
## nothing to use, and the weight stays recorded.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const ActionWeights := preload("res://scripts/encounter/effects/action_weights.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	for f in ctx.all_individuals:
		if not f.is_dissolved():
			ctx.set_weakness(f, GameEnums.Energy.FLUID, 1, f)  # until THEIR next turn
	OneOffs.at_next_turn(ctx)


func next_turn(ctx: EncounterContext, _kept) -> void:
	var kinds := [EncounterAction.Kind.MEDITATE, EncounterAction.Kind.USE_OBJECT]
	for r in ctx.opponents():
		ActionWeights.weigh_from_now_on(ctx, r, kinds)
