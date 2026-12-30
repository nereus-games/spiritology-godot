## Isotropy — firulis · [damage reduction/immunity]
## MECHANIC: until its next turn the user can neither lose nor gain DEN, and its weakness cannot
## be changed: it stays the current one whatever position it holds.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	# Freezes the current weakness.
	ctx.set_weakness(ctx.user, ctx.weakness_of(ctx.user), EncounterIndividual.UNTIL_NEXT_TURN)
	ctx.lock_weakness(ctx.user)
	ctx.freeze_den(ctx.user)
