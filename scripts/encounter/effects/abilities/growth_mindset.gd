## Growth Mindset — kurkab · Random · single use · [immunity, recover DEN, recover ETH]
## MECHANIC: requires the user to have lost DEN or ETH recently. It regains X DEN per other
## individual; if it is out of ETH, it refills; and it cannot lose DEN until its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	if ctx.user.last_damager == null:
		return  # it has lost nothing: the condition is not met
	ctx.recover_den(ctx.user, ctx.dmg(&"small") * ctx.others().size())
	if ctx.user.eth == 0:
		ctx.recover_eth(ctx.user, ctx.user.max_eth)
	ctx.lock_den(ctx.user)
