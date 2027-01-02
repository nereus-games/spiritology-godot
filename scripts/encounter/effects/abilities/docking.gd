## Docking — draka · Fluid · medium · normal/small · [change weakness, damage]
## MECHANIC: targets a rival immediately before or after the user in the turn order, and is
## not usable without one. Normal damage if they share a weakness, small otherwise; the target's
## weakness becomes the user's; then small damage again, so twice in all.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func can_target(ctx: EncounterContext, target) -> bool:
	return _neighbours(ctx).has(target)


func is_usable(ctx: EncounterContext) -> bool:
	return not _neighbours(ctx).is_empty()


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	var t = ctx.chosen_or(null)
	if not can_target(ctx, t):
		t = _neighbours(ctx)[0]
	var shares := ctx.weakness_of(t) == ctx.weakness_of(ctx.user)
	ctx.deal_damage(t, ctx.dmg(&"normal") if shares else ctx.dmg(&"small"))
	ctx.set_weakness(t, ctx.weakness_of(ctx.user))
	ctx.deal_damage(t, ctx.dmg(&"small"))


## The rivals just before and just after the user in this turn's order, in that order.
func _neighbours(ctx: EncounterContext) -> Array:
	var out: Array = []
	var order: Array = ctx.timeline.order if ctx.timeline else ctx.all_individuals
	var i := order.find(ctx.user)
	for j in [i - 1, i + 1]:
		if (
			j >= 0
			and j < order.size()
			and order[j].is_player != ctx.user.is_player
			and not order[j].is_dissolved()
		):
			out.append(order[j])
	return out
