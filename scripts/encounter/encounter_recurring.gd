## The recurring effects of abilities: they act at the start of each of their bearer's turns, and
## some are shaken off by Meditating. Static functions on the [EncounterManager] handed in, kept
## out of its file for size.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


## The recurring effects on `individual` act, at the start of its turn. Announced the way a
## reaction is, under the bearer's name.
static func run(m, individual: EncounterIndividual) -> void:
	if individual.is_dissolved() or individual.recurring.is_empty():
		return
	var noted: Array = []
	for entry in individual.recurring.values():
		var applied: AbilityData = entry[0]
		var source := instance_from_id(entry[1]) as EncounterIndividual
		var ctx: EncounterContext = m._make_context(
			source if source != null else individual, applied, [individual]
		)
		ctx.in_reaction = true
		EffectCatalog.script_for(applied).recur(ctx)
		if not ctx.log_lines.is_empty():
			noted.append([individual, applied, ctx.log_lines])
	m._announce_reactions(noted)


## Meditating: the recurring effects on `individual` that can be shaken off end. Returns the lines
## to add to the turn.
static func shake_off(m, individual: EncounterIndividual) -> Array:
	var lines: Array = []
	for aid in individual.recurring.keys():
		var applied: AbilityData = individual.recurring[aid][0]
		var ctx: EncounterContext = m._make_context(individual, applied, [individual])
		if not EffectCatalog.script_for(applied).on_meditated(ctx):
			continue
		individual.recurring.erase(aid)
		lines.append(
			(
				m._tr("LOG_RECURRING_SHAKEN_OFF")
				% [individual.display_name(), m._tr(applied.name_key())]
			)
		)
		lines.append_array(ctx.log_lines)
	return lines
