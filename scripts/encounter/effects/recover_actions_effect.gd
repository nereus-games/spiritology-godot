## Gives actions back.
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const DEFAULT_AMOUNT := 1


func tag() -> StringName:
	return &"recover actions"


func execute(ctx: EncounterContext) -> void:
	ctx.recover_actions(ctx.user, DEFAULT_AMOUNT)
