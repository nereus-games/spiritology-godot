## Changes the coming turn order (Shuffle, Tumult).
## When several such effects land in one turn, only the last counts — [EncounterTimeline]
## holds the requests and settles it at the end of the turn.
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func tag() -> StringName:
	return &"change next TO"


func execute(ctx: EncounterContext) -> void:
	ctx.change_turn_order({"ability": ctx.ability.id})
