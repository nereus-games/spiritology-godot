## Liminal Ritual — lulupéa · Variable · single use · [change weakness, recover DEN]
## MECHANIC: usable only while some individual has no weakness. Every individual without one
## regains X DEN and takes this ability's energy as its weakness, until the end of the encounter
## unless another ability changes it.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return not _without_weakness(ctx).is_empty()


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	for f in _without_weakness(ctx):
		ctx.recover_den(f, ctx.dmg(&"normal"))
		ctx.set_weakness(f, ctx.energy(), EncounterIndividual.FOR_ENCOUNTER)


func _without_weakness(ctx: EncounterContext) -> Array:
	return ctx.all_individuals.filter(
		func(f): return not f.is_dissolved() and ctx.weakness_of(f) == GameEnums.Energy.NONE
	)
