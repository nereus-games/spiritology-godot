## Every place of a dungeon the player can fall from, and where each fall ends: what the blockout
## draws as coloured lines in the Godot editor.
##
## Asked of the BUILT dungeon, with the same conditions as the player's own step
## ([code]player_controller.gd[/code]) and the walker's ([code]dungeon_walk.gd[/code]), so that a
## line never shows a fall the game refuses.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const Walk := preload("res://scripts/dungeon/dungeon_walk.gd")

## How each height reads, lowest first; anything higher takes the last colour. From yellow to
## dark red, then one colour for the fall that never ends.
const HEIGHT_COLORS: Array[Color] = [
	Color(1.0, 0.92, 0.25),
	Color(1.0, 0.62, 0.10),
	Color(1.0, 0.30, 0.10),
	Color(0.80, 0.05, 0.25),
]
const BOTTOMLESS_COLOR := Color(0.85, 0.20, 1.0)


## `{from, air, to, levels, water, bottomless}` for each: the tile left, the tile of air stepped
## into (`from` itself off a narrow bridge), the tile landed on, and the height in tiles. A
## bottomless fall has `to` equal to `air`.
static func all(dm) -> Array:
	var out: Array = []
	for from in dm.layout.floor_tiles():
		if dm.is_narrow_bridge(from):
			_add(dm, from, from, out)
		for d in Walk.STEPS:
			var air: Vector3i = from + d
			if dm.is_floor(air) or dm.layout.is_open_water(air):
				continue
			if not dm.mechanisms_at(air).is_empty() or Walk._barred(dm, from, air):
				continue
			_add(dm, from, air, out)
	return out


static func color_of(fall: Dictionary) -> Color:
	if fall["bottomless"]:
		return BOTTOMLESS_COLOR
	return HEIGHT_COLORS[clampi(fall["levels"] - 1, 0, HEIGHT_COLORS.size() - 1)]


static func _add(dm, from: Vector3i, air: Vector3i, out: Array) -> void:
	var layout = dm.layout
	var bottomless: bool = layout.is_bottomless(air)
	if not layout.has_drop(air) and not bottomless:
		return  # a wall
	var to: Vector3i = layout.fall_end(air)
	(
		out
		. append(
			{
				"from": from,
				"air": air,
				"to": to,
				"levels": air.y - to.y,
				"water": layout.drops_into_water(air),
				"bottomless": bottomless,
			}
		)
	)
