## Commendation — lulupéa · [damage reduction/increase, recover ETH]
## MECHANIC: a target other than the user gains a lot of ETH, but every Arcane or Crystal hit it
## takes until its next turn has a 50% chance of being doubled, drawn for each hit.
extends "res://scripts/encounter/effects/ability_script.gd"

const DamageRules := preload("res://scripts/encounter/effects/damage_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.OTHER


func execute(ctx: EncounterContext) -> void:
	var t = ctx.chosen_or(ctx.random_of(ctx.others()))
	if t == null:
		return
	ctx.recover_eth(t, ctx.dmg(&"normal"))
	DamageRules.may_double(ctx, t, [GameEnums.Energy.ARCANE, GameEnums.Energy.CRYSTAL], 0.5)
