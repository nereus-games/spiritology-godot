## Keep the Distance — fonéchal · Crystal · normal · [change next TO, limit actions]
## MECHANIC: the user picks its own and the target's position next turn, one first and the other
## last. The target can only use Meditate next turn. Rivals and the automatic agent go first.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func choices(ctx: EncounterContext) -> Array:
	var t = ctx.chosen_or(null)
	if t == null:
		return []
	var text := AbilityChoices.tr_key("UI_CHOICE_FIRST_AND_LAST")
	var names := [ctx.user.display_name(), t.display_name()]
	return [
		AbilityChoices.option(&"user_first", text % names),
		AbilityChoices.option(&"target_first", text % [names[1], names[0]]),
	]


func choice_prompt(ctx: EncounterContext) -> String:
	return AbilityChoices.prompt(ctx, "UI_CHOICE_PLACE", ctx.user)


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t and AbilityChoices.taken(ctx, choices(ctx), &"user_first") == &"target_first":
		ctx.move_to_first(t)
		ctx.move_to_last(ctx.user)
	else:
		ctx.move_to_first(ctx.user)
		if t:
			ctx.move_to_last(t)
	if t:
		ctx.restrict_to(t, ["UI_ENCOUNTER_ACTION_MEDITATE"])
