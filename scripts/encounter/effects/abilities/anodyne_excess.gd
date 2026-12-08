## Anodyne Excess — vérnal · Variable · single use · [change weakness]
## MECHANIC: every turn, the other individuals have a high chance of taking this ability's
## energy as their weakness, and the rivals' ETH/DEN readouts go invisible (a UI effect). Both
## last until the end of the encounter, or until the user Meditates.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const WEAKNESS_CHANCE := 0.7


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.request_ui(&"hide_rival_stats", {"until": "encounter_end", "cancel_on": "meditate"})
	for o in ctx.others():
		if ctx.rng.randf() < WEAKNESS_CHANCE:
			ctx.set_weakness(o, ctx.energy(), EncounterIndividual.FOR_ENCOUNTER)
