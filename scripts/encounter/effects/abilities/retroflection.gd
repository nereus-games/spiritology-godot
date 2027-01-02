## Retroflection — forlorn akturlin · Arcane · mini/normal · [change weakness, damage, recover ETH]
## MECHANIC: damages the user — mini on the first use, normal afterwards — refills its ETH, and
## has it pick a weakness out of 3 random ones.
##
## The first use is the user's first of this ability in the encounter, from the history: another
## individual using its own Retroflection does not spend it.
extends "res://scripts/encounter/effects/ability_script.gd"

const AbilityChoices := preload("res://scripts/encounter/effects/ability_choices.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func choices(ctx: EncounterContext) -> Array:
	return AbilityChoices.new_weaknesses(ctx, ctx.user, 3)


func choice_prompt(ctx: EncounterContext) -> String:
	return AbilityChoices.prompt(ctx, "UI_CHOICE_WEAKNESS_THIS_TURN", ctx.user)


func execute(ctx: EncounterContext) -> void:
	var first: bool = ctx.history.times_used(ctx.user, ctx.ability.id) == 0
	ctx.deal_damage(ctx.user, ctx.dmg(&"mini" if first else &"normal"))
	ctx.recover_eth(ctx.user, ctx.user.max_eth)
	var picked: GameEnums.Energy = AbilityChoices.taken(ctx, choices(ctx))
	ctx.change_weakness(ctx.user, EncounterIndividual.THIS_TURN, false, picked)
