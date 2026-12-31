## Denial of Choice — kurkab · Toxic · a lot · [change weakness, recover DEN]
## MECHANIC: the user gains 25 DEN and loses its weakness; one rival that has a weakness,
## drawn at random, loses it too.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")

## The doc's figure, to be tested: it may well go up. It matches no damage tier.
const DEN_GAIN := 25


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.recover_den(ctx.user, DEN_GAIN)
	ctx.remove_weakness(ctx.user)
	var with_weakness := ctx.opponents().filter(
		func(r): return ctx.weakness_of(r) != GameEnums.Energy.NONE
	)
	if not with_weakness.is_empty():
		ctx.remove_weakness(ctx.random_of(with_weakness))
