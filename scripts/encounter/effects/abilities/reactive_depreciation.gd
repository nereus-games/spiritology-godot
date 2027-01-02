## Reactive Depreciation — fonéchal · normal · [ETH loss, limit actions]
## MECHANIC: requires a turn to have passed and the user to have already acted. The last rival
## that used an action or energy different from the user's loses X ETH, and if it is then out of
## ETH it loses an action next turn. Picking that rival from history is approximated by a random
## one. Passing is no action.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return OneOffs.past_first_turn(ctx) and ctx.history.has_acted(ctx.user)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	var t = ctx.random_opponent()
	if t == null:
		return
	ctx.drain_eth(t, ctx.dmg(&"small"))
	if t.eth == 0:
		ctx.limit_actions(t, 1)
