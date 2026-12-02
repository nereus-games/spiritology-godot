## How a Coal Vetch agent comes into an encounter: repeated Examines, or a Steal. The state stays
## on [EncounterManager], which this was split from.
##
## No `class_name`: reached by preload.
extends RefCounted


## Steal, from granop's talent: "takes an object from the target, but has a risk of a
## member of The Coal Vetch appearing; if present, Steal has a 50 % chance of failing".
##
## The Coal Vetch half is built: the risk is [member BalanceData.coal_vetch_steal_appear_chance],
## rolled when no agent is there yet, and the failure [member
## BalanceData.coal_vetch_steal_fail_chance]. The taking half is a stub, because stealing supposes
## rivals CARRY objects and nothing says which; a Steal that does not fail is logged and takes
## nothing.
static func resolve_steal(
	m: EncounterManager, individual: EncounterIndividual, action: EncounterAction
) -> void:
	var target := m._first_target(action)
	if target == null:
		m._emit_turn(individual, action, [m._tr("LOG_STEAL_NO_TARGET")])
		return
	var balance := BalanceData.current()
	var lines: Array = []
	if not m.coal_vetch_present and m._vetch_rng.randf() < balance.coal_vetch_steal_appear_chance:
		lines.append(appear(m, m.VETCH_STEAL))
	if m.coal_vetch_present and m._vetch_rng.randf() < balance.coal_vetch_steal_fail_chance:
		lines.append(m._tr("LOG_STEAL_FAILS_VETCH") % target.display_name())
		m._emit_turn(individual, action, lines)
		return
	lines.append(m._tr("LOG_STEAL") % target.display_name())
	m._emit_turn(individual, action, lines)


## Counts an Examine of `target` by `individual`, if it counts: a player character's Examine of
## a rival, whether it is the action or an ability's. Returns whether it did.
static func count_examine(
	m: EncounterManager, individual: EncounterIndividual, target: EncounterIndividual
) -> bool:
	if not individual.is_player or not m.all_rivals.has(target):
		return false
	m._examine_counts[target] = int(m._examine_counts.get(target, 0)) + 1
	return true


## Whether the Examine just counted of `target` calls an agent: none is there yet, it has now been
## examined [member BalanceData.coal_vetch_examine_threshold] times or more, and the roll against
## [member BalanceData.coal_vetch_examine_chance] succeeds. The roll is made on every Examine
## from the threshold on, until an agent comes.
static func may_appear(m: EncounterManager, target: EncounterIndividual) -> bool:
	if m.coal_vetch_present:
		return false
	var balance := BalanceData.current()
	if int(m._examine_counts.get(target, 0)) < balance.coal_vetch_examine_threshold:
		return false
	return m._vetch_rng.randf() < balance.coal_vetch_examine_chance


## An agent comes. Returns the log line saying so.
static func appear(m: EncounterManager, cause: StringName) -> String:
	m.coal_vetch_present = true
	m.agent_appeared.emit(cause)
	return m._tr("LOG_VETCH_APPEARS")
