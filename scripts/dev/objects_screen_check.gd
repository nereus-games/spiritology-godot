## Headless check on the Objects screen: reached from the pause while exploring; the inventory
## with counts; Use greyed on what exploration cannot use; an object used through the action
## menu's own rules (`exploration_objects.gd`), and refused, with the warning and nothing spent,
## for a poisoned player above PSY 40, whose screen is then shut like the other views.
##
## Run with: Godot --headless --path . res://scenes/dev/objects_screen_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const ObjectsScreen := preload("res://scripts/ui/objects_screen.gd")
const Objects := preload("res://scripts/exploration/exploration_objects.gd")

const MAIN := GameSession.PartySlot.MAIN


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	ScenarioCatalog.selected_id = &"movement"
	GameSession.psy_score = 0
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	await get_tree().process_frame
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	GameSession.inventory.clear()
	GameSession.add_object(&"rune_stone", 2)
	GameSession.add_object(&"tea_drop", 1)
	GameSession.add_object(&"notice", 1)
	var messages: Array = []
	dm.message_posted.connect(func(text): messages.append(text))

	print("[from the pause]")
	var menu = TransitionManager.open_pause()
	_check(menu != null and not menu.buttons[&"objects"].disabled, "the pause offers Objects")
	menu.buttons[&"objects"].pressed.emit()
	await get_tree().process_frame
	var screen = _open_screen()
	_check(screen != null and not TransitionManager.is_paused(), "it opens in the pause's place")
	if screen == null:
		_finish()
		return

	print("[the inventory]")
	_check(
		screen.listed_ids() == [&"notice", &"rune_stone", &"tea_drop"],
		"every object carried, by identifier (%s)" % [screen.listed_ids()]
	)
	var count := tr("UI_OBJECTS_COUNT") % [tr("OBJECT_RUNE_STONE_NAME"), 2]
	_check(count in _texts(screen), "with its count")
	_check(screen.use_buttons[&"notice"].disabled, "an object exploration cannot use is greyed")
	_check(tr("UI_OBJECTS_NOT_HERE") in _texts(screen), "and says why")
	_check(not screen.use_buttons[&"rune_stone"].disabled, "a usable one is not")

	print("[using one]")
	_check(screen.use_object(&"notice") == Objects.Outcome.FAILED, "a greyed one does nothing")
	_check(GameSession.object_count(&"notice") == 1, "and is kept")
	GameSession.set_den(MAIN, 40)
	var turns: int = dm.turn_count
	messages.clear()
	var outcome: int = screen.use_object(&"rune_stone")
	_check(outcome == Objects.Outcome.USED, "a rune stone is used")
	_check(GameSession.get_den(MAIN) > 40, "and heals the duo")
	_check(GameSession.object_count(&"rune_stone") == 1, "one is spent")
	_check(
		not TransitionManager.is_screen_open() and not TransitionManager.is_paused(),
		"back on the map, not on the pause"
	)
	_check(scene.process_mode == Node.PROCESS_MODE_INHERIT, "which runs again")
	_check(dm.turn_count == turns + 1, "for the turn it takes")
	_check(
		messages.size() == 1 and messages[0].contains(tr("OBJECT_RUNE_STONE_NAME")),
		"the map says what was used (%s)" % [messages]
	)

	print("[in the middle of a step, and on a narrow bridge]")
	turns = dm.turn_count
	player._busy = true
	_reopen().use_object(&"rune_stone")
	_check(dm.turn_count == turns, "during a step, the turn waits")
	player._busy = false
	dm.advance_turn()  # the step's own
	_check(dm.turn_count == turns + 2, "...and follows the step's own")
	GameSession.add_object(&"rune_stone", 1)
	turns = dm.turn_count
	player.lock_input(&"bridge")
	_reopen().use_object(&"rune_stone")
	player.unlock_input(&"bridge")
	_check(dm.turn_count == turns, "on a narrow bridge, the bridge sets the turns")

	print("[poison above PSY 40]")
	screen = _reopen()
	player.affliction.add_poison(3, 1)
	GameSession.psy_score = 41
	turns = dm.turn_count
	messages.clear()
	outcome = screen.use_object(&"tea_drop")
	var warning := tr("UI_PSY_POISON_FORBIDS")
	_check(outcome == Objects.Outcome.REFUSED, "PSY 41, poisoned: refused")
	_check(dm.turn_count == turns and TransitionManager.is_screen_open(), "no turn, no closing")
	_check(GameSession.object_count(&"tea_drop") == 1, "nothing is spent")
	_check(screen.status_text() == warning, "the screen shows the warning")
	_check(messages == [warning], "and the dungeon posts it, as from the action menu")
	_check(player.affliction.has_poison(), "the poison stays")
	screen.poisoned = true
	screen.refresh()
	_check(screen.is_forbidden(), "PSY 41, poisoned: the screen itself is shut")
	_check(screen.find_child("Refusal", true, false) != null, "and shows the warning instead")
	screen.poisoned = false
	GameSession.psy_score = 40
	screen.refresh()
	_check(not screen.is_forbidden(), "PSY 40: the screen opens again")
	outcome = screen.use_object(&"tea_drop")
	_check(outcome == Objects.Outcome.USED, "PSY 40: the tea drop is used")
	_check(not player.affliction.has_poison(), "and cures the poison")
	_check(not GameSession.has_object(&"tea_drop"), "the last one is gone")
	screen = _reopen()
	_check(not screen.use_buttons.has(&"tea_drop"), "and off the list")

	print("[closing]")
	screen._unhandled_input(_cancel())
	await get_tree().process_frame
	_check(not TransitionManager.is_screen_open(), "cancel closes it")
	_check(TransitionManager.is_paused(), "cancel goes back to the pause")
	await get_tree().process_frame
	var back_menu = TransitionManager._pause.get_child(0) if TransitionManager.is_paused() else null
	_check(back_menu != null and back_menu.buttons[&"objects"].has_focus(), "the cursor on Objects")
	_check(TransitionManager.toggle_pause() and not TransitionManager.is_paused(), "Escape resumes")
	_check(scene.process_mode == Node.PROCESS_MODE_INHERIT, "and the dungeon goes on")
	_check(TransitionManager.open_objects() != null, "it opens while exploring")
	TransitionManager.close_screen()
	GameSession.inventory.clear()
	GameSession.psy_score = 0
	_finish()


## The Objects screen again, from the pause.
func _reopen():
	TransitionManager.open_pause().buttons[&"objects"].pressed.emit()
	return TransitionManager._screen_layer.get_child(0)


func _cancel() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	return event


func _texts(node: Node) -> Array:
	var out: Array = []
	for l in node.find_children("*", "Label", true, false):
		out.append(l.text)
	return out


func _open_screen():
	for layer in get_tree().root.get_children():
		if layer is CanvasLayer:
			for child in layer.get_children():
				if child.get_script() == ObjectsScreen:
					return child
	return null
