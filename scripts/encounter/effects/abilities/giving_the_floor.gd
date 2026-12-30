## Giving the Floor — korig · Fluid · single use · [force Talk, limit actions]
## MECHANIC: until the user's next turn, everyone can only use Fluid abilities; the targeted
## rival's next action is Talk, and from next turn to the end of the encounter it is likelier to
## Talk by the balance step (the doc gives no figure).
extends "res://scripts/encounter/effects/ability_script.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const ActionWeights := preload("res://scripts/encounter/effects/action_weights.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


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
		OneOffs.at_next_turn(ctx, [t])


func next_turn(ctx: EncounterContext, _kept) -> void:
	for t in ctx.targets:
		ActionWeights.weigh_from_now_on(ctx, t, [EncounterAction.Kind.TALK])
