## Tiresome Listing — érzélak · Toxic · normal · small (7) · [damage]
## MECHANIC: the target takes damage for every X abilities recorded in the encyclopaedia; the user
## has a 1-in-3 chance of taking half of it.
##
## Recorded are the abilities its pages have revealed, the Forlorn ones included
## ([method EncyclopaediaModel.recorded_abilities]), and X is
## [member BalanceData.listing_abilities_per_hit]. It hits once at least, as the doc's "every X"
## would make it useless to a duo whose own pages reveal none. A rival recites the same
## encyclopaedia, the only one there is.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var hits := maxi(_recorded(ctx) / BalanceData.current().listing_abilities_per_hit, 1)
	var t = ctx.primary()
	if t:
		ctx.deal_damage(t, ctx.base_damage() * hits)
	if ctx.rng.randf() < 1.0 / 3.0:
		ctx.deal_damage(ctx.user, ctx.base_damage() * hits / 2)


## Without an encyclopaedia to ask, a complete page counts for the two abilities it reveals.
func _recorded(ctx: EncounterContext) -> int:
	if ctx.recorded_abilities.is_valid():
		return int(ctx.recorded_abilities.call())
	return ctx.completed_species.size() * 2
