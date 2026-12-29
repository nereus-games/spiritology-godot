## Strict Audit — fonéchal · Arcane · [damage]
## MECHANIC: one rival takes damage once per Gloom native. If that devitalises it, the user cannot
## use this ability on its next turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var n := ctx.count_natives(GameEnums.Spiricosm.GLOOM)
	var t = ctx.primary()
	if t and n > 0:
		ctx.deal_damage(t, ctx.base_damage() * n)
		if t.is_dissolved():
			ctx.restrict_abilities(ctx.user, [ctx.ability.id], true, ActionRules.Lasting.NEXT_TURN)
