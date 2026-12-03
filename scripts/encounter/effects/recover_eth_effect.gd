## Restores ETH.
extends "res://scripts/encounter/effects/ability_effect.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const DEFAULT_AMOUNT := 5


func tag() -> StringName:
	return &"recover ETH"


func execute(ctx: EncounterContext) -> void:
	ctx.recover_eth(ctx.user, DEFAULT_AMOUNT)
