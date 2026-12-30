## Brooding Fire — fliritus · Heat · normal · [change weakness, recover DEN, recover ETH]
## MECHANIC: the teammate loses its weakness until its next turn; if the user's weakness is Heat,
## the teammate also gains X DEN and X ETH.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	var heat := ctx.weakness_of(ctx.user) == GameEnums.Energy.HEAT
	for a in ctx.allies():
		ctx.remove_weakness(a, EncounterIndividual.UNTIL_NEXT_TURN, a)
		if heat:
			ctx.recover_den(a, ctx.dmg(&"normal"))
			ctx.recover_eth(a, ctx.dmg(&"normal"))
