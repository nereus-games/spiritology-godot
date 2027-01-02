## Barrier — razél · Crystal · medium · [damage reduction/immunity, recover ETH]
## MECHANIC: an allied target — the user or its teammate — recovers X ETH; the next Fluid, Toxic
## or Crystal damage that hits it is halved.
##
## One hit, of whichever of the three comes first. The doc gives no time limit, so it waits for that
## hit as every "next damage" does ([member EncounterIndividual.next_damage_factor]).
extends "res://scripts/encounter/effects/ability_script.gd"

const DamageRules := preload("res://scripts/encounter/effects/damage_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.TEAM


func execute(ctx: EncounterContext) -> void:
	var t = ctx.chosen_or(ctx.user)  # itself by default; the target is on its own side
	ctx.recover_eth(t, ctx.dmg(&"normal"))
	DamageRules.scale_next_hit_of(
		ctx, t, [GameEnums.Energy.FLUID, GameEnums.Energy.TOXIC, GameEnums.Energy.CRYSTAL], 0.5
	)
