## Litmus Test — granop · [limit actions, recover ETH]
## MECHANIC: the last 2 abilities the target used become unusable to it for the rest of the
## encounter; the user and the target each gain X ETH if their origins differ.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t == null:
		return
	ctx.restrict_to(t, ["LOG_FORBID_LAST_TWO_ABILITIES"], true)
	if t.species and ctx.user.species and t.species.spiricosm != ctx.user.species.spiricosm:
		ctx.recover_eth(ctx.user, ctx.dmg(&"small"))
		ctx.recover_eth(t, ctx.dmg(&"small"))
