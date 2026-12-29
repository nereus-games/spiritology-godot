## Headless check on the full-screen dungeon map: opened by its key or the pause entry while
## exploring, closed by the same key; the mini-map's drawing at a larger size, with its rules (a
## hidden trap stays off the map, a dark dungeon maps only what is seen); and shut, with the
## warning, for a poisoned player above PSY 40.
##
## Run with: Godot --headless --path . res://scenes/dev/dungeon_map_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const StartingDuo := preload("res://scripts/exploration/starting_duo.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Minimap := preload("res://scripts/ui/exploration_minimap.gd")
const DungeonMapScreen := preload("res://scripts/ui/dungeon_map_screen.gd")

## The "traps" scenario: a corridor, the player at its north end, a known poison trap and, at the
## far end, a hidden one.
const KNOWN_TRAP := Vector3i(1, 0, 2)
const HIDDEN_TRAP := Vector3i(1, 0, 8)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	ScenarioCatalog.selected_id = &"traps"
	# No Reveal Traps talent in the duo, or the hidden trap would be found on entering.
	StartingDuo.teammate_species = &"erzelak"
	GameSession.psy_score = 0
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	await get_tree().process_frame
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")

	await _check_opening(scene)
	await _check_rules(dm)
	await _check_poison(player)
	await _check_pause_entry()
	_finish()


func _action(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _check_opening(scene: Node) -> void:
	print("[opening and closing]")
	TransitionManager._unhandled_input(_action(&"open_map"))
	await get_tree().process_frame
	_check(TransitionManager.is_screen_open(), "the map key opens the map")
	_check(scene.process_mode == Node.PROCESS_MODE_DISABLED, "the dungeon stops beneath")
	_check(TransitionManager.open_map() == null, "a second map does not open over it")
	_check(TransitionManager.open_team() == null, "nor the team view")
	_check(TransitionManager.open_pause() == null, "nor the pause menu")
	var screen = _open_screen()
	screen._unhandled_input(_action(&"open_map"))
	await get_tree().process_frame
	_check(not TransitionManager.is_screen_open(), "the same key closes it")
	_check(scene.process_mode == Node.PROCESS_MODE_INHERIT, "and the dungeon goes on")


func _open_screen():
	for layer in get_tree().root.get_children():
		if layer is CanvasLayer:
			for child in layer.get_children():
				if child.get_script() == DungeonMapScreen:
					return child
	return null


func _check_rules(dm) -> void:
	print("[the mini-map's rules, full screen]")
	var screen = TransitionManager.open_map()
	for i in 3:
		await get_tree().process_frame
	var map = screen.map
	_check(map != null and map.get_script() == Minimap, "it is the mini-map's drawing")
	_check(map != null and map.fit_to_frame, "fitted to the frame")
	map.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(map.tile_px > Minimap.TILE_PX, "with tiles larger than the HUD's (%s px)" % map.tile_px)
	var shown := _mapped_tiles(map)
	_check(KNOWN_TRAP in shown, "a revealed trap is on the map")
	_check(not (HIDDEN_TRAP in shown), "a hidden trap is not")
	var hidden = _trap_at(dm, HIDDEN_TRAP)
	hidden.reveal()
	_check(HIDDEN_TRAP in _mapped_tiles(map), "until it is revealed")

	dm.config = DungeonConfig.new()
	dm.config.dark = true
	dm.refresh_sight()
	_check(map.mapped(Vector3i(1, 0, 0)), "dark: the player's tile is mapped")
	_check(not map.mapped(Vector3i(1, 0, 6)), "dark: a tile out of sight is not")
	_check(not (HIDDEN_TRAP in _mapped_tiles(map)), "nor a revealed trap out of sight")
	dm.config = null
	dm.refresh_sight()
	TransitionManager.close_screen()
	await get_tree().process_frame


func _mapped_tiles(map) -> Array:
	var out: Array = []
	for m in map.mapped_mechanisms(0):
		out.append(m.tile)
	return out


func _trap_at(dm, tile: Vector3i):
	for m in dm.mechanisms_at(tile):
		if m.is_floor_trap():
			return m
	return null


func _check_poison(player) -> void:
	print("[poison above PSY 40]")
	player.affliction.add_poison(3, 1)
	GameSession.psy_score = 41
	var screen = TransitionManager.open_map()
	await get_tree().process_frame
	_check(screen != null and screen.is_forbidden(), "PSY 41, poisoned: the map is refused")
	_check(screen != null and screen.map == null, "nothing is drawn")
	_check(
		screen != null and screen.find_child("Refusal", true, false) != null,
		"and the warning is shown"
	)
	TransitionManager.close_screen()
	GameSession.psy_score = 40
	screen = TransitionManager.open_map()
	await get_tree().process_frame
	_check(screen != null and not screen.is_forbidden() and screen.map != null, "PSY 40: shown")
	TransitionManager.close_screen()
	player.affliction.cure_poison()
	GameSession.psy_score = 41
	screen = TransitionManager.open_map()
	await get_tree().process_frame
	_check(screen != null and not screen.is_forbidden(), "PSY 41, not poisoned: shown")
	TransitionManager.close_screen()
	GameSession.psy_score = 0
	await get_tree().process_frame


func _check_pause_entry() -> void:
	print("[the pause entry]")
	var menu = TransitionManager.open_pause()
	_check(menu != null and menu.buttons.has(&"map"), "the pause lists the map")
	if menu == null:
		return
	menu.buttons[&"map"].pressed.emit()
	await get_tree().process_frame
	_check(not TransitionManager.is_paused(), "choosing it closes the pause")
	var screen = _open_screen()
	_check(screen != null, "and opens the map")
	if screen == null:
		return
	screen._unhandled_input(_action(&"ui_cancel"))
	_check(TransitionManager.is_paused(), "cancel goes back to the pause")
	await get_tree().process_frame
	var back_menu = TransitionManager._pause.get_child(0) if TransitionManager.is_paused() else null
	_check(
		back_menu != null and back_menu.buttons[&"map"].has_focus(), "the cursor on the map entry"
	)
	_check(TransitionManager.toggle_pause() and not TransitionManager.is_paused(), "Escape resumes")
