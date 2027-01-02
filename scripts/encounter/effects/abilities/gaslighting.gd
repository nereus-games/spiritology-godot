## Gaslighting — zuk · Toxic · normal (10) · [change weakness, damage]
## MECHANIC: the user picks one teammate and one rival, whose weakness is hidden from the rivals
## and changed at random, both for this turn. Then a targeted rival takes damage once per
## individual whose weakness it cannot see, or missing from the encyclopaedia.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var mate = ctx.random_of(ctx.allies())
	var foe = ctx.random_opponent()
	for x in [mate, foe]:
		if x:
			ctx.hide_weakness(x, EncounterIndividual.THIS_TURN)
			ctx.change_weakness(x)
	var t = ctx.primary()
	if t:
		var unseen := func(f) -> bool:
			return ctx.sight.hides_weakness(t.is_player, f, ctx.weakness_of(f))
		var hidden := 0
		for f in ctx.all_individuals:
			if not f.is_dissolved() and unseen.call(f):
				hidden += 1
		ctx.deal_damage(t, ctx.base_damage() * maxi(hidden, 1))
