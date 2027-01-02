## The save slots, to load a game (from the title screen) or to save the one being played (from the
## world map). The design doc's "Save": the three slots that share an encyclopaedia fill the upper
## half, the three that keep their own the lower half, and the autosave stands on the side, lined up
## with the group its game belongs to, or half-way when it is in neither yet.
##
## Saving over a game asks for a second press. A slot of the other group is greyed: a game stays in
## its own ([method SaveSystem.can_save_to]).
##
## Built in code, like the other screens with no art. No `class_name` (the CLI class-cache trap):
## preloaded.
extends "res://scripts/ui/menu_screen.gd"

## A slot was chosen to be loaded.
signal load_chosen(slot: StringName)

const SLOT_SIZE := Vector2(220, 130)

## Set before it enters the tree: to save the game being played, rather than load one.
var saving := false

## The slots, by id, and `back`, so a check can press them.
var buttons: Dictionary = {}

var _status: Label
## The slot a second press would save over.
var _overwrite := &""


func _ready() -> void:
	title_key = "UI_SAVES_TITLE_SAVE" if saving else "UI_SAVES_TITLE_LOAD"
	super()


## The group the autosave lines up with: the played game's when saving, its own when loading.
func autosave_group() -> StringName:
	if saving:
		return GameSession.save_group
	return SaveSystem.summary(SaveSystem.AUTOSAVE).get("group", SaveSystem.GROUP_NONE)


func _build_body(box: VBoxContainer) -> void:
	buttons.clear()
	_overwrite = &""
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.add_theme_constant_override("separation", 60)
	box.add_child(columns)
	var halves := VBoxContainer.new()
	columns.add_child(halves)
	halves.add_child(_half(SaveSystem.GROUP_SHARED, "UI_SAVES_SHARED"))
	halves.add_child(_half(SaveSystem.GROUP_SEPARATE, "UI_SAVES_SEPARATE"))
	columns.add_child(_side(autosave_group()))

	_status = label("", 15)
	_status.name = "Status"
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_status)
	var back := Button.new()
	back.text = tr("UI_SETTINGS_BACK")
	back.custom_minimum_size = Vector2(200, 36)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(close)
	box.add_child(back)
	buttons[&"back"] = back
	focus_later(_first_usable())


## Half of the screen: a group's name over its three slots.
func _half(group: StringName, key: String) -> Control:
	var half := _centred_column()
	half.add_child(label(tr(key), 18))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	half.add_child(row)
	for slot in SaveSystem.slots_of(group):
		row.add_child(_slot(slot, tr("UI_SAVES_SLOT") % String(slot).get_slice("_", 1).to_int()))
	return half


## The autosave in the upper half, the lower one, or between the two.
func _side(group: StringName) -> Control:
	var side := VBoxContainer.new()
	var autosave := _centred_column()
	autosave.add_child(label(tr("UI_SAVES_AUTOSAVE"), 18))
	autosave.add_child(_slot(SaveSystem.AUTOSAVE, ""))
	if group == SaveSystem.GROUP_SEPARATE:
		side.add_child(_centred_column())
	side.add_child(autosave)
	if group == SaveSystem.GROUP_SHARED:
		side.add_child(_centred_column())
	return side


func _centred_column() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 1.0
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 8)
	return column


func _slot(slot: StringName, heading: String) -> Button:
	var game := SaveSystem.summary(slot)
	var button := Button.new()
	button.custom_minimum_size = SLOT_SIZE
	button.text = "\n".join([heading, _describe(slot, game)]).strip_edges()
	button.disabled = not (SaveSystem.can_save_to(slot) if saving else not game.is_empty())
	if button.disabled:
		button.focus_mode = Control.FOCUS_NONE  # the arrows skip what cannot be chosen
	button.pressed.connect(_choose.bind(slot))
	buttons[slot] = button
	return button


## The duo and the date of a save, or that there is none.
func _describe(slot: StringName, game: Dictionary) -> String:
	if game.is_empty():
		# A file that cannot be read is not an empty slot: saving there would lose it.
		return tr("UI_SAVES_UNREADABLE" if SaveSystem.has_save(slot) else "UI_SAVES_EMPTY")
	var duo: Array[String] = []
	for id in [game["main_character"], game["teammate"]]:
		var species: SpeciesData = GameData.species(id)
		if species != null:
			duo.append(tr(species.name_key()))
	var lines := [tr("UI_SAVES_DUO") % duo if duo.size() == 2 else "".join(duo)]
	if game["saved_at"] > 0:
		lines.append(_date(game["saved_at"]))
	return "\n".join(lines)


## A date and time in the player's own time zone.
func _date(unix: int) -> String:
	var bias: int = Time.get_time_zone_from_system()["bias"]
	var at := Time.get_datetime_dict_from_unix_time(unix + bias * 60)
	return (
		tr("UI_SAVES_DATE")
		. format(
			{
				"day": "%02d" % at["day"],
				"month": "%02d" % at["month"],
				"year": at["year"],
				"hour": "%02d" % at["hour"],
				"minute": "%02d" % at["minute"],
			}
		)
	)


func _first_usable() -> Button:
	for slot in buttons:
		if not buttons[slot].disabled:
			return buttons[slot]
	return buttons[&"back"]


func _choose(slot: StringName) -> void:
	if not saving:
		load_chosen.emit(slot)
		return
	if SaveSystem.has_save(slot) and _overwrite != slot:
		_overwrite = slot
		_status.text = tr("UI_SAVES_OVERWRITE")
		return
	var error := SaveSystem.save_to(slot)
	refresh()
	_status.text = tr("UI_SAVES_DONE" if error == OK else "UI_SAVES_FAILED")
	focus_later(buttons[slot])
