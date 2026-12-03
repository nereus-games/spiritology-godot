## What calls a member of the Coal Vetch into an encounter. The state stays on the
## [EncounterManager] handed in ([member EncounterManager.coal_vetch_present] and its own dice).
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


## Counts an Examine of `target` by `individual`, if it counts: a player character's Examine of
## a rival, whether it is the action or an ability's. Returns whether it did.
static func count_examine(m, individual: EncounterIndividual, target: EncounterIndividual) -> bool:
	if not individual.is_player or not m.all_rivals.has(target):
		return false
	m._examine_counts[target] = int(m._examine_counts.get(target, 0)) + 1
	return true


## Whether the Examine just counted of `target` calls an agent: none is there yet, it has now been
## examined [member BalanceData.coal_vetch_examine_threshold] times or more, and the roll against
## [member BalanceData.coal_vetch_examine_chance] succeeds. The roll is made on every Examine
## from the threshold on, until an agent comes.
static func may_appear(m, target: EncounterIndividual) -> bool:
	if m.coal_vetch_present:
		return false
	var balance := BalanceData.current()
	if int(m._examine_counts.get(target, 0)) < balance.coal_vetch_examine_threshold:
		return false
	return m._vetch_rng.randf() < balance.coal_vetch_examine_chance


## An agent comes. Returns the log line saying so.
static func appears(m, cause: StringName) -> String:
	m.coal_vetch_present = true
	m.agent_appeared.emit(cause)
	return m._tr("LOG_VETCH_APPEARS")
