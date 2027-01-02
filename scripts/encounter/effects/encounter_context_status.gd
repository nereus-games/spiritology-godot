## The status an effect may set on an individual: weaknesses, immunities, locks. Between
## [code]encounter_context_base.gd[/code] and [EncounterContext]; see the latter.
##
## No `class_name` (the CLI class-cache trap): extended by path.
extends "res://scripts/encounter/effects/encounter_context_base.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")

# --- Weakness ---
#
# "Some Encounter Abilities may change or remove a specific weakness to a type of energy, but only
# for the current turn (unless otherwise specified)" (doc, Abilities + Talents): hence the default.


func set_weakness(
	target, energy: GameEnums.Energy, turns := _EncounterIndividual.THIS_TURN, anchor = null
) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		if not target.override_weakness(energy, _anchor(anchor), turns):
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
		if energy != GameEnums.Energy.NONE:
			_hindered(target)
		if _unseen(target):
			return
	note(_tr("LOG_WEAKNESS_SET") % [_name(target), _energy_name(energy)])


## The log is the players': it only says that a weakness they cannot see has changed, not into what.
func _unseen(target: _EncounterIndividual) -> bool:
	if not sight.hides_weakness(true, target, weakness_of(target)):
		return false
	note(_tr("LOG_WEAKNESS_CHANGED") % _name(target))
	return true


func remove_weakness(target, turns := _EncounterIndividual.THIS_TURN, anchor = null) -> void:
	reached.append(target)
	set_weakness(target, GameEnums.Energy.NONE, turns, anchor)


func reset_weakness(target) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		if target.weakness_locked:
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
		target.reset_weakness()
		if _unseen(target):
			return
	note(_tr("LOG_WEAKNESS_RESET") % _name(target))


## Trades two individuals' exposed weaknesses (Dark Gambit, Dark Caroussel).
func swap_weakness(a, b) -> void:
	reached.append_array([a, b])
	if a is _EncounterIndividual and b is _EncounterIndividual:
		if a.weakness_locked or b.weakness_locked:
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(a if a.weakness_locked else b))
			return
		var wa := weakness_of(a)
		var wb := weakness_of(b)
		a.override_weakness(wb, _anchor(null), _EncounterIndividual.THIS_TURN)
		b.override_weakness(wa, _anchor(null), _EncounterIndividual.THIS_TURN)
		_hindered(a)
		_hindered(b)
	note(_tr("LOG_WEAKNESS_SWAPPED") % [_name(a), _name(b)])


func lock_weakness(target) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.lock_weakness(_anchor(null))


## "Rivals can't see its weakness": the user's rivals, whichever side `target` is on.
func hide_weakness(target, turns := _EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	_conceal(target, "weakness", turns)
	note(_tr("LOG_WEAKNESS_HIDDEN") % _name(target))


## The same for its DEN (Gray-Gray).
func hide_den(target, turns := _EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	_conceal(target, "den", turns)
	note(_tr("LOG_DEN_HIDDEN") % _name(target))


func _conceal(target, what: String, turns: int) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.conceal(what, not _user_is_player(), _anchor(null), turns)


# --- Immunities and locks ---


func grant_immunity(target, energies: Array, anchor = null) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		for e in energies:
			target.add_immunity(e, _anchor(anchor))
	var names: Array = []
	for e in energies:
		names.append(_energy_name(e))
	note(_tr("LOG_IMMUNITY") % [_name(target), ", ".join(names)])


## Immune to everything EXCEPT this energy.
func grant_immunity_except(target, energy: GameEnums.Energy) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.set_immune_all_except(energy, _anchor(null))
	note(_tr("LOG_IMMUNITY_EXCEPT") % [_name(target), _energy_name(energy)])


## Multiplies what one energy does to the target, until the user's next turn by default.
func set_energy_damage_factor(
	target,
	energy: GameEnums.Energy,
	factor: float,
	turns := _EncounterIndividual.UNTIL_NEXT_TURN,
	anchor = null
) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.scale_energy_damage(energy, factor, _anchor(anchor), turns)
	note(_tr("LOG_ENERGY_DAMAGE_FACTOR") % [_energy_name(energy), _name(target), factor])


## Multiplies ALL damage the target takes, every energy and none, until the user's next turn by
## default. [method modify_damage] is the one-hit version.
func scale_all_damage(
	target, factor: float, turns := _EncounterIndividual.UNTIL_NEXT_TURN, anchor = null
) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		for e in _ENERGY_KEYS:
			target.scale_energy_damage(e, factor, _anchor(anchor), turns)
	note(_tr("LOG_ALL_DAMAGE_FACTOR") % [_name(target), factor])


## The last of the user's own side in the turn order.
func last_of_team_in_order():
	var found = null
	for participant in _living_order():
		if participant.is_player == _user_is_player():
			found = participant
	return found


func lock_den(target) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.lock_den(_anchor(null))


## DEN can go neither down nor up (Isotropy).
func freeze_den(target) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.freeze_den(_anchor(null))


func lock_eth(target) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.lock_eth(_anchor(null))


func grant_reflect(target, anchor = null) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.set_reflect(_anchor(anchor))
	note(_tr("LOG_REFLECT") % _name(target))


## Immune to all damage for the current turn (Glaciation).
func grant_full_immunity(target) -> void:
	reached.append(target)
	if target is _EncounterIndividual:
		target.set_fully_immune(_anchor(null), _EncounterIndividual.THIS_TURN)
	note(_tr("LOG_IMMUNITY_FULL") % _name(target))


## Narrows what the target may do, for as long as `lasting` says ([enum ActionRules.Lasting]).
##
## `allowed` carries TRANSLATION KEYS, never text: the UI_ENCOUNTER_ACTION_* the menu already uses
## for base actions, and the LOG_RESTRICT_ABILITIES_* that [method abilities_of_key] builds for
## an energy's abilities. They are both what the rule names and what the log says
## ([constant ActionRules.KEY_KINDS]). A list naming abilities alone restricts the abilities alone.
##
## With `banned`, `allowed` is the other way round: what the design doc phrases as a ban, naming
## what the target may no longer use.
func restrict_to(
	target, allowed: Array, banned := false, lasting := ActionRules.Lasting.NEXT_TURN
) -> void:
	if target is _EncounterIndividual:
		_put_rule(target, ActionRules.from_keys(allowed, banned), lasting)
	_note_rule(target, _labels(allowed), banned, lasting)


## The same for abilities named one by one (Parasiting's quarter, Litmus Test's last two). A
## restriction judges the abilities alone. `key` makes a later one replace this one.
func restrict_abilities(
	target, ability_ids: Array, banned: bool, lasting: ActionRules.Lasting, key := ""
) -> void:
	var rule := ActionRules.Rule.new()
	rule.ban = banned
	rule.abilities_only = not banned
	rule.ability_ids = ability_ids.duplicate()
	if target is _EncounterIndividual:
		_put_rule(target, rule, lasting, key)
	var names: Array = []
	for aid in ability_ids:
		var path := "res://data/abilities/%s.tres" % aid
		var a: AbilityData = load(path) if ResourceLoader.exists(path) else null
		names.append(_tr(a.name_key()) if a else String(aid))
	_note_rule(target, ", ".join(names), banned, lasting)


## The ids of the target's encounter abilities still in its repertoire.
func encounter_ability_ids(target) -> Array:
	var out: Array = []
	if not (target is _EncounterIndividual):
		return out
	for aid in target.ability_ids:
		var path := "res://data/abilities/%s.tres" % aid
		if not ResourceLoader.exists(path):
			continue
		var a := load(path) as AbilityData
		if a != null and a.type == GameEnums.AbilityType.ENCOUNTER and not target.is_spent(a):
			out.append(aid)
	return out


func _put_rule(target, rule, lasting: ActionRules.Lasting, key := "") -> void:
	reached.append(target)
	_hindered(target)
	match lasting:
		ActionRules.Lasting.NEXT_TURN:
			# Two of its own turns: the one that begins next is the turn it is restricted in,
			# whether or not the current turn is its own; the one after ends it.
			ActionRules.add(target, rule, target, 2, key)
		ActionRules.Lasting.THIS_TURN:
			ActionRules.add(target, rule, null, _EncounterIndividual.THIS_TURN, key)
		ActionRules.Lasting.UNTIL_USER_TURN:
			ActionRules.add(target, rule, _anchor(null), _EncounterIndividual.UNTIL_NEXT_TURN, key)
		ActionRules.Lasting.UNTIL_MEDITATE:
			rule.ends_on_meditate = true
			ActionRules.add(target, rule, null, _EncounterIndividual.FOR_ENCOUNTER, key)
		_:
			ActionRules.add(target, rule, null, _EncounterIndividual.FOR_ENCOUNTER, key)


func _note_rule(target, what: String, banned: bool, lasting: ActionRules.Lasting) -> void:
	var how_long := ""
	match lasting:
		ActionRules.Lasting.NEXT_TURN:
			how_long = _tr("LOG_LASTING_NEXT_TURN")
		ActionRules.Lasting.THIS_TURN:
			how_long = _tr("LOG_LASTING_THIS_TURN")
		ActionRules.Lasting.UNTIL_USER_TURN:
			how_long = _tr("LOG_LASTING_UNTIL_TURN_OF") % _name(user)
		ActionRules.Lasting.UNTIL_MEDITATE:
			how_long = _tr("LOG_LASTING_UNTIL_MEDITATE")
		_:
			how_long = _tr("LOG_LASTING_ENCOUNTER")
	note(_tr("LOG_FORBIDDEN" if banned else "LOG_RESTRICTED") % [_name(target), what, how_long])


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
	reached.append(target)
	note(_tr("LOG_FLEES") % _name(target))
	if target is _EncounterIndividual and not departures.has(target):
		departures.append(target)


# --- Moods: what the other side does to a rival ---


## Whether `actor` and `target` are on opposite sides: only what comes from the player characters
## counts against a rival's listening, and only hurting them raises its drive.
func _against(actor, target) -> bool:
	return (
		actor is _EncounterIndividual
		and target is _EncounterIndividual
		and actor.is_player != target.is_player
	)


## The user made `target` lose ETH or suffer a condition: an action lost or forbidden, a weakness
## changed. The doc does not list the conditions; these are the ones an ability can inflict.
func _hindered(target) -> void:
	if _against(user, target):
		target.feel(&"hindered")
		_upset_group_of(target)


## "A member of its group suffers": the others on `victim`'s side feel it.
func _upset_group_of(victim) -> void:
	for other in all_individuals:
		if other != victim and other.is_player == victim.is_player:
			other.feel(&"member_suffers")
