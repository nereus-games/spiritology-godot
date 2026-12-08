## Litmus Test — granop · [limit actions, recover ETH]
## MECHANIC: the last 2 abilities the target used become unusable to it for the rest of the
## encounter; the user and the target each gain X ETH if their origins differ.
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t == null:
		return
	var last_two := ctx.history.last_abilities(t, 2)
	if last_two.is_empty():
		var line := String(TranslationServer.translate("LOG_NO_ABILITY_TO_FORBID"))
		ctx.note(line % t.display_name())
	else:
		ctx.restrict_abilities(t, last_two, true, ActionRules.Lasting.ENCOUNTER)
	if t.species and ctx.user.species and t.species.spiricosm != ctx.user.species.spiricosm:
		ctx.recover_eth(ctx.user, ctx.dmg(&"small"))
		ctx.recover_eth(t, ctx.dmg(&"small"))
