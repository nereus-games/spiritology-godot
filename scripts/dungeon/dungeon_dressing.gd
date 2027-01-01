## Lays a dungeon's level scene over the dungeon the map files built: the models placed by hand in
## the Godot editor appear, and the generated pieces they stand in for do not.
##
## Visual only. Where one can walk, fall or see is the grid's business, whatever the models look
## like. A dungeon without a level scene is left as it is.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const DungeonDarkness := preload("res://scripts/exploration/dungeon_darkness.gd")
const Level := preload("res://scripts/dungeon/dungeon_level.gd")
const Pieces := preload("res://scripts/dungeon/blockout/blockout_pieces.gd")

const NODE_NAME := "Level"

## DEV: the level scene to use whatever the dungeon, for a check, which must not write in data/.
static var path_override := ""


## Dresses `dm`, whose grid has been rendered, with the level scene of the plan it was built from.
## Returns the scene's root, or null when there is none.
static func attach(dm) -> Node3D:
	if dm.plan == null:
		return null
	var path := path_override if path_override != "" else Level.path_of(dm.plan.slug)
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	return lay(dm, scene.instantiate()) if scene != null else null


## [method attach] for a level scene already instantiated.
static func lay(dm, level: Node3D) -> Node3D:
	level.name = NODE_NAME
	dm.add_child(level)
	_take_over_light(dm, level)
	# Which tiles each model stands on, so that a dark dungeon hides it with them.
	for visual in level.visuals():
		visual.set_meta(DungeonDarkness.TILE_META, level.tiles_of(visual))
	var pieces := Pieces.all(dm)
	for key in pieces:
		if not level.blockout_in_game or level.replaced.has(key):
			pieces[key].visible = false
	return level


## A level scene may bring its own environment or its own sun: it then replaces the exploration
## scene's, rather than adding to it.
static func _take_over_light(dm, level: Node3D) -> void:
	var around: Node = dm.get_parent()
	for world in level.find_children("*", "WorldEnvironment", true, false):
		for other in around.get_children():
			if other is WorldEnvironment and world.environment != null:
				other.environment = world.environment
		world.get_parent().remove_child(world)
		world.queue_free()
	if level.find_children("*", "DirectionalLight3D", true, false).is_empty():
		return
	for other in around.get_children():
		if other is DirectionalLight3D:
			other.visible = false
