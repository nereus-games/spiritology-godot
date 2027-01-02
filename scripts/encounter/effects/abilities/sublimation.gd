## Sublimation — forlorn jézal · Variable · [change next TO]
## MECHANIC: pick your position next turn — first, second, or after all the allies (right after
## the last of them). Rivals and the automatic agent go to the front.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func choices(ctx: EncounterContext) -> Array:
	var out := [
		AbilityChoices.option(&"first", AbilityChoices.tr_key("UI_CHOICE_GO_FIRST")),
		AbilityChoices.option(&"second", AbilityChoices.tr_key("UI_CHOICE_GO_SECOND")),
	]
	if not ctx.allies().is_empty():
		out.append(
			AbilityChoices.option(
				&"after_allies", AbilityChoices.tr_key("UI_CHOICE_GO_AFTER_ALLIES")
			)
		)
	return out


func choice_prompt(ctx: EncounterContext) -> String:
	return AbilityChoices.prompt(ctx, "UI_CHOICE_PLACE", ctx.user)


func execute(ctx: EncounterContext) -> void:
	match AbilityChoices.taken(ctx, choices(ctx), &"first"):
		&"second":
			OneOffs.move_to_second(ctx)
		&"after_allies":
			OneOffs.move_after_allies(ctx)
		_:
			ctx.move_to_first(ctx.user)
