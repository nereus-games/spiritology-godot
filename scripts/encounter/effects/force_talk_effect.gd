## Forces the target to Talk, opening the peaceful route.
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func tag() -> StringName:
	return &"force Talk"


func execute(ctx: EncounterContext) -> void:
	for t in ctx.targets:
		ctx.force_talk(t)
