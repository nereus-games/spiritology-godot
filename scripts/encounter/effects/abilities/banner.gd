## Banner — zuk · Fluid · medium · [change weakness, damage reduction/immunity]
## MECHANIC: the teammate's weakness becomes the user's; Heat and Crystal damage taken by the
## team is halved until the end of the turn.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const OneOffs := preload("res://scripts/encounter/effects/one_off_rules.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func is_usable(ctx: EncounterContext) -> bool:
	return OneOffs.is_first_of_team(ctx)


func execute(ctx: EncounterContext) -> void:
	if not is_usable(ctx):
		ctx.note(String(TranslationServer.translate("LOG_CONDITION_UNMET")))
		return
	var w := ctx.weakness_of(ctx.user)
	for a in ctx.allies():
		ctx.set_weakness(a, w)
	for m in ctx.team():
		ctx.set_energy_damage_factor(m, GameEnums.Energy.HEAT, 0.5, EncounterIndividual.THIS_TURN)
		ctx.set_energy_damage_factor(
			m, GameEnums.Energy.CRYSTAL, 0.5, EncounterIndividual.THIS_TURN
		)
