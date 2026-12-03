## Headless check on the title screen, the pause menu and the save made on leaving a dungeon.
## The save goes to a file of its own ([member SaveSystem.save_path]), never the player's.
##
## Scenes that change scene are made the current one first: [method TransitionManager.change_scene]
## then swaps them out, and leaves this check, which is no longer the current scene, running.
##
## Run with: Godot --headless --path . res://scenes/dev/title_pause_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends Node

const TITLE := preload("res://scenes/ui/title_screen.tscn")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")
const CHECK_SAVE := "user://title_pause_check_save.json"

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
	SaveSystem.save_path = CHECK_SAVE
	SaveSystem.delete_save()
	await _check_title()
	await _check_pause()
	await _check_leave_saves()
	await _check_continue()
	SaveSystem.delete_save()
	SaveSystem.save_path = SaveSystem.SAVE_PATH
	GameSession.reset()
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)


## Puts `scene` under the root as the current scene.
func _make_current(scene: Node) -> void:
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	await get_tree().process_frame


## Waits for a scene change through the fades to land.
func _settle() -> void:
	await get_tree().create_timer(TransitionManager.FADE_TIME * 2.0 + 0.3).timeout
	await get_tree().process_frame


func _current_path() -> String:
	var scene := get_tree().current_scene
	return scene.scene_file_path if scene != null else ""


func _check_title() -> void:
	print("— the title screen —")
	GameSession.reset()
	var title = TITLE.instantiate()
	await _make_current(title)
	_check(title.buttons[&"continue"].disabled, "no save: Continue is greyed")
	title.buttons[&"new_game"].pressed.emit()
	await _settle()
	_check(SaveSystem.has_save(), "a new game is saved at once")
	_check(GameSession.world_run and GameSession.main_character != &"", "and has a duo")
	_check(_current_path() == "res://scenes/ui/world_map.tscn", "and opens the world map")

	title = TITLE.instantiate()
	await _make_current(title)
	_check(not title.buttons[&"continue"].disabled, "a save: Continue is offered")
	title.buttons[&"new_game"].pressed.emit()
	await get_tree().process_frame
	_check(
		_current_path() == "res://scenes/ui/title_screen.tscn", "over a save, New game asks first"
	)
	title.buttons[&"new_game"].pressed.emit()
	await _settle()
	_check(_current_path() == "res://scenes/ui/world_map.tscn", "and goes on when asked again")


func _check_pause() -> void:
	print("— the pause menu —")
	GameSession.current_dungeon = &"dev_world_first"
	var scene = EXPLORATION.instantiate()
	await _make_current(scene)
	var menu: Control = TransitionManager.open_pause()
	_check(menu != null and TransitionManager.is_paused(), "the map pauses")
	_check(scene.process_mode == Node.PROCESS_MODE_DISABLED, "and stops beneath")
	_check(
		(
			menu != null
			and menu.buttons.has(&"objects")
			and menu.buttons[&"objects"].disabled
			and menu.buttons[&"objects"].focus_mode == Control.FOCUS_NONE
		),
		"Objects is listed, greyed, and the arrows skip it"
	)
	_check(TransitionManager.open_encyclopaedia() == null, "no encyclopaedia over the pause")
	_check(
		TransitionManager.toggle_pause() and not TransitionManager.is_paused(), "same key closes"
	)
	_check(scene.process_mode == Node.PROCESS_MODE_INHERIT, "and the map goes on")
	menu = TransitionManager.open_pause()
	menu.buttons[&"encyclopaedia"].pressed.emit()
	await get_tree().process_frame
	_check(not TransitionManager.is_paused(), "Encyclopaedia closes the pause")
	TransitionManager.close_encyclopaedia()
	await get_tree().process_frame
	_check(scene.process_mode == Node.PROCESS_MODE_INHERIT, "and the map goes on after it")

	var encounter_menu = PauseMenu.new()
	encounter_menu.in_encounter = true
	add_child(encounter_menu)
	await get_tree().process_frame
	_check(
		not encounter_menu.buttons.has(&"objects") and encounter_menu.buttons.has(&"settings"),
		"in an encounter: no Objects, Settings greyed"
	)
	encounter_menu.queue_free()

	menu = TransitionManager.open_pause()
	menu.buttons[&"leave"].pressed.emit()
	_check(menu.buttons[&"leave_yes"].is_visible_in_tree(), "leaving asks first")
	menu.buttons[&"leave_yes"].pressed.emit()
	await _settle()
	_check(not TransitionManager.is_paused(), "then the pause is gone")
	_check(_current_path() == "res://scenes/ui/title_screen.tscn", "and the title screen is back")


func _check_leave_saves() -> void:
	print("— leaving a dungeon saves —")
	SaveSystem.delete_save()
	GameSession.reset()
	GameSession.main_character = &"ravbak"
	GameSession.teammate = &"jezal"
	GameSession.world_run = true
	GameSession.current_dungeon = &"dev_world_first"
	var scene = EXPLORATION.instantiate()
	await _make_current(scene)
	scene.leave_by_exit(Vector3i(2, 0, 10))
	await _settle()
	_check(SaveSystem.has_save(), "coming out of a dungeon saves the game")


func _check_continue() -> void:
	print("— continue —")
	GameSession.reset()
	var title = TITLE.instantiate()
	await _make_current(title)
	title.buttons[&"continue"].pressed.emit()
	await _settle()
	_check(GameSession.unlocked_dungeons.has("dev_world_next"), "Continue brings the unlocks back")
	_check(GameSession.dungeon_states.has("dev_world_first"), "and the dungeon's state")
	_check(_current_path() == "res://scenes/ui/world_map.tscn", "and opens the world map")
