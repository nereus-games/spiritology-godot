## Sends the user's next incoming damage to someone else (Victimism).
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func tag() -> StringName:
	return &"redirect next damage received"


func execute(ctx: EncounterContext) -> void:
	var to_target = ctx.targets[0] if not ctx.targets.is_empty() else null
	ctx.redirect_next_damage(ctx.user, to_target)
