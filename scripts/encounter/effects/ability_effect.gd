## Base class of one scriptable effect brick.
##
## Each effect tag in the design doc — "damage", "change weakness", "recover ETH" — has a
## subclass here. [EffectCatalog] turns an ability's `tags` into a list of these, in a
## fixed order, as the FALLBACK for abilities whose own mechanic is not written yet.
##
## Effects never mutate anything directly: everything goes through [EncounterContext],
## which is where the damage rules and the logging live.
extends RefCounted

const _EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


## The tag this brick answers to.
func tag() -> StringName:
	return &""


## Override this.
func execute(_ctx: _EncounterContext) -> void:
	pass
