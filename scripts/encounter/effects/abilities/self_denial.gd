## Self-Denial — yilir · Variable · [ETH loss, change weakness]
## MECHANIC: the targeted rival loses a little ETH every turn, for as many turns as it had rivals
## when the encounter began; all three of its weaknesses become this ability's energy for the rest
## of the encounter; and it can clear both effects by Meditating. For that same number of turns, the
## ability cannot be used on it again.
##
## The turn the ability is used in is the first of them: the ETH goes at once, then at the start of
## the target's turn in each of the following ones. The bar counts the same turns, whoever used the
## ability on it, and holds even if it Meditated. Meditating ends the drain and gives the rival back
## the weaknesses its position implies, the latter even once the drain has run its course.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func can_target(ctx: EncounterContext, target) -> bool:
	var last := ctx.history.last_round_used_on(target, ctx.ability.id)
	return last == 0 or ctx.history.round_number - last >= _turns(ctx, target)


func is_usable(ctx: EncounterContext) -> bool:
	return ctx.opponents().any(func(f): return can_target(ctx, f))


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t == null:
		return
	if not can_target(ctx, t):
		OneOffs.note_unmet(ctx)
		return
	ctx.drain_eth(t, ctx.dmg(&"small"))
	# All 3 weaknesses become the ability's energy.
	ctx.set_weakness(t, ctx.energy(), EncounterIndividual.FOR_ENCOUNTER)
	OneOffs.recur_each_turn(ctx, t, {"since": ctx.history.round_number, "left": _turns(ctx, t) - 1})


func recur(ctx: EncounterContext) -> void:
	if ctx.targets.is_empty():
		return
	var kept := OneOffs.kept_by(ctx, ctx.targets[0])
	if kept["left"] > 0 and kept["since"] < ctx.history.round_number:
		kept["left"] -= 1
		ctx.drain_eth(ctx.targets[0], ctx.dmg(&"small"))


func on_meditated(ctx: EncounterContext) -> bool:
	ctx.reset_weakness(ctx.targets[0])
	return true


## How many rivals `target` had when the encounter began: at least the user.
func _turns(ctx: EncounterContext, target) -> int:
	return maxi(ctx.history.rivals_at_start(target), 1)
