## Numbing Secret — mastél · mini (5) · [damage, limit actions]
## MECHANIC: the targeted rival takes damage and can no longer use Talk or any Heat ability for
## the rest of the encounter, or until it Meditates.
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t:
		ctx.deal_damage(t, ctx.base_damage())
		ctx.restrict_to(
			t,
			["UI_ENCOUNTER_ACTION_TALK", ctx.abilities_of_key(GameEnums.Energy.HEAT)],
			true,
			ActionRules.Lasting.UNTIL_MEDITATE
		)
