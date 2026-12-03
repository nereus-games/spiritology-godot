## Headless check on the tools for testing in a window: the scenario picker's PSY and rival
## variety, the scenarios' test set-ups, the minimap's rival-vision view (F3), and the encounter
## freeing the mouse so its log can be scrolled.
##
## Run with: Godot --headless --path . res://scenes/dev/dev_tools_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends Node

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Chest := preload("res://scripts/exploration/mechanisms/chest.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const DevKeys := preload("res://scripts/ui/dev_keys.gd")
const TITLE_SCREEN := preload("res://scenes/ui/title_screen.tscn")

## The variety the rival-variety check forces: not one of the scenario's preset groups.
const FORCED_SPECIES := &"jezal"

var _fails: Array[String] = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  OK   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fails.append(label)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_psy()
	await _check_rival_species()
	await _check_hidden_things_in_rivals()
	await _check_rival_vision()
	await _check_encounter_frees_mouse()
	await _check_release_gate()
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)


## Builds a scenario and returns {scene, dm, player}.
func _setup(id: StringName) -> Dictionary:
	ScenarioCatalog.selected_id = id
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	return {
		"scene": scene, "dm": scene.get_node("DungeonManager"), "player": scene.get_node("Player")
	}


func _teardown(ctx: Dictionary) -> void:
	ctx.scene.queue_free()
	await get_tree().process_frame


func _check_psy() -> void:
	print("[the picker's PSY]")
	ScenarioCatalog.psy_score = 25
	var ctx := await _setup(&"movement")
	_check(
		GameSession.psy_score == 25,
		"the scenario starts at the PSY picked (%d)" % GameSession.psy_score
	)
	await _teardown(ctx)
	ScenarioCatalog.psy_score = 0
	ctx = await _setup(&"movement")
	_check(GameSession.psy_score == 0, "and back to 0 when the slider is")
	await _teardown(ctx)


func _check_rival_species() -> void:
	print("[the picker's rival variety]")
	var on_disk: DungeonConfig = ScenarioCatalog.find(&"rivals").dungeon
	_check(
		on_disk.possible_species.size() == GameData.all_species().size(),
		"the rivals scenario draws from every variety (%d)" % on_disk.possible_species.size()
	)
	ScenarioCatalog.rival_species_override = FORCED_SPECIES
	var ctx := await _setup(&"rivals")
	var others: Array = []
	for rival in ctx.dm.rivals():
		for id in rival.encounter_species():
			if id != FORCED_SPECIES:
				others.append(id)
	_check(not ctx.dm.rivals().is_empty(), "rivals are on the map")
	_check(others.is_empty(), "every rival is of the variety picked (others: %s)" % [others])
	_check(
		on_disk.possible_species.size() == GameData.all_species().size(),
		"the dungeon resource itself is left untouched"
	)
	var preset_species: Array = []
	for group in on_disk.special_compositions + on_disk.fixed_groups:
		for member in group.members:
			preset_species.append(member.species_id)
	_check(
		not preset_species.has(FORCED_SPECIES),
		"its preset groups keep their own varieties (%s)" % [preset_species]
	)
	await _teardown(ctx)
	ctx = await _setup(&"abilities")
	_check(
		ctx.dm.rivals().size() == 1 and ctx.dm.rivals()[0].species_id == FORCED_SPECIES,
		"a rival placed by hand takes the variety too"
	)
	await _teardown(ctx)
	ScenarioCatalog.rival_species_override = &""


func _check_hidden_things_in_rivals() -> void:
	print("[Trick to Reveal's targets in the rivals scenario]")
	# Not razél: Reveal Traps would reveal the trap on entry.
	var teammate := ScenarioCatalog.teammate_species
	ScenarioCatalog.teammate_species = &"erzelak"
	var ctx := await _setup(&"rivals")
	ScenarioCatalog.teammate_species = teammate
	var hidden_chest := false
	var hidden_trap := false
	for m in get_tree().get_nodes_in_group("dungeon_mechanism"):
		if m is Chest and not m.revealed:
			hidden_chest = true
		if m is Trap and not m.revealed:
			hidden_trap = true
	_check(hidden_chest and hidden_trap, "a hidden chest and a hidden trap to reveal")
	await _teardown(ctx)


func _check_rival_vision() -> void:
	print("[the rival-vision view]")
	var ctx := await _setup(&"gates")
	var rival = null
	for r in ctx.dm.rivals():
		if r.tile == Vector3i(1, 0, 5):
			rival = r
	_check(rival != null, "a rival waits behind the grey gateway")
	if rival != null:
		var gate = ctx.dm.edge_mechanisms_between(Vector3i(1, 0, 3), Vector3i(1, 0, 4))[0]
		gate._open = false
		var seen: Array[Vector3i] = rival.seen_tiles()
		_check(
			not seen.has(Vector3i(1, 0, 2)) and seen.has(Vector3i(1, 0, 6)),
			"closed gateway: it sees its side only"
		)
		gate._open = true
		_check(rival.seen_tiles().has(Vector3i(1, 0, 2)), "open gateway: it sees through")
	var hud = ctx.scene.get_node("HudExploration")
	_check(not hud._minimap.show_rival_vision, "the view starts hidden")
	var f3 := InputEventKey.new()
	f3.keycode = KEY_F3
	f3.pressed = true
	hud._unhandled_input(f3)
	_check(hud._minimap.show_rival_vision, "F3 shows it")
	hud._unhandled_input(f3)
	_check(not hud._minimap.show_rival_vision, "F3 again hides it")
	await _teardown(ctx)


func _check_encounter_frees_mouse() -> void:
	print("[the encounter frees the mouse]")
	# Headless, Input.mouse_mode stays VISIBLE whatever is asked: read what the manager asked.
	var ctx := await _setup(&"movement")
	TransitionManager.open_encounter([&"ravbak", &"razel"], [&"kalilk"])
	await get_tree().process_frame
	_check(
		TransitionManager.requested_mouse_mode == Input.MOUSE_MODE_VISIBLE,
		"the cursor is freed for the encounter"
	)
	var before: Input.MouseMode = TransitionManager._mouse_mode_before_encounter
	TransitionManager._mouse_mode_before_encounter = Input.MOUSE_MODE_CAPTURED
	TransitionManager._encounter.finished.emit(&"fled", [])
	await get_tree().process_frame
	_check(
		TransitionManager.requested_mouse_mode == Input.MOUSE_MODE_CAPTURED,
		"the map gets its mouse mode back afterwards"
	)
	TransitionManager._mouse_mode_before_encounter = before
	await _teardown(ctx)


## A release export behaves as DevKeys.forced = false: no F1 to F4, and no debug view to
## start with, which would show what the encyclopaedia hides.
func _check_release_gate() -> void:
	print("[no development shortcut in a release export]")
	DevKeys.forced = false
	var ctx := await _setup(&"movement")
	var hud = ctx.scene.get_node("HudExploration")
	hud._unhandled_input(_key(KEY_F3))
	_check(not hud._minimap.show_rival_vision, "F3 shows no rival vision")
	TransitionManager.open_encounter([&"ravbak", &"razel"], [&"kalilk"])
	await get_tree().process_frame
	var ui = TransitionManager._encounter
	_check(not ui._debug_view, "the encounter opens without the debug view")
	ui._unhandled_input(_key(KEY_F1))
	_check(not ui._debug_view, "F1 does not turn it on")
	# Even with the view forced on, the keys that act on the encounter stay dead.
	ui._debug_view = true
	var log_before: String = ui._log.get_parsed_text()
	ui._unhandled_input(_key(KEY_F4))
	_check(ui._log.get_parsed_text() == log_before, "F4 does not offer to leave")
	var rivals_before: int = ui._manager.rivals.size()
	ui._unhandled_input(_key(KEY_F2))
	_check(ui._manager.rivals.size() == rivals_before, "F2 pacifies no rival")
	TransitionManager._encounter.finished.emit(&"fled", [])
	await get_tree().process_frame
	await _teardown(ctx)
	var title = TITLE_SCREEN.instantiate()
	add_child(title)
	_check(not title.buttons.has(&"scenarios"), "the title screen offers no scenario picker")
	title.queue_free()
	DevKeys.forced = true
	title = TITLE_SCREEN.instantiate()
	add_child(title)
	_check(title.buttons.has(&"scenarios"), "...which a debug build does offer")
	title.queue_free()
	DevKeys.forced = null


func _key(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	return event
