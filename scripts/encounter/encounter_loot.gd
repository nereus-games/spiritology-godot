## The objects rivals carry, as an encounter handles them: stealing one, and naming them once an
## Examine reveals them. Split from [EncounterManager].
##
## No `class_name`: reached by preload.
extends RefCounted


## Steal, from granop's talent: "takes an object from the target, but has a risk of a
## member of The Coal Vetch appearing; if present, Steal has a 50 % chance of failing".
##
## Takes one of the objects the target carries, drawn at random from the encounter's rng: the
## doc does not say that the thief chooses, and an Examine is what tells the player what is
## there to be had. A player character's loot is announced through [signal object_obtained]; a
## rival thief keeps it. A target carrying nothing costs the thief its turn.
## The Coal Vetch does not exist yet, so Steal never fails (see the roadmap).
static func resolve_steal(
	m: EncounterManager, individual: EncounterIndividual, action: EncounterAction
) -> void:
	var target := m._first_target(action)
	if target == null:
		m._emit_turn(individual, action, [m._tr("LOG_STEAL_NO_TARGET")])
		return
	if target.carried_objects.is_empty():
		m._emit_turn(individual, action, [m._tr("LOG_STEAL_NOTHING") % target.display_name()])
		return
	var at := m.rng.randi_range(0, target.carried_objects.size() - 1)
	var taken: StringName = target.carried_objects[at]
	target.carried_objects.remove_at(at)
	if individual.is_player:
		m.object_obtained.emit(taken)
	else:
		individual.carried_objects.append(taken)
	m._emit_turn(
		individual,
		action,
		[m._tr("LOG_STEAL_TAKEN") % [target.display_name(), object_name(m, taken)]]
	)


## The displayed name of an object slug; the slug itself when the provider cannot place it.
static func object_name(m: EncounterManager, object_id: StringName) -> String:
	var obj: ObjectData = (
		m.object_provider.call(object_id) if m.object_provider.is_valid() else null
	)
	return m.tr(obj.name_key()) if obj != null else String(object_id)


## The names of `target`'s objects, once an Examine has revealed them: the line to add to the
## Examine, or nothing when `examiner` is not a player character.
static func reveal_objects(
	m: EncounterManager, examiner: EncounterIndividual, target: EncounterIndividual
) -> Array:
	if not examiner.is_player or target.is_player:
		return []
	target.objects_known = true
	if target.carried_objects.is_empty():
		return [m._tr("LOG_EXAMINE_NO_OBJECTS") % target.display_name()]
	var names: PackedStringArray = []
	for id in target.carried_objects:
		names.append(object_name(m, id))
	return [m._tr("LOG_EXAMINE_OBJECTS") % [target.display_name(), ", ".join(names)]]
