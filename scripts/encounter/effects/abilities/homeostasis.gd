## Homeostasis — lulupéa · Crystal · [change next TO, recover ETH]
## MECHANIC: the user keeps its place in the turn order next turn, and gains X ETH every time an
## ability damages it, until its next turn.
##
## The place is held for the order of the next turn, whatever asks to change it during this one,
## before or after (`encounter_timeline.gd`). Those who do move, move around it.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	if ctx.timeline:
		ctx.timeline.hold_place(ctx.user)
	ctx.note(String(TranslationServer.translate("LOG_PLACE_HELD")) % ctx.user.display_name())
	ctx.watch_reactions()


func react(ctx: EncounterContext, event) -> void:
	if event.hurt(ctx.user):
		ctx.recover_eth(ctx.user, ctx.dmg(&"small"))
