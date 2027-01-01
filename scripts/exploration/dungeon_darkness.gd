## Drawing the dark: paints black whatever [member DungeonManager.sight] says the player cannot
## see — floors, walls, mechanisms and any other prop laid into the dungeon.
##
## The rules stay in [code]dungeon_sight.gd[/code]; this node only asks
## [code]tile_visible[/code] for each mesh and applies the answer. Rather than listening for each
## thing that can change the answer — a step, a flight, a fall, a bridge crossing, the PSY passing
## rung 4 mid-visit — it looks every frame at what the answer depends on: whether the dungeon is
## dark, the player's tile, the turn (a mechanism showing its text again). It walks the dungeon
## only when one of them moved, a light changed, or a mesh appeared under it (a chest dropped, a
## marker rebuilt): a few hundred tiles cost milliseconds a walk. In a lit dungeon it touches
## nothing.
##
## Unseen meshes are PAINTED black rather than hidden, so that they still stand in the way: a lit
## room is not to be seen through an unlit wall. The paint is a
## [member GeometryInstance3D.material_overlay], which leaves the mesh's own materials alone —
## mechanisms change theirs as their state changes. Text on a gateway cannot be painted over, and
## is hidden instead. The sky is blacked out too, so that the unseen has no outline.
##
## Rivals are left to [method DungeonManager.refresh_sight], which this node calls when the dark
## falls or lifts and when the lights change, neither of which waits for a turn.
##
## Which tile a mesh belongs to: a mechanism's own tile (either side of it, for one sitting on an
## edge); the [constant TILE_META] the [code]DungeonRenderer[/code] puts on its floors and walls;
## otherwise, for any other prop, the tile its position falls in.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends Node

## Meta key naming the tile a mesh is part of, or an Array of the tiles it stands on.
const TILE_META := &"dungeon_tile"
## Meta key naming what a mesh laid into the dungeon IS: `floor`, `wall`, `water`, `pit`, `exit`,
## `plank`. Put there with [constant TILE_META] by whoever makes the mesh; this script does not
## read it, [code]blockout_pieces.gd[/code] does.
const PIECE_META := &"dungeon_piece"

const NODE_NAME := "DungeonDarkness"

## Meta key marking a non-mesh visual this node has hidden, so it only ever shows back those.
const HIDDEN_META := &"hidden_by_darkness"

## A thin slab hangs just below its tile's floor, and still belongs to that tile.
const FLOOR_SLACK := 0.25

var _dungeon
var _black: StandardMaterial3D
var _applied := false
var _world: WorldEnvironment
var _lit_environment: Environment
## What the dungeon was last shaded from; see [method _view_state]. Emptied to force a walk.
var _shaded_state: Array = []


## Gives `dm` its darkness, once.
static func attach(dm) -> void:
	if dm.has_node(NODE_NAME):
		return
	var node = new()
	node.name = NODE_NAME
	node._dungeon = dm
	dm.add_child(node)


func _ready() -> void:
	_black = StandardMaterial3D.new()
	_black.albedo_color = Color.BLACK
	_black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Opaque in colour, but drawn in the transparent pass, so that it comes AFTER the mesh's own
	# material. In the opaque pass the two are drawn in no promised order, and an emissive
	# material (an armed trap) came out on top.
	_black.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dungeon.sight.lit_changed.connect(_on_lit_changed)
	get_tree().node_added.connect(_on_node_added)


func _process(_delta: float) -> void:
	var state := _view_state()
	if state != _shaded_state:
		_shaded_state = state
		refresh()


## Everything [method DungeonSight.tile_visible] reads that can change without a signal.
func _view_state() -> Array:
	return [_dungeon.sight.is_dark(), _dungeon.player_tile(), _dungeon.turn_count]


## A mesh appearing under the dungeon is shaded on the next frame, whatever else changed.
func _on_node_added(node: Node) -> void:
	if (node is GeometryInstance3D) and _dungeon.is_ancestor_of(node):
		_shaded_state = []


## Brings the 3D view in line with what the player sees now.
func refresh() -> void:
	var dark: bool = _dungeon.sight.is_dark()
	if not dark and not _applied:
		return
	if dark != _applied:
		_applied = dark
		_black_out_sky(dark)
		_dungeon.refresh_sight()
	for child in _dungeon.get_children():
		if child == self or child.has_method("take_turn"):
			continue  # rivals and agents are shown or hidden whole, by the dungeon
		var node := child as Node3D
		if node != null:
			_shade(node, _tiles_of(node))


## Is this mesh currently painted out?
func is_blacked(mesh: GeometryInstance3D) -> bool:
	return mesh.material_overlay == _black


func _on_lit_changed() -> void:
	refresh()
	_dungeon.refresh_sight()


## The tiles a direct child of the dungeon belongs to: seeing any one of them shows it.
func _tiles_of(node: Node3D) -> Array:
	if node.is_in_group("dungeon_mechanism"):
		var edge = node.get("edge_dir")
		if edge != null:
			return [node.tile, node.tile + edge]
		return [node.tile]
	if node.has_meta(TILE_META):
		return _marked_tiles(node)
	var at: Vector3 = _dungeon.to_local(node.global_position) / _dungeon.TILE_SIZE
	return [Vector3i(roundi(at.x), floori(at.y + FLOOR_SLACK), roundi(at.z))]


func _marked_tiles(node: Node) -> Array:
	var tiles = node.get_meta(TILE_META)
	return tiles if tiles is Array else [tiles]


## Shades `node` and everything under it. A descendant carrying its own [constant TILE_META] —
## the floor laid on top of a wall block — answers for that tile instead of its parent's.
func _shade(node: Node, tiles: Array) -> void:
	if node.has_meta(TILE_META):
		tiles = _marked_tiles(node)
	if node is GeometryInstance3D:
		_paint(node, _applied and not _any_visible(tiles))
	for child in node.get_children():
		_shade(child, tiles)


func _any_visible(tiles: Array) -> bool:
	for tile in tiles:
		if _dungeon.sight.tile_visible(tile):
			return true
	return false


func _paint(visual: GeometryInstance3D, unseen: bool) -> void:
	if visual is MeshInstance3D:
		if unseen and visual.material_overlay == null:
			visual.material_overlay = _black
		elif not unseen and visual.material_overlay == _black:
			visual.material_overlay = null
	elif unseen and visual.visible:
		visual.visible = false
		visual.set_meta(HIDDEN_META, true)
	elif not unseen and visual.has_meta(HIDDEN_META):
		visual.visible = true
		visual.remove_meta(HIDDEN_META)


## Swaps the scene's environment for a copy with a black background, and back.
func _black_out_sky(dark: bool) -> void:
	if _world == null:
		for sibling in _dungeon.get_parent().get_children():
			if sibling is WorldEnvironment:
				_world = sibling
				break
	if _world == null or _world.environment == null:
		return
	if dark:
		_lit_environment = _world.environment
		var night: Environment = _lit_environment.duplicate()
		night.background_mode = Environment.BG_COLOR
		night.background_color = Color.BLACK
		_world.environment = night
	elif _lit_environment != null:
		_world.environment = _lit_environment
