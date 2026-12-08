## Altruism — érdouss · Fluid · mini · [recover DEN]
## MECHANIC: destroys an object from the inventory, picked by the user, then the target gains
## X DEN. A player character pays from the session's inventory, through the narrow handle the
## encounter is given ([member EncounterManager.inventory_view]), with the object picked in the menu
## ([member EncounterContext.chosen_object]); a rival, with one it carries.
## With nothing to destroy the ability is not usable, and does nothing if forced.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.TEAM


func picks_object() -> bool:
	return true


func is_usable(ctx: EncounterContext) -> bool:
	return ctx.destroy_object(true) != &""


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t == null:
		t = ctx.user
	var spent := ctx.destroy_object()
	if spent == &"":
		ctx.note(TranslationServer.translate("LOG_ALTRUISM_NO_OBJECT"))
		return
	var key := "OBJECT_%s_NAME" % GameEnums.key_token(spent)
	ctx.note(
		TranslationServer.translate("LOG_ALTRUISM_DESTROYS") % TranslationServer.translate(key)
	)
	ctx.recover_den(t, ctx.dmg(&"normal"))
