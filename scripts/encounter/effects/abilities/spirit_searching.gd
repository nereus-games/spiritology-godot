## Spirit Searching — sopiark · single use · [limit actions]
## MECHANIC: the targeted rival can only use Talk, Examine and Meditate for the rest of the
## encounter — among the actions otherwise available to it.
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.restrict_to(
			t,
			[
				"UI_ENCOUNTER_ACTION_TALK",
				"UI_ENCOUNTER_ACTION_EXAMINE",
				"UI_ENCOUNTER_ACTION_MEDITATE"
			],
			false,
			ActionRules.Lasting.ENCOUNTER
		)
