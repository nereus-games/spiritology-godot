## The options of the editor's emerge-tile tool: one row per body of water, with the tile whoever
## falls into it comes back up on. A row (or a click on the water) picks the body; the next click
## on the map gives it its own emerge tile. With none picked, the click sets the default.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const WaterBodies := preload("res://scripts/dungeon/water_bodies.gd")
const Writer := preload("res://scripts/dungeon/dungeon_map_writer.gd")
const Texts := preload("res://scripts/dungeon/editor/dungeon_editor_texts.gd")


## Fills `box`. `picked` is a tile of the body picked, or null; `on_pick` takes a water tile, or
## null for the default; `on_clear` takes a tile of a body to give back to the default.
static func build(
	box: Control, model, picked: Variant, on_pick: Callable, on_clear: Callable
) -> void:
	var fallback = model.emerge_tile()
	var all := Button.new()
	all.text = Texts.t("UI_DEV_EDITOR_EMERGE_DEFAULT") % _name(fallback)
	_add_row(box, all, picked == null, on_pick.bind(null))
	for body in WaterBodies.bodies(model.plan.water_tiles):
		var own = model.own_emerge_tile(body[0])
		var b := Button.new()
		b.text = (
			Texts.t("UI_DEV_EDITOR_EMERGE_BODY")
			% [
				Writer.tile_ref(body[0], 0),
				body.size(),
				_name(own) if own != null else Texts.t("UI_DEV_EDITOR_EMERGE_AS_DEFAULT")
			]
		)
		_add_row(box, b, picked != null and body.has(picked), on_pick.bind(body[0]))
		if own != null:
			var clear := Button.new()
			clear.text = Texts.t("UI_DEV_EDITOR_EMERGE_CLEAR")
			clear.focus_mode = Control.FOCUS_NONE
			clear.pressed.connect(on_clear.bind(body[0]))
			b.get_parent().add_child(clear)


static func _add_row(box: Control, button: Button, on: bool, pressed: Callable) -> void:
	var row := HBoxContainer.new()
	button.toggle_mode = true
	button.button_pressed = on
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(pressed)
	row.add_child(button)
	box.add_child(row)


static func _name(tile: Variant) -> String:
	return Texts.t("UI_DEV_EDITOR_EMERGE_NONE") if tile == null else Writer.tile_ref(tile, 0)
