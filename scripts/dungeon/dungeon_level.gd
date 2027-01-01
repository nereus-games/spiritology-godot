@tool
## The root of a dungeon's LEVEL SCENE, `data/dungeons/<slug>/level.tscn`: what level design adds
## to the blockout by hand in the Godot editor. Models, lights and decorations go under the `Art`
## node, and the scene holds nothing else.
##
## The blockout itself is never in the file. The Dungeon Blockout add-on shows it under this node
## while the scene is open, made afresh from the map files, so that regenerating it can destroy
## nothing: what is saved here is only what a person put here. In the game,
## [code]dungeon_dressing.gd[/code] lays this scene over the dungeon built from the same maps.
##
## `@tool`, the only such script of the game: the add-on reads these properties in the editor.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends Node3D

## The properties below changed: the add-on brings its view in line.
signal settings_changed

const ART := "Art"
const FILE := "res://data/dungeons/%s/level.tscn"
## Something standing on a floor may sink into it by this much and still belong to its storey.
const FLOOR_SLACK := 0.25

## The dungeon this scene dresses: the name of its folder in data/dungeons/.
@export var slug: StringName = &""
## Uncheck it once the whole dungeon is dressed: the game then draws none of the grey floors, walls,
## water and stairs. Traps, chests, gates and lifts stay.
@export var blockout_in_game := true:
	set(value):
		blockout_in_game = value
		settings_changed.emit()
## The pieces of the blockout that something here stands in for, which are therefore not drawn.
## Filled by the add-on's buttons.
@export var replaced: PackedStringArray = []:
	set(value):
		replaced = value
		settings_changed.emit()

## The nodes hidden for the time being by the add-on's view filters, and by nothing else.
var _veiled: Array[Node3D] = []


static func path_of(dungeon: StringName) -> String:
	return FILE % dungeon


## A level scene with nothing in it yet.
static func create(dungeon: StringName) -> PackedScene:
	var root = new()
	root.name = String(dungeon).to_pascal_case()
	root.slug = dungeon
	var art := Node3D.new()
	art.name = ART
	root.add_child(art)
	art.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	return scene


func art() -> Node3D:
	return get_node_or_null(ART) as Node3D


## Every visible thing under `Art`: meshes, sprites, lights, particles.
func visuals() -> Array[VisualInstance3D]:
	var out: Array[VisualInstance3D] = []
	if art() != null:
		for node in art().find_children("*", "VisualInstance3D", true, false):
			out.append(node)
	return out


## The tiles a visual takes up, lowest storey first.
func tiles_of(visual: VisualInstance3D) -> Array[Vector3i]:
	var at := _place_of(visual)
	var box := at * visual.get_aabb()
	var low := box.position
	var high := box.end
	if visual is Light3D:
		low = at.origin
		high = low
	var margin := 0.05  # so that touching the next tile is not standing on it
	var floor_y := floori(low.y + FLOOR_SLACK)
	var out: Array[Vector3i] = []
	for y in range(floor_y, maxi(floor_y, floori(high.y - margin)) + 1):
		for x in range(roundi(low.x + margin), maxi(roundi(low.x), roundi(high.x - margin)) + 1):
			for z in range(
				roundi(low.z + margin), maxi(roundi(low.z), roundi(high.z - margin)) + 1
			):
				out.append(Vector3i(x, y, z))
	if out.is_empty():
		out.append(Vector3i(roundi(low.x), floor_y, roundi(low.z)))
	return out


## The transform of `node` relative to this root, in the tree or out of it: the editor takes the
## scene of a tab in the background out.
func _place_of(node: Node) -> Transform3D:
	var at := Transform3D.IDENTITY
	while node != null and node != self:
		if node is Node3D:
			at = node.transform * at
		node = node.get_parent()
	return at


# --------------------------------------------------------------------------
# The editor's view filters
# --------------------------------------------------------------------------


## Shows the dressing, or not at all, or without the storeys of `hidden_storeys` (y -> true). A way
## of looking at the scene, not a change to it: see [method _notification].
func filter_view(shown: bool, hidden_storeys: Dictionary) -> void:
	_lift_veil()
	for visual in visuals():
		if visual.visible and (not shown or hidden_storeys.has(tiles_of(visual)[0].y)):
			visual.visible = false
			_veiled.append(visual)


## What a filter hides must not be saved hidden.
func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		for node in _veiled:
			if is_instance_valid(node):
				node.visible = true
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		for node in _veiled:
			if is_instance_valid(node):
				node.visible = false


func _lift_veil() -> void:
	for node in _veiled:
		if is_instance_valid(node):
			node.visible = true
	_veiled.clear()
