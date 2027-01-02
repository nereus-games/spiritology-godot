## Self-Disclosure — vilgane · [recover ETH]
## MECHANIC: a pool of ETH, proportional to how many abilities the user has used during the
## encounter, is shared equally between all individuals. Not usable once the user has used any one
## ability twice, this one included.
##
## The abilities used are counted in the encounter history, this one included. The pool is one
## "small" tier of ETH per ability used — a placeholder, the doc gives no figure — and each living
## individual, the user among them, gets an equal share of it, rounded down.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return not ctx.history.repeated_an_ability(ctx.user)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	var living: Array = []
	for f in ctx.all_individuals:
		if not f.is_dissolved():
			living.append(f)
	if living.is_empty():
		return
	var pool: int = ctx.dmg(&"small") * (ctx.history.abilities_used(ctx.user) + 1)
	var share := floori(float(pool) / living.size())
	for f in living:
		ctx.recover_eth(f, share)
