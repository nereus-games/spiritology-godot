## What the plain full screens opened over the game share: the objects, settings, team and
## dungeon map screens. A dark background, a title, a body the screen fills, a hint line at the
## bottom; cancel (or the key that opened it, [member close_action]) closes it.
##
## [TransitionManager] opens them ([method TransitionManager.open_screen]) over what is on screen,
## which pauses beneath, and frees them on [signal closed].
##
## The views the PSY ladder shuts (the doc's "User Interface": above PSY 40 a poisoned player
## cannot view the map, the encyclopaedia or the team) set [member poison_gated]: they ask
## [method GameSession.psy_forbids_while_poisoned] on opening and show the warning instead of
## their content.
##
## Built in code, like the other screens with no art. No `class_name` (the CLI class-cache trap):
## the screens inherit it by path.
extends Control

signal closed

## Set by the screen before [method _ready]: its title, and whether poison can shut it.
var title_key := ""
var poison_gated := false
## An input action that closes the screen besides cancel: the key that opened it.
var close_action := &""

## Whether the player is poisoned. Left unset, it is read from the exploration actor, if there is
## one; set directly by checks.
var poisoned := false

var _body: VBoxContainer
var _hint: Label
var _title: Label


func _ready() -> void:
	TransitionManager.request_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.07, 0.07, 0.1)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 28)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 26)
	column.add_child(_title)

	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 8)
	column.add_child(_body)

	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", Color(0.55, 0.58, 0.65))
	column.add_child(_hint)

	if not poisoned:
		poisoned = player_poisoned(get_tree())
	refresh()


## Builds the content again, from the title down: after a change, or a new language.
func refresh() -> void:
	_title.text = tr(title_key)
	_hint.text = tr("UI_MENU_HINT_BACK")
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	if is_forbidden():
		_show_refusal()
	else:
		_build_body(_body)


## True when the PSY ladder keeps this view shut right now.
func is_forbidden() -> bool:
	return poison_gated and GameSession.psy_forbids_while_poisoned(poisoned)


## Whether the player in the dungeon is poisoned; false when there is no dungeon.
static func player_poisoned(tree: SceneTree) -> bool:
	var pl := tree.get_first_node_in_group("player")
	var aff = pl.get("affliction") if pl != null else null
	return aff != null and aff.has_poison()


## Filled by each screen.
func _build_body(_box: VBoxContainer) -> void:
	pass


func _show_refusal() -> void:
	var warning := Label.new()
	warning.name = "Refusal"
	warning.text = tr("UI_PSY_POISON_FORBIDS_VIEW")
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(warning)


## A plain label, the size given, for the screens' rows.
static func label(text: String, font_size := 16, color := Color(0.88, 0.88, 0.92)) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


## Gives `control` the focus once the frame's changes are done, unless it was taken away since
## (by [method refresh], which builds everything again).
static func focus_later(control: Control) -> void:
	var grab := func() -> void:
		if is_instance_valid(control) and control.is_inside_tree():
			control.grab_focus()
	grab.call_deferred()


func close() -> void:
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if (
		event.is_action_pressed("ui_cancel")
		or (close_action != &"" and event.is_action_pressed(close_action))
	):
		close()
		get_viewport().set_input_as_handled()
