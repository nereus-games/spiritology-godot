## Cold Wave — draka · Heat · normal · mini (5) · [ETH loss, change weakness, damage]
## MECHANIC: the last rival to have cost the user DEN or ETH, this turn or the previous one, loses
## all its ETH, and takes damage if its weakness is Heat; the user picks its own next-turn weakness
## from Fluid, Heat and its current one.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	var r = ctx.user.last_damager
	if r and not r.is_dissolved() and not r.has_left() and ctx.history.cost_recently(ctx.user, r):
		ctx.drain_eth(r, r.eth)  # all of its ETH
		if ctx.weakness_of(r) == GameEnums.Energy.HEAT:
			ctx.deal_damage(r, ctx.base_damage())
	var choices := [GameEnums.Energy.FLUID, GameEnums.Energy.HEAT, ctx.weakness_of(ctx.user)]
	OneOffs.at_next_turn(ctx, [ctx.user], choices[ctx.rng.randi_range(0, choices.size() - 1)])


## The weakness it picked, whatever position the new turn puts it in.
func next_turn(ctx: EncounterContext, picked) -> void:
	for user in ctx.targets:
		ctx.set_weakness(user, picked)
