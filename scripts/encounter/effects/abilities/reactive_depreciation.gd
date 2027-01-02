## Reactive Depreciation — fonéchal · normal · [ETH loss, limit actions]
## MECHANIC: requires a turn to have passed and the user to have already acted. The last rival
## that, this turn or the one before, took another kind of action than the user's last one, or used
## an ability of another energy, loses X ETH; if it is then out of ETH it loses an action next turn.
## Passing is no action. When no rival still there did, nothing happens.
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
	var t := ctx.history.last_to_differ(ctx.user, ctx.opponents())
	if t == null:
		ctx.note(ctx._tr("LOG_HISTORY_NOBODY_DIFFERED"))
		return
	ctx.drain_eth(t, ctx.dmg(&"small"))
	if t.eth == 0:
		ctx.limit_actions(t, 1)
