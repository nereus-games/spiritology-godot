## Troublesome Secret — basipik · mini (5) · [ETH loss, limit actions]
## MECHANIC: the targeted rival loses X ETH and can no longer use Examine or any Object for the
## rest of the encounter, or until it Meditates.
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.drain_eth(t, ctx.dmg(&"small"))
		ctx.restrict_to(
			t,
			["UI_ENCOUNTER_ACTION_EXAMINE", "UI_ENCOUNTER_ACTION_OBJECT"],
			true,
			ActionRules.Lasting.UNTIL_MEDITATE
		)
