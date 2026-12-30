## Caustic Wave — spodra · Toxic · mini · mini (5) · [change weakness, damage]
## MECHANIC: every rival takes damage; each one hit has an X% chance of its weakness being
## Toxic next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")
const WEAKNESS_CHANCE := 0.5  ## the design doc's "X %", still to be balanced


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	var turning: Array = []
	for r in ctx.opponents():
		ctx.deal_damage(r, ctx.base_damage())
		if ctx.rng.randf() < WEAKNESS_CHANCE:
			turning.append(r)
	OneOffs.at_next_turn(ctx, turning)


func next_turn(ctx: EncounterContext, _kept) -> void:
	for r in ctx.targets:
		ctx.set_weakness(r, GameEnums.Energy.TOXIC)
