## Denial-Driven Fantasy — yilir · Arcane · mini · [recover ETH]
## MECHANIC: requires the user to have a weakness. It recovers X ETH per individual whose
## weakness differs, is absent, or is hidden; the turn order readout is hidden (a UI effect).
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return ctx.weakness_of(ctx.user) != GameEnums.Energy.NONE


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		OneOffs.note_unmet(ctx)
		return
	var uw := ctx.weakness_of(ctx.user)
	# An explicit loop rather than a filter() with a multi-line lambda: gdformat breaks the latter
	# when it is chained (.others().filter(...).size()), and the result no longer compiles. Same
	# meaning, and easier to read.
	var count := 0
	for f in ctx.others():
		var w := ctx.weakness_of(f)
		var unseen := ctx.sight.hides_weakness(ctx.user.is_player, f, w)
		if w != uw or w == GameEnums.Energy.NONE or unseen:
			count += 1
	ctx.recover_eth(ctx.user, ctx.dmg(&"small") * count)
	ctx.request_ui(&"hide_turn_order_bar", {})
