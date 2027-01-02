## The title screen, where boot leads. Continue the autosaved game, load one from a slot, start a
## new one, change the settings, or quit; and, for development, the test scenarios. The settings and
## the slots open over it, and a new language writes its entries again
## ([constant NOTIFICATION_TRANSLATION_CHANGED]).
##
## Once a game shares its encyclopaedia, a new one is asked whether to play with it (design doc,
## "Save"). A new game has no personality quiz yet: its duo is the one picked on the scenario
## picker, ravbak and razél unless changed.
##
## Built in code, like the other screens with no art. No `class_name` (the CLI class-cache trap).
extends Control

const StartingDuo := preload("res://scripts/exploration/starting_duo.gd")
const WORLD_MAP := "res://scenes/ui/world_map.tscn"
const SaveSlotsScreen := preload("res://scripts/ui/save_slots_screen.gd")
const DevKeys := preload("res://scripts/ui/dev_keys.gd")
const SCENARIO_SELECT := TransitionManager.SCENARIO_PICKER

## The entries, by id, so a check can press them.
var buttons: Dictionary = {}
## Each entry's translation key, to write it again in a new language.
var _keys: Dictionary = {}
var _title: Label
var _entries: VBoxContainer
## The question a new game asks once an encyclopaedia is shared.
var _share: VBoxContainer
var _share_text: Label

var _status: Label
## A new game over the autosave waits for a second press.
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

	_entries = _column(box)
	var has_save := SaveSystem.has_save()
	_add(_entries, &"continue", "UI_TITLE_CONTINUE", continue_game).disabled = not has_save
	var saved := SaveSystem.has_any_save()
	_add(_entries, &"load", "UI_TITLE_LOAD", open_slots).disabled = not saved
	_add(_entries, &"new_game", "UI_TITLE_NEW_GAME", new_game)
	# The dev scenario picker sets PSY, rivals and the encyclopaedia at will: a debug build only.
	if DevKeys.enabled() and ResourceLoader.exists(SCENARIO_SELECT):
		_add(_entries, &"scenarios", "UI_TITLE_SCENARIOS", _open_scenarios)
	_add(
		_entries,
		&"settings",
		"UI_PAUSE_SETTINGS",
		func() -> void: TransitionManager.open_settings()
	)
	_add(_entries, &"quit", "UI_TITLE_QUIT", func() -> void: get_tree().quit())

	_share = _column(box)
	_share.visible = false
	_share_text = _paragraph()
	_share_text.text = tr("UI_TITLE_SHARE")
	_share.add_child(_share_text)
	var shared := start.bind(SaveSystem.GROUP_SHARED)
	_add(_share, &"share_yes", "UI_TITLE_SHARE_YES", shared)
	_add(_share, &"share_no", "UI_TITLE_SHARE_NO", start.bind(SaveSystem.GROUP_SEPARATE))
	_add(_share, &"share_cancel", "UI_TITLE_SHARE_CANCEL", _ask_sharing.bind(false))

	_status = _paragraph()
	box.add_child(_status)
	buttons[&"continue" if has_save else &"new_game"].grab_focus.call_deferred()


func _column(box: VBoxContainer) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	box.add_child(column)
	return column


func _paragraph() -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(360, 0)
	return label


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
		_share_text.text = tr("UI_TITLE_SHARE")
		for id in buttons:
			buttons[id].text = tr(_keys[id])


## Loads the autosave and goes to the world map.
func continue_game() -> void:
	load_slot(SaveSystem.AUTOSAVE)


## The save slots, to load one of them.
func open_slots() -> void:
	var screen: Control = TransitionManager.open_screen(SaveSlotsScreen.new())
	if screen != null:
		screen.load_chosen.connect(load_slot)


## Loads a slot and goes to the world map.
func load_slot(slot: StringName) -> void:
	TransitionManager.close_screen()
	GameSession.reset()
	if not SaveSystem.load_game(slot):
		_status.text = tr("UI_TITLE_LOAD_FAILED")
		return
	GameSession.world_run = true
	TransitionManager.change_scene(WORLD_MAP)


## Starts a new game. Over an autosave, the first press only warns: the new game takes its place.
## When games share an encyclopaedia, the player is asked whether this one joins them.
func new_game() -> void:
	if SaveSystem.has_save() and not _overwrite_asked:
		_overwrite_asked = true
		_status.text = tr("UI_TITLE_OVERWRITE")
		return
	_status.text = ""
	if SaveSystem.has_shared_game():
		_ask_sharing(true)
	else:
		start(SaveSystem.GROUP_NONE)


func _ask_sharing(asking: bool) -> void:
	_entries.visible = not asking
	_share.visible = asking
	buttons[&"share_yes" if asking else &"new_game"].grab_focus()


## Starts a new game in a group of save slots, or in neither yet, and saves it at once.
func start(group: StringName) -> void:
	GameSession.reset()
	GameSession.save_group = group
	if group == SaveSystem.GROUP_SHARED:
		SaveSystem.load_shared_encyclopaedia()
	GameSession.main_character = StartingDuo.main_species
	GameSession.teammate = StartingDuo.teammate_species
	GameSession.world_run = true
	SaveSystem.save_game()
	TransitionManager.change_scene(WORLD_MAP)


func _open_scenarios() -> void:
	TransitionManager.change_scene(SCENARIO_SELECT)
