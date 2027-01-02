## Dark Caroussel — yadol · Arcane · [change weakness, limit actions]
## MECHANIC: two targets swap their current weakness; a random teammate can only use Examine or
## Arcane abilities this turn (the mirror of Dark Gambit).
## The player picks both, the user being a possible target as any; for a rival they are random.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func picks() -> Array:
	return [Targeting.ANYONE, Targeting.ANYONE]


func distinct_picks() -> bool:
	return true


func pick_prompt(pick: int) -> String:
	return "UI_PICK_TRADE_WITH" if pick > 0 else "UI_PICK_TRADE"


func is_usable(ctx: EncounterContext) -> bool:
	return OneOffs.is_first_of_team(ctx)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		ctx.note(String(TranslationServer.translate("LOG_CONDITION_UNMET")))
		return
	var pair := AbilityChoices.pair(ctx)
	if pair.size() == 2:
		ctx.swap_weakness(pair[0], pair[1])
	var mate = ctx.random_of(ctx.allies())
	if mate:
		ctx.restrict_to(
			mate,
			["UI_ENCOUNTER_ACTION_EXAMINE", ctx.abilities_of_key(GameEnums.Energy.ARCANE)],
			false,
			ActionRules.Lasting.THIS_TURN
		)
