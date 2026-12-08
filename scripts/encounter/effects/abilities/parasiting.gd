## Parasiting — kurkab · Toxic · a lot · mini (5) · [damage, limit actions]
## MECHANIC: the targeted rival takes damage and is left with only a quarter of its abilities
## for the rest of the encounter — rounded up, drawn at random, and not cumulative.
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.deal_damage(t, ctx.base_damage())
		# A quarter, rounded up, drawn from what it has now; a second Parasiting draws again in
		# place of the first rather than quartering the quarter.
		var pool := ctx.encounter_ability_ids(t)
		var kept: Array = []
		for _i in ceili(pool.size() / 4.0):
			var pick = ctx.random_of(pool)
			kept.append(pick)
			pool.erase(pick)
		ctx.restrict_abilities(t, kept, false, ActionRules.Lasting.ENCOUNTER, "parasiting")
