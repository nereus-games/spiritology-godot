## Fake News — matzal · Toxic · a lot · [damage reduction/immunity]
## MECHANIC: the user is immune to Fluid damage until the next turn; Toxic damage dealt to the
## other individuals is amplified, from normal to big.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.grant_immunity(ctx.user, [GameEnums.Energy.FLUID])
	for o in ctx.others():
		ctx.set_energy_damage_factor(o, GameEnums.Energy.TOXIC, 1.5)
