## Headless check of the ability list: its sortings with the mouse and with the keyboard alone, the
## colour of the option that has the focus, and the costs its labels give.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_sorting_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const AbilityFilter := preload("res://scripts/ui/encounter_ability_filter.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const MenuPanel := preload("res://scripts/ui/encounter_menu_panel.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const ABILITY_DIR := "res://data/abilities/"
## One ability at least per energy, a Random and a Variable one, and no ETH loss.
const REPERTOIRE: Array[StringName] = [
	&"altruism",
	&"anti_stress",
	&"deflection",
	&"thermal_beam",
	&"hardening",
	&"caustic_wave",
	&"hyping_up",
]
## The least contrast of a text with its background: WCAG's figure for ordinary text, and the one
## for large text or parts of an interface, which a greyed option is held to.
const CONTRAST := 4.5
const CONTRAST_GREYED := 3.0

var _ui
var _m: EncounterManager
var _who: EncounterIndividual


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1280, 720)
	GameSession.reset()
	GameSession.add_object(&"notice", 1)
	_check_tags()
	_ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(_ui)
	_ui.begin([&"ravbak", &"razel"], [&"kalilk", &"skorpis"], {}, [], 5)
	for i in 120:
		await get_tree().process_frame
		if _ui._acting_individual != null:
			break
	_m = _ui._manager
	_who = _ui._acting_individual
	_who.ability_ids.assign(REPERTOIRE)
	_who.eth = _who.max_eth
	_check_labels()
	_check_sortings()
	await _check_right_now()
	_check_empty()
	await _check_layout()
	await _check_keyboard()
	_check_kept_and_dropped()
	_check_colors()
	_ui.queue_free()
	GameSession.reset()
	_finish()


func _ability(id: StringName) -> AbilityData:
	return load(ABILITY_DIR + "%s.tres" % id)


func _check_tags() -> void:
	print("[every tag in the data has its sorting]")
	var sorted: Array = AbilityFilter.UNSORTED_TAGS.duplicate()
	for tags in AbilityFilter.TAGS.values():
		sorted.append_array(tags)
	var used := {}
	for file in DirAccess.get_files_at(ABILITY_DIR):
		var ability = load(ABILITY_DIR + file)
		if ability is AbilityData:
			for tag in ability.tags:
				used[tag] = true
	var lost := used.keys().filter(func(tag): return not sorted.has(tag))
	_check(used.size() > 5 and lost.is_empty(), "no tag is left out %s" % [lost])
	var unknown := sorted.filter(func(tag): return not used.has(tag))
	_check(unknown.is_empty(), "no sorting looks for a tag nothing has %s" % [unknown])


func _check_labels() -> void:
	print("[what an ability costs]")
	var eth := "%s %d" % [tr("TERM_ETH"), _ability(&"altruism").eth_cost()]
	var object := tr("UI_ABILITY_COST_OBJECT")
	var once := tr("UI_ABILITY_SINGLE_USE")
	for expected in [
		[&"altruism", true, true, false],
		[&"anti_stress", false, true, false],
		[&"business_card", false, false, true],
		[&"sad_song", false, false, false],
	]:
		var label: String = _ui._actions.ability_label(_ability(expected[0]))
		_check(
			(
				label.contains(eth) == expected[1]
				and label.contains(object) == expected[2]
				and label.contains(once) == expected[3]
				and label.contains("—") == expected.slice(1).has(true)
			),
			label
		)


func _buttons(box: Node) -> Array:
	return box.get_children().filter(func(c): return c is Button and not c.is_queued_for_deletion())


func _filter_button(filter: AbilityFilter.Filter) -> Button:
	return _buttons(_ui._filters)[AbilityFilter.LABELS.keys().find(filter)]


func _sort_by(filter: AbilityFilter.Filter) -> void:
	_filter_button(filter).pressed.emit()


func _option(text: String) -> Button:
	for b in _buttons(_ui._options):
		if b.text == text:
			return b
	return null


## The abilities of the repertoire the list shows.
func _listed() -> Array:
	return REPERTOIRE.filter(
		func(id): return _option(_ui._actions.ability_label(_ability(id))) != null
	)


func _check_sortings() -> void:
	print("[the sortings]")
	_ui._actions.show_abilities(_who, _m)
	_check(_ui._filters.visible, "the sortings show over the abilities")
	_check(_buttons(_ui._filters).size() == 11, "eleven of them")
	_check(_listed().size() == REPERTOIRE.size(), "every ability is listed at first")
	_check(_option(tr("UI_SORT_RESET")) == null, "...with nothing to reset")
	for filter in AbilityFilter.ENERGIES:
		_sort_by(filter)
		var energy: GameEnums.Energy = AbilityFilter.ENERGIES[filter]
		var wanted := REPERTOIRE.filter(
			func(id): return _m.ability_energy(_ability(id), _who) == energy
		)
		_check(_listed() == wanted, "%s: %s" % [tr(AbilityFilter.LABELS[filter]), _listed()])
	var kinds := {
		AbilityFilter.Filter.DAMAGE: [&"thermal_beam", &"caustic_wave", &"hyping_up"],
		AbilityFilter.Filter.RECOVERY: [&"altruism", &"anti_stress"],
		AbilityFilter.Filter.ETH_LOSS: [],
		AbilityFilter.Filter.ALTERATIONS:
		[&"anti_stress", &"deflection", &"hardening", &"caustic_wave"],
		AbilityFilter.Filter.TALK: [&"hyping_up"],
	}
	for filter in kinds:
		_sort_by(filter)
		_check(_listed() == kinds[filter], "%s: %s" % [tr(AbilityFilter.LABELS[filter]), _listed()])
	_option(tr("UI_SORT_RESET")).pressed.emit()
	_check(_listed().size() == REPERTOIRE.size(), "the reset lists everything again")
	_check(_option(tr("UI_SORT_RESET")) == null, "...and goes away")


func _check_right_now() -> void:
	print("[Random and Variable, under the energy of the moment]")
	_m._round_energy = GameEnums.Energy.HEAT
	_who.override_weakness(GameEnums.Energy.CRYSTAL)
	_ui._actions.show_abilities(_who, _m)
	_sort_by(AbilityFilter.Filter.HEAT)
	_check(_listed() == [&"deflection", &"thermal_beam"], "Random on a Heat turn: %s" % [_listed()])
	_sort_by(AbilityFilter.Filter.CRYSTAL)
	_check(
		_listed() == [&"anti_stress", &"hardening"], "Variable, weak to Crystal: %s" % [_listed()]
	)
	_m._round_energy = GameEnums.Energy.TOXIC
	_sort_by(AbilityFilter.Filter.HEAT)
	_check(_listed() == [&"thermal_beam"], "Random on a Toxic turn: %s" % [_listed()])
	_who.reset_weakness()
	await get_tree().process_frame


func _check_empty() -> void:
	print("[a sorting with no ability]")
	_sort_by(AbilityFilter.Filter.ETH_LOSS)
	var notes: Array = _ui._options.get_children().filter(func(c): return c is Label)
	_check(notes.size() == 1 and notes[0].text == tr("UI_SORT_EMPTY"), "it says so")
	_check(_buttons(_ui._options).size() == 2, "the reset and Back are left")
	_option(tr("UI_ENCOUNTER_BACK")).pressed.emit()
	_check(_ui._action_bar.visible and not _ui._filters.visible, "Back leads to the action bar")


func _check_layout() -> void:
	print("[the room it takes]")
	_ui._actions.show_abilities(_who, _m)
	await _settle()
	var top: float = _ui._filters.global_position.y
	var height: float = _ui._filters.size.y
	_check(height < 40.0, "the sortings hold on one line (%.0f px)" % height)
	var moved := 0.0
	for filter in AbilityFilter.LABELS:
		_sort_by(filter)
		await _settle()
		moved = maxf(moved, absf(_ui._filters.global_position.y - top))
	_check(moved < 1.0, "...and stay put whatever the list (%.0f px)" % moved)
	_who.ability_ids.assign([&"altruism", &"anti_stress"])
	_ui._actions.show_abilities(_who, _m)
	await _settle()
	top = _ui._filters.global_position.y
	_sort_by(AbilityFilter.Filter.ARCANE)
	await _settle()
	_check(absf(_ui._filters.global_position.y - top) < 1.0, "...a short one too")
	_who.ability_ids.assign(REPERTOIRE)
	_ui._actions.show_actions(_who, _m)


func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


func _press(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		get_viewport().push_input(event)
	await _settle()


func _focused() -> Control:
	return get_viewport().gui_get_focus_owner()


func _check_keyboard() -> void:
	print("[the keyboard alone]")
	_ui._actions.show_abilities(_who, _m)
	await _settle()
	_check(_focused() == _buttons(_ui._options)[0], "the first ability has the focus")
	await _press(KEY_UP)
	_check(_focused() == _filter_button(AbilityFilter.Filter.ALL), "up: the sorting in force")
	await _press(KEY_RIGHT)
	_check(_focused() == _filter_button(AbilityFilter.Filter.ARCANE), "right: the next one")
	_check(
		_ui._description.text == tr("UI_SORT_BY") % tr("TERM_ENERGY_ARCANE"), "...which is named"
	)
	await _press(KEY_ENTER)
	_check(_listed() == [&"hyping_up"], "Enter sorts: %s" % [_listed()])
	_check(_focused() == _filter_button(AbilityFilter.Filter.ARCANE), "...and keeps its place")
	await _press(KEY_LEFT)
	await _press(KEY_LEFT)
	_check(_focused() == _filter_button(AbilityFilter.Filter.TALK), "left goes round to the last")
	await _press(KEY_DOWN)
	_check(_focused() == _buttons(_ui._options)[0], "down: the list")
	await _press(KEY_DOWN)
	_check(_focused() == _option(tr("UI_SORT_RESET")), "down again: the reset")
	await _press(KEY_ENTER)
	_check(_listed().size() == REPERTOIRE.size(), "Enter lists everything again")
	_check(_focused() == _filter_button(AbilityFilter.Filter.ALL), "...with the focus somewhere")


func _check_kept_and_dropped() -> void:
	print("[how long a sorting lasts]")
	_sort_by(AbilityFilter.Filter.RECOVERY)
	_option(_ui._actions.ability_label(_ability(&"altruism"))).pressed.emit()
	_check(not _ui._filters.visible, "a list of objects or targets has no sortings")
	_option(tr("UI_ENCOUNTER_BACK")).pressed.emit()
	_check(_listed() == [&"altruism", &"anti_stress"], "Back finds the abilities as sorted")
	_ui._actions.show_actions(_who, _m)
	_ui._actions.show_abilities(_who, _m)
	_check(_listed().size() == REPERTOIRE.size(), "from the action bar, everything is listed")


func _luminance(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return 0.2126 * linear.r + 0.7152 * linear.g + 0.0722 * linear.b


func _contrast(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _check_colors() -> void:
	print("[the selected ability takes its energy's colour]")
	var seen := {}
	for greyed in [false, true]:
		_who.eth = 0 if greyed else _who.max_eth
		_ui._actions.show_abilities(_who, _m)
		for id in REPERTOIRE:
			var ability := _ability(id)
			var energy := _m.ability_energy(ability, _who)
			var option := _option(_ui._actions.ability_label(ability))
			if option.disabled != greyed:
				continue
			option.grab_focus()
			option.mouse_entered.emit()
			var color: Color = MenuPanel.ENERGY_COLORS[energy]
			if greyed:
				color = color.darkened(MenuPanel.DISABLED_DARKENING)
			var focus = option.get_theme_stylebox("focus")
			var hover = option.get_theme_stylebox("disabled" if greyed else "hover")
			var right: bool = (
				focus is StyleBoxFlat and focus.bg_color == color and hover.bg_color == color
			)
			var least := CONTRAST_GREYED if greyed else CONTRAST
			var contrast := INF
			for state in (
				["font_disabled_color"]
				if greyed
				else ["font_focus_color", "font_hover_color", "font_pressed_color"]
			):
				contrast = minf(contrast, _contrast(option.get_theme_color(state), color))
			_check(
				right and contrast >= least,
				(
					"%s%s: its energy's colour, contrast %.1f"
					% [id, " greyed" if greyed else "", contrast]
				)
			)
			seen[[energy, greyed]] = true
	_check(
		GameEnums.ELEMENTS.all(func(e): return seen.has([e, false])), "the five energies were seen"
	)
