## The objects of an encounter: using or giving one, stealing one, and what an Examine reveals of
## those a rival carries. Static functions on the [EncounterManager] handed in, kept out of its
## file for size.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

const Dialogues := preload("res://scripts/encounter/encounter_dialogues.gd")
const CoalVetch := preload("res://scripts/encounter/encounter_coal_vetch.gd")


## Whether the object would do something for `target`, used on it: a rune stone heals what is
## missing, a tea drop cures a poison, a smoke bomb takes its user away. The others act while
## exploring only.
static func helps(obj: ObjectData, target: EncounterIndividual) -> bool:
	match obj.effect:
		GameEnums.ObjectEffect.HEAL_DEN:
			return target.den < target.max_den
		GameEnums.ObjectEffect.CURE_POISON:
			return target.affliction != null and target.affliction.has_poison()
		GameEnums.ObjectEffect.FLEE_ENCOUNTER:
			return true
	return false


## Use / Give Object: "select object and target (can be a rival); Use if target is player
## character, Give if target is rival".
##
## The object is spent EITHER WAY — "Objects are all consumable items" — including when the
## effect does nothing in an encounter. Giving one to a rival is itself the useful gesture.
##
## Removing it from the inventory does not happen here; the manager announces
## [signal object_consumed] and the UI relays it.
static func resolve_use(m, individual: EncounterIndividual, action: EncounterAction) -> void:
	var obj: ObjectData = (
		m.object_provider.call(action.object_id) if m.object_provider.is_valid() else null
	)
	if obj == null:
		m._emit_turn(individual, action, [m._tr("LOG_OBJECT_NOT_FOUND") % action.object_id])
		return
	var target: EncounterIndividual = m._first_target(action)
	if target == null:
		target = individual
	var given := target.is_player != individual.is_player
	if individual.is_player:
		m.object_consumed.emit(action.object_id)
	else:
		# A rival spends what it carries, not the players' inventory.
		var at := individual.carried_objects.find(action.object_id)
		if at < 0:
			m._emit_turn(individual, action, [m._tr("LOG_OBJECT_NOT_FOUND") % action.object_id])
			return
		individual.carried_objects.remove_at(at)
	if given and individual.is_player:
		target.feel(&"object_given")
	var lines: Array = []
	match obj.effect:
		GameEnums.ObjectEffect.HEAL_DEN:
			var before := target.den
			target.recover_den(obj.heal_amount())
			var line: String = (
				m._tr("LOG_OBJECT_HEAL_GIVEN" if given else "LOG_OBJECT_HEAL_USED")
				% [m.tr(obj.name_key()), target.display_name(), before, target.den]
			)
			if not m.sight.sees_den(true, target):
				line = m._tr("LOG_DEN_RECOVERED") % [target.display_name(), target.den - before]
			lines.append(line)
		GameEnums.ObjectEffect.CURE_POISON when helps(obj, target):
			# The duo is poisoned as one, and so cured as one; each rival has its own.
			target.affliction.cure_poison()
			lines.append(
				(
					m._tr("LOG_OBJECT_CURE_GIVEN" if given else "LOG_OBJECT_CURE_USED")
					% [m.tr(obj.name_key()), target.display_name()]
				)
			)
		GameEnums.ObjectEffect.FLEE_ENCOUNTER when not given:
			# "allows to Run away from an encounter" — for the character it is used on, like Run
			# Away: the other one stays in. Given to a rival it is only a gift, and falls through
			# to the default below.
			lines.append(
				m._tr("LOG_OBJECT_FLEE_USED") % [m.tr(obj.name_key()), target.display_name()]
			)
			m._emit_turn(individual, action, lines)
			m.withdraw(target, m.FLED)
			return
		_:
			# NONE, DISGUISE, DIG, AVOID_PURSUIT do nothing IN AN ENCOUNTER. Notice is explicitly
			# "no effect" and exists to be given away; the rest belong to exploration — crumbly
			# ground, pursuit — like a tea drop where there is no poison to cure.
			lines.append(
				(
					m._tr("LOG_OBJECT_GIVEN" if given else "LOG_OBJECT_USED")
					% [m.tr(obj.name_key()), target.display_name()]
				)
			)
	# What it asked for in a dialogue, given after all.
	var satisfied: bool = (
		given and individual.is_player and Dialogues.still_wants(m, target, action.object_id)
	)
	if satisfied:
		lines.append(m._tr("LOG_DIALOGUE_SATISFIED") % target.display_name())
	m._emit_turn(individual, action, lines)
	if satisfied:
		m.pacify(target)


## Steal, from granop's talent: "takes an object from the target, but has a risk of a
## member of The Coal Vetch appearing; if present, Steal has a 50 % chance of failing".
##
## Takes one of the objects the target carries, drawn at random from the encounter's rng: the
## doc does not say that the thief chooses, and an Examine is what tells the player what is
## there to be had. A player character's loot is announced through [signal object_obtained]; a
## rival thief keeps it. A target carrying nothing costs the thief its turn.
## The Coal Vetch's risk is [member BalanceData.coal_vetch_steal_appear_chance], rolled when no
## agent is there yet, and the failure [member BalanceData.coal_vetch_steal_fail_chance].
static func resolve_steal(m, individual: EncounterIndividual, action: EncounterAction) -> void:
	var target: EncounterIndividual = m._first_target(action)
	if target == null:
		m._emit_turn(individual, action, [m._tr("LOG_STEAL_NO_TARGET")])
		return
	var balance := BalanceData.current()
	var lines: Array = []
	if not m.coal_vetch_present and m._vetch_rng.randf() < balance.coal_vetch_steal_appear_chance:
		lines.append(CoalVetch.appears(m, m.VETCH_STEAL))
	if m.coal_vetch_present and m._vetch_rng.randf() < balance.coal_vetch_steal_fail_chance:
		lines.append(m._tr("LOG_STEAL_FAILS_VETCH") % target.display_name())
		m._emit_turn(individual, action, lines)
		return
	if target.carried_objects.is_empty():
		lines.append(m._tr("LOG_STEAL_NOTHING") % target.display_name())
		m._emit_turn(individual, action, lines)
		return
	var at: int = m.rng.randi_range(0, target.carried_objects.size() - 1)
	var taken: StringName = target.carried_objects[at]
	target.carried_objects.remove_at(at)
	if individual.is_player:
		m.object_obtained.emit(taken)
	else:
		individual.carried_objects.append(taken)
	lines.append(m._tr("LOG_STEAL_TAKEN") % [target.display_name(), object_name(m, taken)])
	m._emit_turn(individual, action, lines)


## The displayed name of an object slug; the slug itself when the provider cannot place it.
static func object_name(m, object_id: StringName) -> String:
	var obj: ObjectData = (
		m.object_provider.call(object_id) if m.object_provider.is_valid() else null
	)
	return m.tr(obj.name_key()) if obj != null else String(object_id)


## The names of `target`'s objects, once an Examine has revealed them: the line to add to the
## Examine, or nothing when `examiner` is not a player character.
static func reveal(m, examiner: EncounterIndividual, target: EncounterIndividual) -> Array:
	if not examiner.is_player or target.is_player:
		return []
	target.objects_known = true
	if target.carried_objects.is_empty():
		return [m._tr("LOG_EXAMINE_NO_OBJECTS") % target.display_name()]
	var names: PackedStringArray = []
	for id in target.carried_objects:
		names.append(object_name(m, id))
	return [m._tr("LOG_EXAMINE_OBJECTS") % [target.display_name(), ", ".join(names)]]
