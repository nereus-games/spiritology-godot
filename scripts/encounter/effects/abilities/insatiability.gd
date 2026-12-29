## Insatiability — kalilk · Fluid · [damage, recover DEN]
## MECHANIC: the user takes at least a small tier of DEN from every other individual, more when
## damage modifiers apply — a struck weakness, a shared Spiricosm... — then loses all its ETH. It
## gains what the others were actually dealt, modifiers included.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	for o in ctx.others():
		ctx.deal_damage(o, ctx.dmg(&"small"))
	ctx.recover_den(ctx.user, ctx.damage_dealt)
	ctx.drain_eth(ctx.user, ctx.user.eth)
