## Resignation — mastél · Crystal · mini (5) · single use · [change weakness, damage, immunity]
## MECHANIC: the user and its allies take damage, lose their weakness, and are immune to Crystal
## damage until their next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	for a in ctx.team():
		ctx.deal_damage(a, ctx.base_damage())
		ctx.remove_weakness(a, EncounterIndividual.UNTIL_NEXT_TURN, a)
		ctx.grant_immunity(a, [GameEnums.Energy.CRYSTAL], a)
