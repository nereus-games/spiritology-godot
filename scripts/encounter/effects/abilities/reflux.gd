## Reflux — sadakbia · Fluid · medium · [damage reduction/immunity]
## MECHANIC: until the user's next turn, damage it takes is halved and the other half is sent
## back to the attacker; teammates of the same Spiricosm get this too, until
## their own next turn.
##
## Both halves are rounded down, and one of zero is not sent back: the halving is done along with
## the sending, in [method EncounterContext.deal_damage].
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.grant_reflect(ctx.user)
	for a in ctx.allies():
		if a.species and ctx.user.species and a.species.spiricosm == ctx.user.species.spiricosm:
			ctx.grant_reflect(a, a)
