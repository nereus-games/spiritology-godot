## Role Model — fopin · Fluid · [force Talk]
## MECHANIC: rivals whose weakness is Fluid are forced to Talk, in turn order; if none has that
## weakness, one rival is picked at random.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	var targets := ctx.opponents().filter(
		func(r): return ctx.weakness_of(r) == GameEnums.Energy.FLUID
	)
	if targets.is_empty():
		var r = ctx.random_opponent()
		if r:
			targets = [r]
	for r in targets:
		ctx.force_talk(r)
