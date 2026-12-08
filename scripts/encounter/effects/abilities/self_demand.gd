## Self-Demand — gaiaz · Variable · normal · [limit actions, recover DEN]
## MECHANIC: the user gains X DEN; on its next turn it can only use abilities of this ability's
## energy.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.recover_den(ctx.user, ctx.dmg(&"normal"))
	ctx.restrict_to(ctx.user, [ctx.abilities_of_key(ctx.energy())])
