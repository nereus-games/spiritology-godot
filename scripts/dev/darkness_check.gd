## Headless check of the dark as DRAWN: in a dark dungeon the 3D view shows only the tiles in
## sight and the lit ones — floors, walls, mechanisms and props — and follows the player, the
## lights and the PSY; a lit dungeon is left exactly as it was built. The rules themselves are
## `dark_dungeon_check.gd`'s.
##
## What it cannot judge is the picture: `screenshot.tscn -- dark shot.png` for that.
##
## Run with: Godot --headless --path . res://scenes/dev/darkness_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends Node

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const DungeonDarkness := preload("res://scripts/exploration/dungeon_darkness.gd")
const Chest := preload("res://scripts/exploration/mechanisms/chest.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")

## The "movement" scenario is an open room, walled all round.
const START := Vector3i(3, 0, 0)
const NEAR := Vector3i(3, 0, 1)
const TWO := Vector3i(3, 0, 2)
const FAR := Vector3i(3, 0, 7)
const WALL_NEAR := Vector3i(3, 0, -1)
const WALL_FAR := Vector3i(-1, 0, 6)
## A floor laid on top of a wall block, one storey up.
const UPPER := Vector3i(-1, 1, 4)
## A pond, far from the start.
const POND := Vector3i(5, 0, 8)

var _fails: Array[String] = []
var _dm
var _darkness


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  OK   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fails.append(label)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	_dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	var world = scene.get_node("WorldEnvironment")
	var lit_environment: Environment = world.environment
	GameSession.psy_score = 0
	for r in _dm.rivals():
		r.remove_from_dungeon()
	await get_tree().process_frame

	# Redraw the room with a floor resting on one of its walls, and two mechanisms.
	for child in _dm.get_children():
		if child.has_meta(DungeonDarkness.TILE_META):
			child.free()
	_dm.layout.add_floor(UPPER)
	_dm.layout.mark_water(POND)
	_dm.render_grid()
	var near_chest = ScenarioCatalog._place(_dm, Chest, NEAR)
	var far_chest = ScenarioCatalog._place(_dm, Chest, FAR)
	var gate = ScenarioCatalog._place(
		_dm,
		Gateway,
		Vector3i(1, 0, 7),
		{"kind": Gateway.Kind.MEDITATION, "edge_dir": Vector3i.BACK}
	)
	# A prop that says nothing of its tile, as a bridge plank does: just under its floor.
	var plank := MeshInstance3D.new()
	plank.mesh = BoxMesh.new()
	plank.position = _dm.tile_to_world(FAR) + Vector3(0.0, -0.05, 0.0)
	_dm.add_child(plank)
	player.teleport_to(START)
	var rival = RIVAL_SCENE.instantiate()
	rival.position = _dm.tile_to_world(FAR + Vector3i.RIGHT)
	_dm.add_child(rival)
	await _frame()
	rival.rest(9999)
	_darkness = _dm.get_node(DungeonDarkness.NODE_NAME)

	print("[A lit dungeon is left alone]")
	_check(not _any_painted(_dm), "nothing is painted over")
	_check(_texts_shown(gate), "the gateway reads")
	_check(world.environment == lit_environment, "the scene keeps its own environment")

	print("[A dark dungeon]")
	_dm.config = DungeonConfig.new()
	_dm.config.dark = true
	await _frame()
	_check(_floor_seen(START) and _floor_seen(NEAR), "own tile and neighbour floors drawn")
	_check(not _floor_seen(TWO) and not _floor_seen(FAR), "floors beyond one tile are black")
	_check(not _blacked(_block(WALL_NEAR)), "the wall beside the player is drawn")
	_check(_blacked(_block(WALL_FAR)), "a far wall is black")
	_check(_all_black_on(POND), "the water out of sight is black")
	_check(_seen(near_chest), "a mechanism in sight is drawn")
	_check(not _seen(far_chest), "a mechanism out of sight is black")
	_check(_blacked(plank), "so is a prop carrying no tile of its own")
	_check(_labels(gate).size() == 2, "the gateway has its two faces of text")
	_check(_texts_hidden(gate), "out of sight, its text is gone")
	_check(
		world.environment != lit_environment and world.environment.background_color == Color.BLACK,
		"the sky is black"
	)
	_check(lit_environment.background_color != Color.BLACK, "the scene's own resource is untouched")

	print("[It follows the player]")
	player.set_start_yaw(PI)  # facing +z
	await player.try_move(Vector3.FORWARD)
	await _frame()
	_check(player.tile == NEAR, "the player stepped forward")
	_check(_floor_seen(TWO), "the tile that came into sight is drawn")
	player.teleport_to(Vector3i(1, 0, 8))
	await _frame()
	_check(not _floor_seen(START), "what was left behind is black again")
	player.teleport_to(POND + Vector3i.LEFT)
	await _frame()
	_check(_none_black_on(POND), "the water in sight is drawn")
	player.teleport_to(Vector3i(1, 0, 8))
	await _frame()
	_check(_seen(gate), "a gateway is seen from the far side of its edge")
	_check(_texts_shown(gate), "and its text is back")
	player.teleport_to(START)
	await _frame()

	print("[A mechanism appearing in the dark]")
	var dropped = ScenarioCatalog._place(_dm, Chest, FAR + Vector3i.LEFT)
	await _frame()
	_check(not _seen(dropped), "it is black from the start")

	print("[Lit areas]")
	_check(not rival.visible, "the far rival is not drawn")
	_dm.sight.light_radius(FAR, 1)
	# At once, with no frame and no turn in between.
	_check(_floor_seen(FAR) and _seen(far_chest) and not _blacked(plank), "the lit tiles are drawn")
	_check(rival.visible, "and so is a rival standing in the light")
	_check(not _floor_seen(TWO + Vector3i(0, 0, 1)), "not what lies between")
	_dm.sight.clear_light()
	_check(not _floor_seen(FAR) and not rival.visible, "putting the light out darkens it again")

	print("[A floor on top of a wall]")
	var block := _block(UPPER + Vector3i.DOWN)
	var skin: MeshInstance3D = block.get_child(0)
	player.teleport_to(UPPER)
	await _frame()
	_check(not _blacked(skin), "from above, the floor on the wall is drawn")
	_check(_blacked(block), "the block under it belongs to the storey below")
	player.teleport_to(UPPER + Vector3i.DOWN + Vector3i.RIGHT)
	await _frame()
	_check(not _blacked(block) and _blacked(skin), "from below, the block and not the floor")

	print("[The PSY, mid-visit]")
	_dm.config.dark = false
	player.teleport_to(START)
	await _frame()
	_check(not _any_painted(_dm), "the dark lifted: nothing is painted over")
	_check(world.environment == lit_environment, "the scene's environment is back")
	_check(_texts_shown(gate), "every text is back")
	_check(rival.visible, "every rival is drawn")
	GameSession.psy_score = 41
	await _frame()
	_check(not _floor_seen(FAR) and not _seen(far_chest), "above PSY 40 the dungeon goes dark")
	_check(not rival.visible, "and the far rival goes with it, before any turn")
	GameSession.psy_score = 40
	await _frame()
	_check(not _any_painted(_dm) and rival.visible, "at 40 it is lit again")

	GameSession.psy_score = 0
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	scene.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if _fails.is_empty() else 1)


func _frame() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


## The renderer's mesh of thickness `height` on `tile`: a wall block or a floor slab.
func _mesh_on(tile: Vector3i, height: float) -> MeshInstance3D:
	for child in _dm.get_children():
		if (
			child.has_meta(DungeonDarkness.TILE_META)
			and child.get_meta(DungeonDarkness.TILE_META) == tile
			and is_equal_approx(child.mesh.size.y, height)
		):
			return child
	push_error("no mesh of height %s on %s" % [height, tile])
	return null


## The renderer's meshes on `tile`.
func _meshes_on(tile: Vector3i) -> Array:
	var out := []
	for child in _dm.get_children():
		if child.has_meta(DungeonDarkness.TILE_META):
			if child.get_meta(DungeonDarkness.TILE_META) == tile:
				out.append(child)
	return out


## Is every mesh the renderer put on `tile` painted over? There must be some.
func _all_black_on(tile: Vector3i) -> bool:
	var meshes := _meshes_on(tile)
	for mesh in meshes:
		if not _blacked(mesh):
			return false
	return not meshes.is_empty()


func _none_black_on(tile: Vector3i) -> bool:
	var meshes := _meshes_on(tile)
	for mesh in meshes:
		if _blacked(mesh):
			return false
	return not meshes.is_empty()


func _block(tile: Vector3i) -> MeshInstance3D:
	return _mesh_on(tile, _dm.TILE_SIZE)


func _floor_seen(tile: Vector3i) -> bool:
	return not _blacked(_mesh_on(tile, _dm.FLOOR_THICKNESS))


func _blacked(mesh: MeshInstance3D) -> bool:
	return _darkness.is_blacked(mesh)


## A mechanism is seen when none of its meshes is painted over. It must have one.
func _seen(mechanism: Node) -> bool:
	var meshes := mechanism.find_children("*", "MeshInstance3D", true, false)
	if meshes.is_empty():
		push_error("%s has no mesh" % mechanism)
	for mesh in meshes:
		if _blacked(mesh):
			return false
	return true


func _any_painted(root: Node) -> bool:
	for mesh in root.find_children("*", "MeshInstance3D", true, false):
		if mesh.material_overlay != null:
			return true
	return false


func _labels(root: Node) -> Array:
	return root.find_children("*", "Label3D", true, false)


func _texts_shown(root: Node) -> bool:
	for label in _labels(root):
		if not label.visible:
			return false
	return true


func _texts_hidden(root: Node) -> bool:
	for label in _labels(root):
		if label.visible:
			return false
	return true
