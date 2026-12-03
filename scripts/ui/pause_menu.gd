## The pause menu, over the map or an encounter (design doc, "User Interface"): while exploring,
## Encyclopaedia, Objects, Settings and Leave The Gloom; in an encounter, Monstropaedia, Settings
## and Leave The Gloom. Opened and closed by [TransitionManager], on the `pause` key or a MENU
## button.
##
## While exploring, the team view and the dungeon map are listed too, between the encyclopaedia
## and the objects: the doc's UI page forbids viewing them under poison, so they are views, and
## the pause is where the other views are. Each of these entries closes the pause and opens its
## screen ([method TransitionManager.open_screen]). The Monstropaedia is read as the encyclopaedia,
## which it is a view of. Leaving asks once more, since what happened in the dungeon since it was
## entered is not kept.
##
## Built in code, like the other screens with no art. No `class_name` (the CLI class-cache trap):
## preloaded.
extends Control

signal resumed
signal encyclopaedia_chosen
## An entry leading to a screen: `objects`, `settings`, `team` or `map`.
signal screen_chosen(id: StringName)
signal leave_chosen

## Set before it enters the tree: the encounter's entries rather than the map's.
var in_encounter := false

## The entries, by id, so a check can press them.
var buttons: Dictionary = {}

var _box: VBoxContainer
var _confirm: VBoxContainer


func _ready() -> void:
	# Under a CanvasLayer the anchors alone leave the menu with no size: the offsets go too.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	center.add_child(column)

	var title := Label.new()
	title.text = tr("UI_PAUSE_TITLE")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 8)
	column.add_child(_box)
	_add(&"resume", "UI_PAUSE_RESUME", func() -> void: resumed.emit())
	# Not listed until the duo holds it (GameSession.KEY_ITEM_ENCYCLOPAEDIA).
	if GameSession.has_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA):
		_add(
			&"encyclopaedia", "UI_ACTION_ENCYCLOPAEDIA", func() -> void: encyclopaedia_chosen.emit()
		)
	if not in_encounter:
		_add(&"team", "UI_PAUSE_TEAM", screen_chosen.emit.bind(&"team"))
		_add(&"map", "UI_PAUSE_MAP", screen_chosen.emit.bind(&"map"))
		_add(&"objects", "UI_PAUSE_OBJECTS", screen_chosen.emit.bind(&"objects"))
	_add(&"settings", "UI_PAUSE_SETTINGS", screen_chosen.emit.bind(&"settings"))
	_add(&"leave", "UI_PAUSE_LEAVE", _ask_leave)

	_confirm = VBoxContainer.new()
	_confirm.add_theme_constant_override("separation", 8)
	_confirm.visible = false
	column.add_child(_confirm)
	var warning := Label.new()
	# A test scenario is never saved: only a game from the world map has something to lose.
	warning.text = tr(
		"UI_PAUSE_LEAVE_WARNING" if GameSession.world_run else "UI_PAUSE_LEAVE_WARNING_TEST"
	)
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning.custom_minimum_size = Vector2(420, 0)
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm.add_child(warning)
	buttons[&"leave_yes"] = _button("UI_PAUSE_LEAVE_YES", func() -> void: leave_chosen.emit())
	buttons[&"leave_no"] = _button("UI_PAUSE_LEAVE_NO", _cancel_leave)
	_confirm.add_child(buttons[&"leave_yes"])
	_confirm.add_child(buttons[&"leave_no"])
	buttons[&"resume"].grab_focus.call_deferred()


func _add(id: StringName, key: String, action: Callable, enabled := true) -> void:
	var button := _button(key, action)
	button.disabled = not enabled
	if not enabled:
		button.focus_mode = Control.FOCUS_NONE  # the arrows skip what cannot be chosen
	_box.add_child(button)
	buttons[id] = button


func _button(key: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = tr(key)
	button.custom_minimum_size = Vector2(320, 36)
	if action.is_valid():
		button.pressed.connect(action)
	return button


func _ask_leave() -> void:
	_box.visible = false
	_confirm.visible = true
	buttons[&"leave_no"].grab_focus()


func _cancel_leave() -> void:
	_confirm.visible = false
	_box.visible = true
	buttons[&"leave"].grab_focus()
