## Caustic Wave — spodra · Toxic · mini · mini (5) · [change weakness, damage]
## MECHANIC: every rival takes damage; each one hit has an X% chance of its weakness turning
## Toxic.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const WEAKNESS_CHANCE := 0.5  ## the design doc's "X %", still to be balanced


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	for r in ctx.opponents():
		ctx.deal_damage(r, ctx.base_damage())
		if ctx.rng.randf() < WEAKNESS_CHANCE:
			ctx.set_weakness(r, GameEnums.Energy.TOXIC)
