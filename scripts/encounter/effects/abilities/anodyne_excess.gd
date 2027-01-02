## Anodyne Excess — vérnal · Variable · single use · [change weakness]
## MECHANIC: every turn, the other individuals have a high chance of taking this ability's
## energy as their weakness, and the rivals' ETH/DEN readouts go invisible (a UI effect). Both
## last until the end of the encounter, or until the user Meditates.
##
## "Each turn": drawn when the ability is used, then as every turn begins. The weakness an
## individual is given lasts for the turn it was drawn in, since the next turn draws again. The
## user's Meditate stops the draws and takes back the weaknesses of the current one.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")
const WEAKNESS_CHANCE := 0.7


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.request_ui(&"hide_rival_stats", {"until": "encounter_end", "cancel_on": "meditate"})
	if not ctx.user.recurring.has(ctx.ability.id):
		OneOffs.recur_each_turn(ctx, ctx.user)
		OneOffs.at_next_turn(ctx)
	_draw(ctx)


func next_turn(ctx: EncounterContext, _kept) -> void:
	if ctx.user.recurring.has(ctx.ability.id):
		_draw(ctx)
		OneOffs.at_next_turn(ctx)


func on_meditated(ctx: EncounterContext) -> bool:
	var drawn := OneOffs.kept_by(ctx, ctx.user)
	for o in ctx.others():
		# One whose weakness something else has changed since keeps it.
		if drawn["who"].has(o.get_instance_id()) and ctx.weakness_of(o) == drawn["energy"]:
			ctx.reset_weakness(o)
	return true


func _draw(ctx: EncounterContext) -> void:
	var who: Array = []
	for o in ctx.others():
		if ctx.rng.randf() < WEAKNESS_CHANCE:
			ctx.set_weakness(o, ctx.energy())
			who.append(o.get_instance_id())
	OneOffs.kept_by(ctx, ctx.user).merge({"who": who, "energy": ctx.energy()}, true)
