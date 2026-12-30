## Headless check of the costume and the torment veil (design doc, "Objects + Inventory"): what they
## change for the rivals on the map, how long they last, and how a costume is seen through.
##
## Run with: Godot --headless --path . res://scenes/dev/costume_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const Dialogues := preload("res://scripts/encounter/encounter_dialogues.gd")
const DuoLook := preload("res://scripts/moods/duo_look.gd")
const ENCOUNTER := preload("res://scenes/encounter/encounter.tscn")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const ExplorationContext := preload("res://scripts/exploration/abilities/exploration_context.gd")
const ExplorationObjects := preload("res://scripts/exploration/exploration_objects.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const ObjectsScreen := preload("res://scripts/ui/objects_screen.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")

var _scene
var _dm
var _player
var _encounters := 0
var _told := ""  ## the last message on the HUD banner


## Plays queued actions, then passes.
class Player:
	extends "res://scripts/encounter/agents/encounter_agent.gd"
	var queued: Array = []

	func decide(individual, _manager) -> EncounterAction:
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_no_coal_vetch()
	await _set_up()
	await _check_putting_on()
	await _check_shunned()
	await _check_wearing_out()
	await _check_veil()
	await _check_encounter_end()
	await _check_unmasked()
	_check_dialogues()
	await _check_screen()
	_finish()


func _set_up() -> void:
	ScenarioCatalog.selected_id = &"movement"
	_scene = EXPLORATION.instantiate()
	get_tree().root.add_child(_scene)
	await get_tree().process_frame
	_dm = _scene.get_node("DungeonManager")
	_player = _scene.get_node("Player")
	GameSession.main_character = &"skorpis"
	GameSession.teammate = &"jezal"
	for x in 21:
		for z in 21:
			_dm.layout.add_floor(Vector3i(x, 0, z))
	for link in _dm.encounter_requested.get_connections():
		_dm.encounter_requested.disconnect(link.callable)
	_dm.encounter_requested.connect(func(_r, _by) -> void: _encounters += 1)
	_dm.message_posted.connect(func(text: String) -> void: _told = text)


func _group(at: Vector3i, species: StringName, reaction: int, mood := Mood.new()) -> Node:
	for r in _dm.rivals():
		r.remove_from_dungeon()
	await get_tree().process_frame
	_encounters = 0
	var group = RIVAL_SCENE.instantiate()
	var member := RivalMember.new(species, 50, 40)
	member.mood = mood
	group.members = [member]
	group.conduct.activity = GameEnums.RivalActivity.LOOKOUT
	group.conduct.reaction = reaction
	group.conduct._facing = 1  # towards +x, where the duo stands
	group.move_duration = 0.001
	group.position = _dm.tile_to_world(at)
	_dm.add_child(group)
	return group


func _use(object_id: StringName) -> bool:
	GameSession.add_object(object_id, 1)
	var ctx := ExplorationContext.new(_dm, _player, RandomNumberGenerator.new())
	return ExplorationObjects.use_object(object_id, ctx)


func _check_putting_on() -> void:
	print("[putting a costume on]")
	var g = await _group(Vector3i(5, 0, 5), &"ravbak", GameEnums.RivalReaction.PURSUIT)
	var mood: Mood = g.members[0].mood
	_check(_use(&"ravbak_costume"), "it can be used in exploration")
	_check(GameSession.object_count(&"ravbak_costume") == 0, "...and is used up")
	_check(GameSession.costume_moves == 15, "15 moves (%d)" % GameSession.costume_moves)
	_check(_told.contains("15"), "the player is told, and for how long (%s)" % _told)
	_check(DuoLook.appearances() == [&"ravbak"], "the duo looks like that species, and no other")
	_check(mood.listening == 2, "a ravbak on the map opens up at once")
	_check(g.conduct.reaction_now(g) == GameEnums.RivalReaction.DISREGARD, "...and stops chasing")
	_use(&"fopin_costume")
	_check(GameSession.costume == &"fopin" and mood.listening == 0, "one costume at a time")
	DuoLook.take_off(_dm)
	_check(DuoLook.appearances() == [&"skorpis", &"jezal"], "off, they look like themselves")


func _check_shunned() -> void:
	print("[the species that shuns it]")
	var skorpis: SpeciesData = GameData.species(&"skorpis")
	var ravbak: SpeciesData = GameData.species(&"ravbak")
	var own := [skorpis.shunned_by, ravbak.shunned_by]
	skorpis.shunned_by = &"fliritus"  # which does not shun the other of the duo, jézal
	ravbak.shunned_by = &"kalilk"
	var g = await _group(Vector3i(5, 0, 5), &"kalilk", GameEnums.RivalReaction.PURSUIT)
	DuoLook.put_on(&"ravbak", 5, _dm)
	_check(
		g.conduct.reaction_now(g) == GameEnums.RivalReaction.FLIGHT, "a kalilk flees the costume"
	)
	DuoLook.take_off(_dm)
	_check(
		g.conduct.reaction_now(g) == GameEnums.RivalReaction.PURSUIT, "...and no longer once off"
	)
	g = await _group(Vector3i(5, 0, 5), &"fliritus", GameEnums.RivalReaction.PURSUIT)
	DuoLook.show_to(g.members[0])
	_check(g.members[0].mood.afraid, "a fliritus flees the skorpis of the duo")
	DuoLook.put_on(&"ravbak", 5, _dm)
	_check(not g.members[0].mood.afraid, "...but not under a costume: only that one counts")
	DuoLook.take_off(_dm)
	skorpis.shunned_by = own[0]
	ravbak.shunned_by = own[1]


func _check_wearing_out() -> void:
	print("[how long]")
	var g = await _group(Vector3i(5, 0, 5), &"ravbak", GameEnums.RivalReaction.PURSUIT)
	DuoLook.put_on(&"ravbak", 2, _dm)
	_player.tick_hidden_on_move()
	_check(GameSession.costume == &"ravbak", "still worn after one move of two")
	_player.tick_hidden_on_move()
	_check(GameSession.costume == &"", "gone after the second")
	_check(g.members[0].mood.listening == 0, "...and its effect with it")
	DuoLook.put_on(&"ravbak", 9, _dm)
	GameSession.begin_dungeon_visit()
	_check(GameSession.costume == &"", "it does not outlast the visit")


func _check_veil() -> void:
	print("[torment veil]")
	var duo := Vector3i(8, 0, 5)
	for reaction in ["PURSUIT", "GUARD", "APPROACH"]:
		var g = await _group(Vector3i(5, 0, 5), &"ravbak", GameEnums.RivalReaction[reaction])
		_player.unpursued_moves = 0
		_use(&"torment_veil")
		_check(_player.unpursued_moves == 15, "15 moves")
		_check(_told.contains("15"), "...which the player is told (%s)" % _told)
		for i in 6:
			await g.take_turn(duo)
		_check(g.tile == Vector3i(5, 0, 5), "%s: it stays at its post" % reaction)
		for i in 4:
			await g.take_turn(g.tile + Vector3i(1, 0, 0))
		_check(_encounters == 0, "...and starts no encounter, even side by side")
		_player.unpursued_moves = 0
		for i in 8:
			await g.take_turn(duo)
		_check(_encounters > 0, "...until the veil is gone")
	_player.set_unpursued(2)
	_told = ""
	_player.tick_hidden_on_move()
	_check(_told == "", "nothing to say while it lasts")
	_player.tick_hidden_on_move()
	_check(_told == tr("UI_VEIL_WORN_OUT"), "the player is told when it is worn out (%s)" % _told)
	# One that pays the duo no heed may still walk into it, but not under a veil.
	var idle = await _group(Vector3i(5, 0, 5), &"ravbak", GameEnums.RivalReaction.DISREGARD)
	_check(idle.conduct.may_touch(idle, true), "a group walking about may bump into the duo")
	_player.set_unpursued(5)
	_check(not idle.conduct.may_touch(idle, true), "...but not into a veiled one")
	_player.unpursued_moves = 0
	# With the costume of its species, which would have it come: it follows instead.
	var kin = await _group(
		Vector3i(3, 0, 5), &"ravbak", GameEnums.RivalReaction.APPROACH, Mood.new(0, 2)
	)
	DuoLook.put_on(&"ravbak", 99, _dm)
	_player.set_unpursued(99)
	for i in 8:
		await kin.take_turn(duo)
	_check(
		kin.tile == Vector3i(5, 0, 5) and _encounters == 0,
		"with its costume on too, it shadows the duo at three tiles (%s)" % kin.tile
	)
	_player.unpursued_moves = 0
	DuoLook.take_off(_dm)


func _check_encounter_end() -> void:
	print("[after an encounter]")
	var g = await _group(Vector3i(5, 0, 5), &"ravbak", GameEnums.RivalReaction.PURSUIT)
	DuoLook.put_on(&"ravbak", 9, _dm)
	_player.set_unpursued(9)
	_scene._on_encounter_finished(&"pacified", [])
	_check(GameSession.costume == &"", "the costume comes off when the encounter ends")
	_check(g.members[0].mood.listening == 0, "...for the rivals left on the map as well")
	_check(_player.unpursued_moves == 9, "the veil lasts its moves")
	_player.unpursued_moves = 0


## An encounter with a ravbak and a kalilk, the duo in ravbak costumes, the main character playing
## `kind` on the rival `on`, `times` times, or an ability that is aimed at no one when `on` is -1.
## Returns the manager.
func _masked_encounter(kind: int, on: int, times: int) -> EncounterManager:
	var ps: Array = [&"skorpis", &"jezal"].map(
		func(id): return EncounterManager.make_individual(id, true)
	)
	var rs: Array = [&"ravbak", &"kalilk"].map(
		func(id): return EncounterManager.make_individual(id, false)
	)
	for r in rs:
		r.mood = Mood.new()  # neutral, whatever its species' default
		r.mood.see(r.species, [&"ravbak"], &"ravbak")
	var m := EncounterManager.new()
	m.costume = &"ravbak"
	m.setup(ps, rs, 5)
	m.timeline.order = ps + rs
	for f in ps + rs:
		m.set_agent(f, Player.new())
	var action := EncounterAction.of_kind(kind, [rs[on]])
	if on == -1:
		action = EncounterAction.use_ability(GameData.ability(&"hyping_up"), [])
	elif kind == EncounterAction.Kind.ABILITY:
		action = EncounterAction.use_ability(m.encounter_abilities(ps[0])[0], [rs[on]])
	for i in times:
		m.agent_for(ps[0]).queued.append(action)
	await m.run(times)
	return m


func _check_unmasked() -> void:
	print("[seen through]")
	var ability := EncounterAction.Kind.ABILITY
	var examine := EncounterAction.Kind.EXAMINE
	var cases := [
		["an ability on another variety", ability, 1, 1, false],
		["one Examine", examine, 0, 1, false],
		["two Examines", examine, 0, 2, true],
		["an ability on one of its own", ability, 0, 1, true],
		["an ability that picks its own targets", ability, -1, 1, true],
	]
	for c in cases:
		var m: EncounterManager = await _masked_encounter(c[1], c[2], c[3])
		_check((m.costume == &"") == c[4], "%s: %s" % [c[0], "seen through" if c[4] else "holds"])
		if c[4]:
			_check(m.rivals[0].mood.listening <= -3, "...and it listens much less")
			_check(m.rivals[1].mood.listening >= -1, "...the other rival does not mind")
		m.free()
	var told: EncounterManager = await _masked_encounter(examine, 0, 2)
	var line := String(TranslationServer.translate("LOG_COSTUME_SEEN_THROUGH"))
	var examined := String(TranslationServer.translate("LOG_EXAMINE")).get_slice("%s", 0)
	var examines := 0
	for l in told.encounter_log.slice(0, told.encounter_log.find(line)):
		examines += 1 if examined in l else 0
	_check(examines == 2, "it is told after the Examine that did it, not before (%d)" % examines)
	told.free()
	DuoLook.put_on(&"ravbak", 9, _dm)
	# The screen makes the rival's mood itself, from its species: from 0, what the costume adds shows.
	var ravbak: SpeciesData = GameData.species(&"ravbak")
	var own := ravbak.default_listening
	ravbak.default_listening = 0
	var ui = ENCOUNTER.instantiate()
	get_tree().root.add_child(ui)
	ui.begin([&"skorpis", &"jezal"], [&"ravbak"], {}, [], 5)
	_check(ui._manager.costume == &"ravbak", "the encounter screen hands the costume over")
	_check(ui._manager.rivals[0].mood.listening == 2, "...and the rival is taken in")
	ravbak.default_listening = own
	ui._manager.costume_lost.emit()
	_check(GameSession.costume == &"", "...and the duo loses it when it is seen through")
	ui.queue_free()


func _check_dialogues() -> void:
	print("[dialogues]")
	var format := GameEnums.DialogueFormat
	var m := EncounterManager.new()
	var duo = EncounterManager.make_individual(&"skorpis", true)
	var r = EncounterManager.make_individual(&"ravbak", false)
	r.mood = Mood.new()
	_check(Dialogues.look_of(m, duo) == &"skorpis", "without a costume, its own appearance")
	_check(
		Dialogues.formats(r, &"ravbak")[0] != format.CONFIDENCE,
		"a duo that really is of its variety changes nothing"
	)
	m.costume = &"ravbak"
	_check(Dialogues.look_of(m, duo) == &"ravbak", "with one, the costume's")
	_check(
		Dialogues.formats(r, &"ravbak", m.costume)[0] == format.CONFIDENCE,
		"a costume of its own variety: it confides"
	)
	var ravbak: SpeciesData = GameData.species(&"ravbak")
	var own := ravbak.shunned_by
	ravbak.shunned_by = &"kalilk"
	var shy = EncounterManager.make_individual(&"kalilk", false)
	shy.mood = Mood.new()
	_check(
		Dialogues.formats(shy, Dialogues.look_of(m, duo), m.costume)[0] == format.TRIAL,
		"a costume it shuns: a trial"
	)
	ravbak.shunned_by = own
	m.free()


func _check_screen() -> void:
	print("[the Objects screen]")
	var screen = ObjectsScreen.new()
	var costume: ObjectData = GameData.object(&"ravbak_costume")
	var ravbak: SpeciesData = GameData.species(&"ravbak")
	var own := ravbak.shunned_by
	ravbak.shunned_by = &""
	var plain: String = screen._description(costume)
	ravbak.shunned_by = &"kalilk"
	var told: String = screen._description(costume)
	ravbak.shunned_by = own
	_check(told != plain and told.contains("kalilk"), "it says who flees the costume")
	screen.free()
