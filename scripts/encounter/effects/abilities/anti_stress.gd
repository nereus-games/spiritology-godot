## Anti-Stress — skorpis · Variable · [change weakness, recover DEN]
## MECHANIC: destroys an object from the inventory, picked by the user, then acts according to its
## energy, which is the user's current weakness:
##  - Heat, Toxic: the user gains DEN, the amount based on the object's value;
##  - Fluid, Arcane: the player characters have no weakness this turn;
##  - Crystal: the user runs away, with no QTE.
##
## The object is paid as for Altruism: out of the inventory for a player character, one it carries
## for a rival; with nothing to destroy the ability is not usable, and does nothing if forced. No
## object has a value in the doc yet: until then each is worth its own healing, or `object_heal_den`
## ([method ObjectData.heal_amount]). A user with no weakness plays the round's energy, as with
## every Variable ability ([method EncounterManager.ability_energy]).
##
## "The player characters" is taken to the letter, a rival's use included. On Crystal a rival cannot
## use it: rivals do not leave by an ability, see [method AbilityScript.takes_user_away].
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func picks_object() -> bool:
	return true


func is_usable(ctx: EncounterContext) -> bool:
	if not ctx.user.is_player and ctx.energy() == GameEnums.Energy.CRYSTAL:
		return false
	return ctx.destroy_object(true) != &""


func execute(ctx: EncounterContext) -> void:
	var energy := ctx.energy()
	var spent := ctx.destroy_object()
	if spent == &"":
		ctx.note(TranslationServer.translate("LOG_ALTRUISM_NO_OBJECT"))
		return
	var key := "OBJECT_%s_NAME" % GameEnums.key_token(spent)
	ctx.note(
		TranslationServer.translate("LOG_ALTRUISM_DESTROYS") % TranslationServer.translate(key)
	)
	match energy:
		GameEnums.Energy.HEAT, GameEnums.Energy.TOXIC:
			ctx.recover_den(ctx.user, _worth(spent))
		GameEnums.Energy.FLUID, GameEnums.Energy.ARCANE:
			for f in ctx.all_individuals:
				if f.is_player:
					ctx.remove_weakness(f)
		GameEnums.Energy.CRYSTAL:
			ctx.flee(ctx.user)


## The DEN the object is worth.
func _worth(id: StringName) -> int:
	return (load("res://data/objects/%s.tres" % id) as ObjectData).heal_amount()
