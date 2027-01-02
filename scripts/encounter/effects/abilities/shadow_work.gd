## Shadow Work — spodra · Arcane · a lot · single use · [examine bonus, recover ETH]
## MECHANIC: not on turn 1. The user gets info on every species in the encounter, and gains X ETH
## if its weakness is Arcane or hidden from the rivals.
##
## "Info on every species" is one Examine per species present, not per individual: two rivals of
## one species give its page the info once. Each carries `EXAMINE_BONUS_POINTS` of info bonus
## (`examine_yield.gd`): a single-use ability that costs "a lot" earns more than a plain Examine.
## Dissolved individuals are not examined, and only a player character's Examine of a rival earns
## IFP, so the user's own and its teammate's species earn none.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")
const ExamineYield := preload("res://scripts/encounter/effects/examine_yield.gd")

## Placeholder: the doc gives no figure.
const EXAMINE_BONUS_POINTS := 2


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return OneOffs.past_first_turn(ctx)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	var seen: Dictionary = {}
	for f in ctx.all_individuals:
		if f.is_dissolved() or seen.has(f.species_id()):
			continue
		seen[f.species_id()] = true
		ExamineYield.examine(ctx, f, EXAMINE_BONUS_POINTS)
	var weakness := ctx.weakness_of(ctx.user)
	var unseen := ctx.sight.hides_weakness(not ctx.user.is_player, ctx.user, weakness)
	if weakness == GameEnums.Energy.ARCANE or unseen:
		ctx.recover_eth(ctx.user, ctx.dmg(&"normal"))
