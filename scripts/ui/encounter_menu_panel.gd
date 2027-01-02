## The encounter's bottom panel: the prompt, the action bar, the sub-choice list with the sortings
## over it, and the description line.
##
## Purely a WIDGET. It knows nothing of individuals, abilities or the [EncounterManager] — you
## ask it to show a button and call back when pressed. WHICH buttons, and which targets,
## stays in the encounter UI where it is coupled to the state of the encounter, and that is
## where it belongs.
##
## No `class_name`: preloaded instead, for the reason in CLAUDE.md.
extends RefCounted

## Energy icons for ability buttons. A DIFFERENT set from the turn order's, which answers
## a different reading need.
const ENERGY_ICONS := {
	GameEnums.Energy.HEAT: "res://assets/sprites/ui/weaknesses/heat.png",
	GameEnums.Energy.FLUID: "res://assets/sprites/ui/weaknesses/fluid.png",
	GameEnums.Energy.CRYSTAL: "res://assets/sprites/ui/weaknesses/crystal.png",
	GameEnums.Energy.ARCANE: "res://assets/sprites/ui/weaknesses/arcane.png",
	GameEnums.Energy.TOXIC: "res://assets/sprites/ui/weaknesses/toxic.png",
}

## Background of the option that has the focus or the mouse, by energy: the hue of its icon, dark
## enough for the light text over it.
const ENERGY_COLORS := {
	GameEnums.Energy.HEAT: Color(0.66, 0.17, 0.08),
	GameEnums.Energy.FLUID: Color(0.56, 0.34, 0.04),
	GameEnums.Energy.CRYSTAL: Color(0.05, 0.42, 0.45),
	GameEnums.Energy.ARCANE: Color(0.50, 0.17, 0.52),
	GameEnums.Energy.TOXIC: Color(0.13, 0.42, 0.15),
}
## How much darker it is on an option that cannot be played, and that option's greyed text, lighter
## than at rest so that it can be read over the colour.
const DISABLED_DARKENING := 0.5
const DISABLED_TEXT := Color(0.6, 0.6, 0.6)
## The same for a sorting that has no energy, the background of a sorting at rest, and the frame of
## whatever has the focus.
const COLOR_NEUTRAL := Color(0.30, 0.30, 0.35)
const COLOR_IDLE_FILTER := Color(0.10, 0.10, 0.12)
const COLOR_FOCUS := Color(0.9, 0.9, 0.9)

## Text size of the sortings, smaller than the list they sort.
const FILTER_FONT_SIZE := 13
## The least height of a sorted list, which keeps the panel resting on the bottom of the screen
## whatever its length: the sortings over it then stay put.
const SORTED_LIST_HEIGHT := 150.0

## Maximum width of an energy icon on a button, in pixels.
const ICON_WIDTH := 22

var _prompt: Label
var _description: Label
var _action_bar: HBoxContainer
var _filters: HFlowContainer
var _options: VBoxContainer
## The sorting in force, among the buttons of [member _filters].
var _current_filter: Button


func _init(
	prompt: Label,
	description: Label,
	action_bar: HBoxContainer,
	filters: HFlowContainer,
	options: VBoxContainer
) -> void:
	_prompt = prompt
	_description = description
	_action_bar = action_bar
	_filters = filters
	_options = options


func set_prompt(text: String) -> void:
	_prompt.text = text


func set_description(text: String) -> void:
	_description.text = text
	_description.visible = text != ""


func show_bar(visible: bool) -> void:
	_action_bar.visible = visible


## Empties the panel completely: no prompt, no buttons, no description.
func clear() -> void:
	_action_bar.visible = false
	_description.visible = false
	_prompt.text = ""
	clear_bar()
	clear_options()


## Switches to a vertical list of sub-choices, replacing the action bar — which has no room
## for a dozen abilities side by side.
func begin_submenu() -> void:
	clear_options()
	clear_bar()
	_action_bar.visible = false
	set_description("")


func clear_options() -> void:
	for box in [_options, _filters]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_filters.visible = false
	_current_filter = null
	_options.custom_minimum_size.y = 0.0


func clear_bar() -> void:
	for c in _action_bar.get_children():
		_action_bar.remove_child(c)
		c.queue_free()


func add_option(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(on_press)
	_options.add_child(b)
	return b


## An option whose `description` shows under the prompt while the button has the focus or the mouse.
func add_described_option(text: String, description: String, on_press: Callable) -> Button:
	var b := add_option(text, on_press)
	b.focus_entered.connect(func(): set_description(description))
	b.mouse_entered.connect(func(): set_description(description))
	return b


## A button on the action bar. Greyed but ALWAYS visible when unavailable:
## « Unusable actions remain visible in the list, but greyed ».
func add_bar_action(text: String, enabled: bool, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text.to_upper()  # a visual choice, not part of the translated string
	b.flat = true
	b.disabled = not enabled
	b.pressed.connect(on_press)
	_action_bar.add_child(b)
	return b


## Moves a button to the front of the bar. The "…" action only appears when nothing else
## is playable, and the doc wants it FIRST — hence moving it after the fact.
func move_bar_action_first(btn: Button) -> void:
	_action_bar.move_child(btn, 0)


## Tumult: each action is where another should be.
func reverse_bar() -> void:
	for c in _action_bar.get_children():
		_action_bar.move_child(c, 0)


## First clickable button on the BAR, as opposed to the sub-choice list.
func first_enabled_bar_action() -> Button:
	return first_enabled(_action_bar)


func set_energy_icon(btn: Button, energy: GameEnums.Energy) -> void:
	if ENERGY_ICONS.has(energy):
		btn.icon = load(ENERGY_ICONS[energy])
		btn.add_theme_constant_override("icon_max_width", ICON_WIDTH)


## Marks an option as being of this energy: its icon, and its background while the option has the
## focus or the mouse ("Selection background colour is defined by the preselected Ability's
## energy"). Without an energy of its own it keeps the ordinary look.
func set_energy(btn: Button, energy: GameEnums.Energy) -> void:
	set_energy_icon(btn, energy)
	if ENERGY_COLORS.has(energy):
		_set_selection_color(btn, ENERGY_COLORS[energy])


func _set_selection_color(btn: Button, color: Color) -> void:
	var lit := _box(color)
	for state in ["hover", "pressed", "hover_pressed"]:
		btn.add_theme_stylebox_override(state, lit)
	# A greyed option may have the focus or the mouse too, and has no look of its own for either.
	var dim := color.darkened(DISABLED_DARKENING)
	btn.focus_entered.connect(
		func():
			# Drawn over the button's own box and under its text.
			btn.add_theme_stylebox_override("focus", _box(dim if btn.disabled else color, true))
			btn.add_theme_color_override("font_disabled_color", DISABLED_TEXT)
	)
	btn.focus_exited.connect(func(): btn.remove_theme_color_override("font_disabled_color"))
	btn.mouse_entered.connect(
		func():
			btn.add_theme_stylebox_override("disabled", _box(dim))
			btn.add_theme_color_override("font_disabled_color", DISABLED_TEXT)
	)
	btn.mouse_exited.connect(
		func():
			btn.remove_theme_stylebox_override("disabled")
			btn.remove_theme_color_override("font_disabled_color")
	)


func _box(color: Color, framed := false) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(3)
	box.set_content_margin_all(4)
	if framed:
		box.border_color = COLOR_FOCUS
		box.set_border_width_all(2)
	return box


# --- The sortings of a list ---


## One sorting over the list: its icon if it is an energy, its `text` otherwise. `name` shows in
## the description line, which is where an icon says what it is. `current` is the one in force.
func add_filter(
	text: String, energy: GameEnums.Energy, name: String, current: bool, on_press: Callable
) -> Button:
	var b := Button.new()
	b.add_theme_font_size_override("font_size", FILTER_FONT_SIZE)
	var color: Color = ENERGY_COLORS.get(energy, COLOR_NEUTRAL)
	if ENERGY_ICONS.has(energy):
		set_energy_icon(b, energy)
	else:
		b.text = text
	_set_selection_color(b, color)
	# Opaque, unlike a list's options: a long list lifts the sortings over the rivals' artwork.
	b.add_theme_stylebox_override("normal", _box(color if current else COLOR_IDLE_FILTER))
	if current:
		_current_filter = b
	b.focus_entered.connect(func(): set_description(name))
	b.mouse_entered.connect(func(): set_description(name))
	b.pressed.connect(on_press)
	_filters.add_child(b)
	_filters.visible = true
	return b


## A line in the list that is no option.
func add_note(text: String) -> void:
	var note := Label.new()
	note.text = text
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_options.add_child(note)


## Once the list is complete: gives it the height of `rows` options even when a sorting leaves
## fewer, and links it to the sortings for the keyboard. Up from the first option goes to the
## sorting in force, left and right go round the sortings, down comes back to the list.
func finish_sorted_list(rows: int) -> void:
	var filters := _filters.get_children()
	var options := _options.get_children().filter(func(c): return c is Button)
	var row_height: float = options[-1].get_combined_minimum_size().y
	var gap := _options.get_theme_constant("separation")
	_options.custom_minimum_size.y = maxf(rows * (row_height + gap) - gap, SORTED_LIST_HEIGHT)
	options[0].focus_neighbor_top = options[0].get_path_to(_current_filter)
	for i in filters.size():
		var b: Button = filters[i]
		b.focus_neighbor_left = b.get_path_to(filters[i - 1])
		b.focus_neighbor_right = b.get_path_to(filters[(i + 1) % filters.size()])
		b.focus_neighbor_top = b.get_path_to(b)
		b.focus_neighbor_bottom = b.get_path_to(options[0])


func focus_current_filter() -> void:
	_current_filter.grab_focus()


func focus_first_option() -> void:
	var first := first_enabled(_options)
	if first:
		first.grab_focus()


## First clickable button in a container, or null if there is none.
func first_enabled(container: Node) -> Button:
	for c in container.get_children():
		if c is Button and not c.disabled:
			return c
	return null
