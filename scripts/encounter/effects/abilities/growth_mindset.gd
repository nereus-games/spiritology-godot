## Growth Mindset — kurkab · Random · single use · [immunity, recover DEN, recover ETH]
## MECHANIC: requires the user to have lost DEN or ETH to another individual, this turn or the
## last; what it did to itself does not count. It regains X DEN per other individual; if it is out
## of ETH, it refills; and it cannot lose DEN until its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return ctx.history.cost_recently(ctx.user)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	ctx.recover_den(ctx.user, ctx.dmg(&"small") * ctx.others().size())
	if ctx.user.eth == 0:
		ctx.recover_eth(ctx.user, ctx.user.max_eth)
	ctx.lock_den(ctx.user)
