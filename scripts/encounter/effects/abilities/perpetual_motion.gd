## Perpetual Motion — forlorn matzal · [ETH loss → recover ETH, in fact]
## MECHANIC: the target recovers X ETH, more if it has no weakness.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.ANYONE


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		var amount := (
			ctx.dmg(&"normal") if ctx.weakness_of(t) == GameEnums.Energy.NONE else ctx.dmg(&"small")
		)
		ctx.recover_eth(t, amount)
