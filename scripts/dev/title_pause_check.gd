## Headless check on the title screen, the pause menu and the save made on leaving a dungeon.
## The save goes to a file of its own ([member SaveSystem.save_path]), never the player's.
##
## Scenes that change scene are made the current one first: [method TransitionManager.change_scene]
## then swaps them out, and leaves this check, which is no longer the current scene, running.
##
## Run with: Godot --headless --path . res://scenes/dev/title_pause_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const TITLE := preload("res://scenes/ui/title_screen.tscn")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")
const CHECK_SAVE := "user://title_pause_check_save.json"


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	SaveSystem.save_path = CHECK_SAVE
	SaveSystem.delete_save()
	await _check_title()
	await _check_pause()
	await _check_pause_on_a_bridge()
	await _check_leave_saves()
	await _check_continue()
	await _check_dev_run_never_saves()
	await _check_nothing_opens_in_a_fade()
	_check_malformed_save()
	SaveSystem.delete_save()
	SaveSystem.save_path = SaveSystem.SAVE_PATH
	GameSession.reset()
	_finish()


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
	# The title's new game starts without it; the lock itself is encyclopaedia_lock_check's.
	GameSession.give_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA)
	var scene = EXPLORATION.instantiate()
	await _make_current(scene)
	var menu: Control = TransitionManager.open_pause()
	_check(menu != null and TransitionManager.is_paused(), "the map pauses")
	_check(scene.process_mode == Node.PROCESS_MODE_DISABLED, "and stops beneath")
	var entries: Array = []
	for id in [&"team", &"map", &"objects", &"settings"]:
		if menu != null and menu.buttons.has(id) and not menu.buttons[id].disabled:
			entries.append(id)
	_check(
		entries.size() == 4, "Team, Dungeon map, Objects and Settings are offered (%s)" % [entries]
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
		(
			not encounter_menu.buttons.has(&"objects")
			and not encounter_menu.buttons.has(&"team")
			and not encounter_menu.buttons.has(&"map")
			and not encounter_menu.buttons[&"settings"].disabled
		),
		"in an encounter: no Objects, team or map; Settings offered"
	)
	encounter_menu.queue_free()

	menu = TransitionManager.open_pause()
	menu.buttons[&"leave"].pressed.emit()
	_check(menu.buttons[&"leave_yes"].is_visible_in_tree(), "leaving asks first")
	menu.buttons[&"leave_yes"].pressed.emit()
	await _settle()
	_check(not TransitionManager.is_paused(), "then the pause is gone")
	_check(_current_path() == "res://scenes/ui/title_screen.tscn", "and the title screen is back")


## Balancing on a narrow bridge: the pause says so and keeps only what is the person's; the views'
## own keys are refused, on the HUD banner. The sentence is muddled at a high PSY or disarrayed.
func _check_pause_on_a_bridge() -> void:
	print("— the pause menu, on a narrow bridge —")
	var scene = EXPLORATION.instantiate()
	await _make_current(scene)
	var player = scene.get_node("Player")
	var messages: Array = []
	scene.get_node("DungeonManager").message_posted.connect(func(text): messages.append(text))
	_check(_pause_state()[0] == "", "off a bridge, no notice")

	player.lock_input(&"bridge")
	var clear := tr("UI_BUSY_BALANCING")
	var muddled := tr("UI_BUSY_BALANCING_MUDDLED")
	var threshold: int = BalanceData.current().bridge_notice_psy_threshold
	GameSession.psy_score = threshold
	var state := _pause_state()
	_check(state[0] == clear, "on one, the pause says so (%s)" % state[0])
	_check(state[1] == [&"resume", &"settings", &"leave"], "and offers only %s" % [state[1]])
	for view in ["open_encyclopaedia", "open_team", "open_map", "open_objects"]:
		messages.clear()
		_check(TransitionManager.call(view) == null, "%s: refused" % view)
		_check(messages == [clear], "...and the map says why")
	GameSession.psy_score = threshold + 1
	_check(_pause_state()[0] == muddled, "muddled above PSY %d" % threshold)
	GameSession.psy_score = 0
	player.affliction.add_disarray(3)
	_check(_pause_state()[0] == muddled, "muddled when disarrayed")

	var menu = TransitionManager.open_pause()
	menu.buttons[&"settings"].pressed.emit()
	await get_tree().process_frame
	_check(TransitionManager.is_screen_open(), "Settings still open")
	TransitionManager._on_screen_closed()
	_check(TransitionManager.is_paused(), "and go back to the pause")
	TransitionManager.close_pause()

	player.unlock_input(&"bridge")
	_check(_pause_state()[1].size() == 7, "off the bridge, everything is back")
	_check(TransitionManager.open_team() != null, "the views too")
	TransitionManager.close_screen()
	scene.queue_free()
	await get_tree().process_frame


## Opens the pause and closes it: its notice, or "", and the entries that can be chosen.
func _pause_state() -> Array:
	var menu = TransitionManager.open_pause()
	var line = menu.find_child("Notice", true, false)
	var ids: Array = []
	for id in menu.buttons:
		if not menu.buttons[id].disabled and not String(id).begins_with("leave_"):
			ids.append(id)
	TransitionManager.close_pause()
	return [line.text if line != null else "", ids]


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


## A world run the dev scenario picker started is not the player's game: leaving a dungeon in it
## must not write over their save.
func _check_dev_run_never_saves() -> void:
	print("— a dev world run never saves —")
	SaveSystem.delete_save()
	GameSession.reset()
	GameSession.main_character = &"ravbak"
	GameSession.teammate = &"jezal"
	GameSession.world_run = true
	GameSession.saves_on_exit = false
	GameSession.current_dungeon = &"dev_world_first"
	var scene = EXPLORATION.instantiate()
	await _make_current(scene)
	scene.leave_by_exit(Vector3i(2, 0, 10))
	await _settle()
	_check(not SaveSystem.has_save(), "coming out of a dungeon writes no save")
	GameSession.reset()


## During a scene change the scene being left is still the current one: nothing may open over it,
## or it would outlive it, over whatever comes next.
func _check_nothing_opens_in_a_fade() -> void:
	print("— nothing opens during a fade —")
	TransitionManager.changing_scene = true
	_check(TransitionManager.open_encyclopaedia() == null, "no encyclopaedia")
	_check(TransitionManager.open_pause() == null, "no pause menu")
	TransitionManager.changing_scene = false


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


## A save edited by hand, its sections of the wrong type: it loads what it can, and nothing stops
## half-way (a script error would fail this check on the runner's side).
func _check_malformed_save() -> void:
	print("— a malformed save —")
	var file := FileAccess.open(SaveSystem.save_path, FileAccess.WRITE)
	(
		file
		. store_string(
			(
				JSON
				. stringify(
					{
						"main_character": "ravbak",
						"teammate": "jezal",
						"dungeon_states": [],
						"unlocked_dungeons": "everything",
						"inventory": 3,
						"party_den": "full",
						"encyclopaedia": [],
					}
				)
			)
		)
	)
	file.close()
	GameSession.reset()
	_check(SaveSystem.load_game(), "it loads")
	_check(GameSession.dungeon_states.is_empty(), "the wrong sections are left empty")
	SaveSystem.delete_save()
	GameSession.reset()
