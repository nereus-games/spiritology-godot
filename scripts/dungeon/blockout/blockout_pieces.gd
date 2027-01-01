## The generated pieces of a dungeon that level design may replace, and the key each one goes by.
##
## A piece is a visual laid down from the map files that holds no state: a floor slab, a wall
## block, the water, a staircase. Its key names it from one generation to the next, `wall 3,0,5`,
## so that a level scene can say "my own model stands here instead" and still be right after the
## map changed elsewhere. Traps, chests, gates and lifts are left out: their look says what state
## they are in, and hiding it would hide that.
##
## Read by the blockout of the Godot editor ([code]blockout_builder.gd[/code]) and by the game
## ([code]dungeon_dressing.gd[/code]), which have to agree on the keys.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const DungeonDarkness := preload("res://scripts/exploration/dungeon_darkness.gd")
const Stairs := preload("res://scripts/exploration/mechanisms/stairs.gd")
const Guardrail := preload("res://scripts/exploration/mechanisms/guardrail.gd")


## The key of `child`, a direct child of the dungeon, or "" when it is no replaceable piece.
static func key_of(child: Node) -> String:
	if child.has_meta(DungeonDarkness.PIECE_META):
		return make_key(
			child.get_meta(DungeonDarkness.PIECE_META), child.get_meta(DungeonDarkness.TILE_META)
		)
	if child is Stairs:
		# The two stacked tiles are one staircase, and the one going up draws it.
		return make_key("stairs", child.tile) if child.level_delta > 0 else ""
	if child is Guardrail:
		var side: Vector3i = child.edge_dir
		return "%s %d,%d" % [make_key("guardrail", child.tile), side.x, side.z]
	return ""


static func make_key(piece: String, tile: Vector3i) -> String:
	return "%s %d,%d,%d" % [piece, tile.x, tile.y, tile.z]


## Every replaceable piece of `dm`: key -> node.
static func all(dm) -> Dictionary:
	var out := {}
	for child in dm.get_children():
		var key := key_of(child)
		if key != "":
			out[key] = child
	return out
