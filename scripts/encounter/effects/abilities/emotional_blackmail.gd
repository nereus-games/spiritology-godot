## Emotional Blackmail — draka · Toxic · small (7) · [change weakness, damage, limit actions]
## MECHANIC: the user forces an action on the targeted rival, Talk or Give an object; if it
## refuses, it takes damage and no rival can see the user's or its teammates' weakness any more,
## which is also changed at random. Of the accept/refuse branch, only the refusal is
## implemented: the action picked is asked for, and refused.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func choices(_ctx: EncounterContext) -> Array:
	return [
		AbilityChoices.option(&"talk", AbilityChoices.tr_key("UI_CHOICE_ASK_TALK")),
		AbilityChoices.option(&"give", AbilityChoices.tr_key("UI_CHOICE_ASK_OBJECT")),
	]


func choice_prompt(ctx: EncounterContext) -> String:
	return AbilityChoices.prompt(ctx, "UI_CHOICE_DEMAND", ctx.chosen_or(ctx.user))


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		var asked = AbilityChoices.taken(ctx, choices(ctx))
		var line := "LOG_REFUSES_TO_TALK" if asked == &"talk" else "LOG_REFUSES_TO_GIVE"
		ctx.note(AbilityChoices.tr_key(line) % t.display_name())
		ctx.deal_damage(t, ctx.base_damage())  # what happens when it refuses
	for m in ctx.team():
		ctx.hide_weakness(m, EncounterIndividual.THIS_TURN)  # as long as the change
		ctx.change_weakness(m)
