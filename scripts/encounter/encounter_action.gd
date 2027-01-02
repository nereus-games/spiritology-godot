## What an individual chose to do this turn.
##
## The shared vocabulary between the agents that DECIDE ([EncounterAgent]) and the manager
## that APPLIES. The list comes from the design doc, Game Design / Encounters: "Talk,
## Examine, Use Ability (Challenge), Use / Give Object, Meditate".
##
## [constant Kind.PASS] is the doc's "…" action: offered only when nothing else is, and it
## passes the turn WITHOUT giving up your place in the order.
##
## [constant Kind.FLEE] is a menu action but never offered by default — the doc calls it a
## "special action from Abilities + Talents". Two separate routes reach it:
##   - a talent ADDS it, on its own terms: `run_away_2` (zuk) offers it permanently in
##     place of Talk and always succeeds; `slick_merchant` (fopin) offers it only on the
##     first turn or below 10 % DEN, for 10 ETH, and behind a QTE that can fail;
##   - an ability RUNS it directly, bypassing the menu — [method EncounterContext.flee],
##     called by `ghosting` and `opening_up_closing`.
## Either way, only one individual leaves: its side carries on without it.
extends RefCounted

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")

## [constant Kind.STEAL], like FLEE, is added to the menu by a talent — `steal` (granop)
## offers it in place of Talk. It takes an object from the target, at the risk of summoning
## a member of the Coal Vetch, which can make it fail (see `encounter_objects.gd`).
enum Kind { ABILITY, TALK, EXAMINE, MEDITATE, USE_OBJECT, FLEE, STEAL, PASS }

var kind: Kind = Kind.ABILITY
var ability: AbilityData = null  ## Kind.ABILITY only
var targets: Array = []  ## The EncounterIndividuals it is aimed at
## The object used or given (USE_OBJECT), or picked to be destroyed (an ability that asks for one,
## see [method AbilityScript.picks_object]).
var object_id: StringName = &""
## What the user chose besides its targets, for an ability that asks (see
## [method AbilityScript.choices]); null when it was not asked.
var choice = null


static func use_ability(p_ability: AbilityData, p_targets: Array) -> EncounterAction:
	var a := EncounterAction.new()
	a.kind = Kind.ABILITY
	a.ability = p_ability
	a.targets = p_targets
	return a


static func of_kind(p_kind: Kind, p_targets: Array = []) -> EncounterAction:
	var a := EncounterAction.new()
	a.kind = p_kind
	a.targets = p_targets
	return a


## A short label for debugging. Text meant for the player goes through translation keys,
## never through here.
func label() -> String:
	if kind == Kind.ABILITY:
		return String(ability.id) if ability else "?"
	return String(Kind.keys()[kind]).to_lower()
