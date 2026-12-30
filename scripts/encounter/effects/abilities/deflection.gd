## Deflection — kalilk · Random · medium · [change weakness, damage reduction/increase]
## MECHANIC: requires that the user has not used any action twice in this encounter. The target's
## weakness becomes this ability's energy until its next turn, and weakness-matching damage is
## doubled for everyone this turn.
##
## What is doubled is the damage whose energy matches the weakness the victim exposes at the moment
## it is hit, the target's new one included.
##
## "Has not used any action twice" covers the whole encounter, and "using an ability" is ONE action
## whichever the ability (`EncounterHistory.repeated_any_action`; passing is no action). So a second
## Talk, or a second ability of any kind, Deflection included, bars it for the rest of the
## encounter. Like Moral Elevation, it is greyed out in the menu and left alone by the automatic
## agent while the condition fails, and does nothing if used regardless.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")

## "Doubled", from the doc.
const FACTOR := 2.0


func targeting() -> Targeting:
	return Targeting.RIVAL


func is_usable(ctx: EncounterContext) -> bool:
	return not ctx.history.repeated_any_action(ctx.user)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		ctx.note(String(TranslationServer.translate("LOG_CONDITION_UNMET")))
		return
	var t = ctx.primary()
	if t:
		ctx.set_weakness(t, ctx.energy(), EncounterIndividual.UNTIL_NEXT_TURN, t)
	OneOffs.amplify_weakness_damage(ctx, FACTOR)
