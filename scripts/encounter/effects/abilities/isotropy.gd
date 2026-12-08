## Isotropy — firulis · [damage reduction/immunity]
## MECHANIC: until its next turn the user can neither lose nor gain DEN, and its weakness cannot
## be changed: it stays the current one whatever position it holds.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.set_weakness(ctx.user, ctx.weakness_of(ctx.user))  # freezes the current weakness
	ctx.lock_weakness(ctx.user)
	ctx.freeze_den(ctx.user)
