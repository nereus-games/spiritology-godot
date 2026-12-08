## Gray-Gray — basipik · Arcane · single use · [damage reduction/immunity]
## MECHANIC: the rivals can no longer see the user's DEN or weakness (a UI effect) for the rest
## of the encounter; the user is immune to Arcane damage until its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.hide_weakness(ctx.user)
	ctx.request_ui(&"hide_user_den_weakness", {"individual": ctx.user.species_id()})
	ctx.grant_immunity(ctx.user, [GameEnums.Energy.ARCANE])
