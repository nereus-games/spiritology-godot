## Drains ETH from the targets.
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
## TODO: not a figure the doc gives.
const DEFAULT_AMOUNT := 5


func tag() -> StringName:
	return &"ETH loss"


func execute(ctx: EncounterContext) -> void:
	for t in ctx.targets:
		ctx.drain_eth(t, DEFAULT_AMOUNT)
