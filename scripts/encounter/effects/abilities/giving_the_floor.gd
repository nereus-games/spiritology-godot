## Giving the Floor — korig · Fluid · single use · [force Talk, limit actions]
## MECHANIC: until the user's next turn, everyone can only use Fluid abilities; the targeted
## rival's next action is Talk.
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func targeting() -> Targeting:
	return Targeting.RIVAL


func execute(ctx: EncounterContext) -> void:
	for f in ctx.all_individuals:
		if not f.is_dissolved():
			ctx.restrict_to(
				f,
				[ctx.abilities_of_key(GameEnums.Energy.FLUID)],
				false,
				ActionRules.Lasting.UNTIL_USER_TURN
			)
	var t = ctx.primary()
	if t:
		ctx.force_talk(t)
