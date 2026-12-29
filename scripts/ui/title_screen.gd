## The title screen, where boot leads. Continue the saved game, start a new one, change the
## settings, or quit; and, for development, the test scenarios. The settings open over it, and a
## new language there writes its entries again ([constant NOTIFICATION_TRANSLATION_CHANGED]).
##
## The design doc's "User Interface" names a title screen and gives no more; its drafts imagine
## several save slots, with and without a shared encyclopaedia. There is one slot for now, the one
## [SaveSystem] writes. A new game has no personality quiz yet: its duo is the one picked on the
## scenario picker, ravbak and razél unless changed.
##
## Built in code, like the other screens with no art. No `class_name` (the CLI class-cache trap).
extends Control

const StartingDuo := preload("res://scripts/exploration/starting_duo.gd")
const WORLD_MAP := "res://scenes/ui/world_map.tscn"
const DevKeys := preload("res://scripts/ui/dev_keys.gd")
const SCENARIO_SELECT := TransitionManager.SCENARIO_PICKER

## The entries, by id, so a check can press them.
var buttons: Dictionary = {}
## Each entry's translation key, to write it again in a new language.
var _keys: Dictionary = {}
var _title: Label

var _status: Label
## A new game over an existing save waits for a second press.
var _overwrite_asked := false


func _ready() -> void:
	TransitionManager.request_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

	_title = Label.new()
	_title.text = tr("UI_TITLE_GAME")
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 40)
	box.add_child(_title)

	var has_save := SaveSystem.has_save()
	_add(box, &"continue", "UI_TITLE_CONTINUE", continue_game).disabled = not has_save
	_add(box, &"new_game", "UI_TITLE_NEW_GAME", new_game)
	# The dev scenario picker sets PSY, rivals and the encyclopaedia at will: a debug build only.
	if DevKeys.enabled() and ResourceLoader.exists(SCENARIO_SELECT):
		_add(box, &"scenarios", "UI_TITLE_SCENARIOS", _open_scenarios)
	_add(box, &"settings", "UI_PAUSE_SETTINGS", func() -> void: TransitionManager.open_settings())
	_add(box, &"quit", "UI_TITLE_QUIT", func() -> void: get_tree().quit())

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(360, 0)
	box.add_child(_status)
	buttons[&"continue" if has_save else &"new_game"].grab_focus.call_deferred()


func _add(box: VBoxContainer, id: StringName, key: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = tr(key)
	button.custom_minimum_size = Vector2(320, 40)
	button.pressed.connect(action)
	box.add_child(button)
	buttons[id] = button
	_keys[id] = key
	return button


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _title != null:
		_title.text = tr("UI_TITLE_GAME")
		for id in buttons:
			buttons[id].text = tr(_keys[id])


## Loads the save and goes to the world map.
func continue_game() -> void:
	GameSession.reset()
	if not SaveSystem.load_game():
		_status.text = tr("UI_TITLE_LOAD_FAILED")
		return
	GameSession.world_run = true
	TransitionManager.change_scene(WORLD_MAP)


## Starts a new game and saves it at once. Over an existing save, the first press only warns.
func new_game() -> void:
	if SaveSystem.has_save() and not _overwrite_asked:
		_overwrite_asked = true
		_status.text = tr("UI_TITLE_OVERWRITE")
		return
	GameSession.reset()
	GameSession.main_character = StartingDuo.main_species
	GameSession.teammate = StartingDuo.teammate_species
	GameSession.world_run = true
	SaveSystem.save_game()
	TransitionManager.change_scene(WORLD_MAP)


func _open_scenarios() -> void:
	TransitionManager.change_scene(SCENARIO_SELECT)
