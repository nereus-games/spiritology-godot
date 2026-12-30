## Warning — oléni · Variable · [ETH loss, damage reduction/increase or immunity]
## MECHANIC: targets another individual, which loses X ETH; damage of this ability's energy dealt
## to it is halved until its own next turn, the target's.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.OTHER


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.drain_eth(t, ctx.dmg(&"small"))
		ctx.set_energy_damage_factor(t, ctx.energy(), 0.5, EncounterIndividual.UNTIL_NEXT_TURN, t)
