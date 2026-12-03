## Takes actions away from the targets on their coming turns.
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const DEFAULT_AMOUNT := 1


func tag() -> StringName:
	return &"limit actions"


func execute(ctx: EncounterContext) -> void:
	for t in ctx.targets:
		ctx.limit_actions(t, DEFAULT_AMOUNT)
