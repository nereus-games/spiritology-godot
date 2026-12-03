## The status an effect may set on an individual: weaknesses, immunities, locks. Between
## [code]encounter_context_base.gd[/code] and [EncounterContext]; see the latter.
##
## No `class_name` (the CLI class-cache trap): extended by path.
extends "res://scripts/encounter/effects/encounter_context_base.gd"

# --- Weakness ---


func set_weakness(
	target, energy: GameEnums.Energy, turns := _EncounterIndividual.UNTIL_NEXT_TURN, anchor = null
) -> void:
	if target is _EncounterIndividual:
		if not target.override_weakness(energy, _anchor(anchor), turns):
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
	note(_tr("LOG_WEAKNESS_SET") % [_name(target), _energy_name(energy)])


func remove_weakness(target, turns := _EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	set_weakness(target, GameEnums.Energy.NONE, turns)


func reset_weakness(target) -> void:
	if target is _EncounterIndividual:
		if target.weakness_locked:
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
		target.reset_weakness()
	note(_tr("LOG_WEAKNESS_RESET") % _name(target))


## Trades two individuals' exposed weaknesses (Dark Gambit, Dark Caroussel).
func swap_weakness(a, b) -> void:
	if a is _EncounterIndividual and b is _EncounterIndividual:
		if a.weakness_locked or b.weakness_locked:
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(a if a.weakness_locked else b))
			return
		var wa := weakness_of(a)
		var wb := weakness_of(b)
		a.override_weakness(wb, _anchor(null))
		b.override_weakness(wa, _anchor(null))
	note(_tr("LOG_WEAKNESS_SWAPPED") % [_name(a), _name(b)])


func lock_weakness(target) -> void:
	if target is _EncounterIndividual:
		target.lock_weakness(_anchor(null))


func hide_weakness(target, turns := _EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	if target is _EncounterIndividual:
		target.hide_weakness(_anchor(null), turns)
	note(_tr("LOG_WEAKNESS_HIDDEN") % _name(target))


# --- Immunities and locks ---


func grant_immunity(target, energies: Array) -> void:
	if target is _EncounterIndividual:
		for e in energies:
			target.add_immunity(e, _anchor(null))
	var names: Array = []
	for e in energies:
		names.append(_energy_name(e))
	note(_tr("LOG_IMMUNITY") % [_name(target), ", ".join(names)])


## Immune to everything EXCEPT this energy.
func grant_immunity_except(target, energy: GameEnums.Energy) -> void:
	if target is _EncounterIndividual:
		target.set_immune_all_except(energy, _anchor(null))
	note(_tr("LOG_IMMUNITY_EXCEPT") % [_name(target), _energy_name(energy)])


## Multiplies what one energy does to the target this turn.
func set_energy_damage_factor(target, energy: GameEnums.Energy, factor: float) -> void:
	if target is _EncounterIndividual:
		target.scale_energy_damage(energy, factor, _anchor(null))
	note(_tr("LOG_ENERGY_DAMAGE_FACTOR") % [_energy_name(energy), _name(target), factor])


## Multiplies ALL damage the target takes until the user's next turn — every energy, and
## none. [method modify_damage] is the one-hit version.
func scale_all_damage(target, factor: float) -> void:
	if target is _EncounterIndividual:
		for e in _ENERGY_KEYS:
			target.scale_energy_damage(e, factor, _anchor(null))
	note(_tr("LOG_ALL_DAMAGE_FACTOR") % [_name(target), factor])


## The last of the user's own side in the turn order.
func last_of_team_in_order():
	var found = null
	for participant in _living_order():
		if participant.is_player == _user_is_player():
			found = participant
	return found


func lock_den(target) -> void:
	if target is _EncounterIndividual:
		target.lock_den(_anchor(null))


## DEN can go neither down nor up (Isotropy).
func freeze_den(target) -> void:
	if target is _EncounterIndividual:
		target.freeze_den(_anchor(null))


func lock_eth(target) -> void:
	if target is _EncounterIndividual:
		target.lock_eth(_anchor(null))


func grant_reflect(target) -> void:
	if target is _EncounterIndividual:
		target.set_reflect(_anchor(null))
	note(_tr("LOG_REFLECT") % _name(target))


func grant_full_immunity(target) -> void:
	if target is _EncounterIndividual:
		target.set_fully_immune(_anchor(null))
	note(_tr("LOG_IMMUNITY_FULL") % _name(target))


## Narrows what the target may do. The action system does not exist; this logs.
##
## `allowed` carries TRANSLATION KEYS, never text: the UI_ENCOUNTER_ACTION_* the menu
## already uses, and the LOG_RESTRICT_* fragments for whatever the design doc phrases in
## prose. [method abilities_of_key] builds the energy-dependent ones.
##
## With `banned`, `allowed` is the other way round: what the design doc phrases as a ban, naming
## what the target may no longer use.
func restrict_to(target, allowed: Array, banned := false) -> void:
	note(_tr("LOG_FORBIDDEN" if banned else "LOG_RESTRICTED") % [_name(target), _labels(allowed)])


func _labels(keys: Array) -> String:
	var labels: Array = []
	for key in keys:
		labels.append(_tr(key))
	return ", ".join(labels)


## The [method restrict_to] fragment for "abilities of this energy". Separate from
## [method _energy_name] because the two registers differ: a fragment is a label ("Heat
## abilities"), an energy name flows inside a sentence ("weakness of ravbak: heat").
func abilities_of_key(energy: GameEnums.Energy) -> String:
	return _ABILITIES_OF_KEYS.get(energy, "LOG_RESTRICT_ABILITIES_HEAT")


## Makes an individual flee the encounter ALONE — Ghosting, Opening up Closing. Its side
## carries on without it. It leaves at the end of the turn, and not at all if it is dissolved
## by then.
func flee(target) -> void:
	note(_tr("LOG_FLEES") % _name(target))
	if target is _EncounterIndividual and not departures.has(target):
		departures.append(target)
