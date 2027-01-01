@tool
## The add-on's panel: which dungeon, what is shown of it, the tools on its blocks, and what the
## validator says. It only holds controls and says what was asked through its signals; the plugin
## does it.
extends ScrollContainer

signal open_requested(slug: StringName)
signal map_requested(slug: StringName)
signal play_requested(slug: StringName)
signal rebuild_requested
## A checkbox of the view changed: the settings are in the view already.
signal view_changed
signal picking_toggled(on: bool)
signal hide_requested
signal copy_requested
signal restore_requested
signal issue_pressed(tile)

const Texts := preload("res://addons/dungeon_blockout/texts.gd")
const View := preload("res://addons/dungeon_blockout/blockout_view.gd")
const Builder := preload("res://scripts/dungeon/blockout/blockout_builder.gd")

const SEVERITY_COLORS := {
	"error": Color(1.0, 0.45, 0.4),
	"warning": Color(1.0, 0.82, 0.35),
	"waived": Color(0.65, 0.65, 0.6),
}

var view: View
var dungeon_list: OptionButton
var status: Label
var storey_box: HFlowContainer
var height_box: VBoxContainer
var pick_button: Button
var picked_label: Label
var issue_title: Label
var issue_box: VBoxContainer
## What only makes sense with a level open.
var _level_part: VBoxContainer
var _tool_buttons: Array[Button] = []


func _init(of_view: View = null) -> void:
	view = of_view if of_view != null else View.new()
	name = "DungeonBlockout"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	custom_minimum_size = Vector2(260, 0)
	var column := _column(self)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	dungeon_list = OptionButton.new()
	dungeon_list.clip_text = true
	column.add_child(dungeon_list)
	var row := HFlowContainer.new()
	column.add_child(row)
	_button(row, "UI_DEV_3D_OPEN", func(): open_requested.emit(selected_slug()))
	_button(row, "UI_DEV_3D_MAP", func(): map_requested.emit(selected_slug()))
	_button(row, "UI_DEV_3D_PLAY", func(): play_requested.emit(selected_slug()))
	status = _text(column, "")

	_level_part = _column(column)
	_level_part.visible = false
	_title(_level_part, "UI_DEV_3D_SHOW")
	_layer_box("UI_DEV_3D_LAYER_STRUCTURE", Builder.STRUCTURE)
	_setting_box("UI_DEV_3D_DRESSING", "show_dressing")
	_setting_box("UI_DEV_3D_SEE_THROUGH", "see_through")
	_layer_box("UI_DEV_3D_LAYER_MECHANISMS", Builder.MECHANISMS)
	_layer_box("UI_DEV_3D_LAYER_LABELS", Builder.LABELS)
	_layer_box("UI_DEV_3D_LAYER_POINTS", Builder.POINTS)
	_layer_box("UI_DEV_3D_LAYER_ZONES", Builder.ZONES)
	_layer_box("UI_DEV_3D_LAYER_LINKS", Builder.LINKS)
	_layer_box("UI_DEV_3D_LAYER_FALLS", Builder.FALLS)
	height_box = _column(_level_part)
	_setting_box("UI_DEV_3D_THROUGH_WALLS", "through_walls")

	_title(_level_part, "UI_DEV_3D_STOREYS")
	storey_box = HFlowContainer.new()
	_level_part.add_child(storey_box)

	_title(_level_part, "UI_DEV_3D_BLOCKS")
	pick_button = _button(_level_part, "UI_DEV_3D_PICK", func(): pass)
	pick_button.toggle_mode = true
	pick_button.toggled.connect(func(on: bool): picking_toggled.emit(on))
	picked_label = _text(_level_part, "")
	_tool_buttons.append(_button(_level_part, "UI_DEV_3D_HIDE", func(): hide_requested.emit()))
	_tool_buttons.append(_button(_level_part, "UI_DEV_3D_COPY", func(): copy_requested.emit()))
	_setting_box("UI_DEV_3D_SHOW_REPLACED", "show_replaced")
	_tool_buttons.append(
		_button(_level_part, "UI_DEV_3D_RESTORE", func(): restore_requested.emit())
	)

	_title(_level_part, "UI_DEV_3D_VALIDATOR")
	_button(_level_part, "UI_DEV_3D_VALIDATE", func(): rebuild_requested.emit())
	issue_title = _text(_level_part, "")
	issue_box = _column(_level_part)


func list_dungeons(slugs: Array) -> void:
	var kept := selected_slug()
	dungeon_list.clear()
	for slug in slugs:
		var key := "DUNGEON_%s_NAME" % String(slug).to_upper()
		var title := Texts.t(key)
		dungeon_list.add_item(String(slug) if title == key else title)
		dungeon_list.set_item_metadata(dungeon_list.item_count - 1, slug)
	select(kept)


func select(slug: StringName) -> void:
	for i in dungeon_list.item_count:
		if dungeon_list.get_item_metadata(i) == slug:
			dungeon_list.select(i)


func selected_slug() -> StringName:
	var slug = dungeon_list.get_selected_metadata() if dungeon_list.selected >= 0 else null
	return slug if slug != null else &""


func say(key: String, args: Array = []) -> void:
	status.text = Texts.t(key) % args if not args.is_empty() else Texts.t(key)


## Shows what the view now holds: its storeys, the heights found, the validator's issues.
func update_level() -> void:
	_level_part.visible = view.is_shown()
	_empty(storey_box)
	_empty(height_box)
	_empty(issue_box)
	if not view.is_shown():
		pick_button.button_pressed = false
		return
	for y in view.storeys():
		var box := _check(storey_box, str(y), not view.hidden_storeys.has(y))
		box.toggled.connect(_on_storey_toggled.bind(y))
	for row in view.info.get("heights", []):
		_height_row(row)
	var issues: Array = view.info.get("issues", [])
	var errors := issues.filter(func(row): return row["severity"] == "error").size()
	issue_title.text = (
		Texts.t("UI_DEV_3D_NO_ISSUE")
		if issues.is_empty()
		else Texts.t("UI_DEV_3D_ISSUES") % [errors, issues.size() - errors]
	)
	for row in issues:
		_issue_row(row)
	update_picked("")


## Says what is picked; `last` is the key clicked last.
func update_picked(last: String) -> void:
	for button in _tool_buttons:
		button.disabled = view.picked.is_empty()
	if view.picked.is_empty():
		picked_label.text = Texts.t(
			"UI_DEV_3D_PICK_HINT" if pick_button.button_pressed else "UI_DEV_3D_PICK_OFF"
		)
		return
	var tile = view.tile_of(last if view.picked.has(last) else view.picked[-1])
	picked_label.text = (
		Texts.t("UI_DEV_3D_PICKED") % [view.picked.size(), Builder.View.tile_name(tile), tile.y]
	)


func _height_row(row: Dictionary) -> void:
	var line := HBoxContainer.new()
	height_box.add_child(line)
	var swatch := ColorRect.new()
	swatch.color = row["color"]
	swatch.custom_minimum_size = Vector2(28, 6)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(swatch)
	var label := Label.new()
	label.text = (
		Texts.t("UI_DEV_3D_BOTTOMLESS") % row["count"]
		if row["levels"] == 0
		else Texts.t("UI_DEV_3D_HEIGHT") % [row["levels"], row["damage"], row["count"]]
	)
	line.add_child(label)


func _issue_row(row: Dictionary) -> void:
	var button := Button.new()
	var where := ""
	if row["tile"] != null:
		where = Builder.View.tile_name(row["tile"], true) + "  "
	button.text = where + row["text"]
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, SEVERITY_COLORS[row["severity"]])
	button.pressed.connect(func(): issue_pressed.emit(row["tile"]))
	issue_box.add_child(button)


func _on_storey_toggled(on: bool, y: int) -> void:
	if on:
		view.hidden_storeys.erase(y)
	else:
		view.hidden_storeys[y] = true
	view_changed.emit()


# --------------------------------------------------------------------------
# Controls
# --------------------------------------------------------------------------


func _layer_box(key: String, layer: String) -> void:
	var box := _check(_level_part, Texts.t(key), view.layers.get(layer, true))
	box.toggled.connect(
		func(on: bool):
			view.layers[layer] = on
			view_changed.emit()
	)


func _setting_box(key: String, setting: StringName) -> void:
	var box := _check(_level_part, Texts.t(key), view.get(setting))
	box.toggled.connect(
		func(on: bool):
			view.set(setting, on)
			view_changed.emit()
	)


func _check(parent: Node, text: String, on: bool) -> CheckBox:
	var box := CheckBox.new()
	box.text = text
	box.button_pressed = on
	parent.add_child(box)
	return box


func _button(parent: Node, key: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = Texts.t(key)
	button.tooltip_text = Texts.t(key + "_TIP")
	button.pressed.connect(pressed)
	parent.add_child(button)
	return button


func _title(parent: Node, key: String) -> void:
	parent.add_child(HSeparator.new())
	var label := Label.new()
	label.text = Texts.t(key)
	label.theme_type_variation = &"HeaderSmall"
	parent.add_child(label)


func _text(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.modulate = Color(1, 1, 1, 0.8)
	parent.add_child(label)
	return label


func _column(parent: Node) -> VBoxContainer:
	var column := VBoxContainer.new()
	parent.add_child(column)
	return column


func _empty(box: Node) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
