## Overrides the targets' exposed weakness. Normally the turn position decides it; this
## forces it regardless of where they stand.
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func tag() -> StringName:
	return &"change weakness"


func execute(ctx: EncounterContext) -> void:
	for t in ctx.targets:
		ctx.change_weakness(t)
