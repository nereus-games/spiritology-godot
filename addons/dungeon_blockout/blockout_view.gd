@tool
## The blockout while it is shown under a level scene: which layers and storeys are visible, how
## transparent it is, which pieces are picked, and the copies made of them.
##
## It belongs to no scene file: it is an internal child without an owner, so saving the scene
## leaves it out, and a click in the view goes through it to the models placed by hand.
##
## Knows nothing of the editor, so that `dungeon_blockout_check` can exercise it.
extends RefCounted

const Builder := preload("res://scripts/dungeon/blockout/blockout_builder.gd")

const GHOST_ALPHA := 0.3
const PICKED_COLOR := Color(1.0, 0.75, 0.1, 0.55)
const POINTER_COLOR := Color(1.0, 0.1, 0.1, 0.8)
const REPLACED_COLOR := Color(1.0, 0.25, 0.25, 0.25)
## The layers drawn over the blockout rather than part of it.
const MARKINGS: Array[String] = [Builder.LABELS, Builder.FALLS, Builder.LINKS, Builder.POINTS]

var level: Node3D
## What [method Builder.build] said about the dungeon: storeys, heights, issues.
var info: Dictionary = {}

var layers: Dictionary = {Builder.ZONES: false}  # layer -> shown; shown when absent
var hidden_storeys: Dictionary = {}  # y -> true
var show_dressing := true
## Draw the structure transparent while there is dressing to see through it.
var see_through := true
## Draw the markings over whatever stands in front of them.
var through_walls := false
## Draw the pieces something stands in for, in red, so that they can be picked and brought back.
var show_replaced := false

## The keys of the picked pieces.
var picked: PackedStringArray = []

var _blockout: Node3D
var _pieces: Dictionary = {}  # key -> node
var _pointer: MeshInstance3D
var _materials: Array = []  # {material, alpha, transparency}: the structure's, as built
var _picked_material := _flat(PICKED_COLOR)
var _replaced_material := _flat(REPLACED_COLOR)


## Puts `blockout` under `of_level` in place of the one there.
func show_blockout(of_level: Node3D, blockout: Node3D) -> void:
	clear()
	level = of_level
	_blockout = blockout
	info = blockout.get_meta(Builder.INFO_META, {})
	level.add_child(blockout, false, Node.INTERNAL_MODE_BACK)
	var seen := {}
	for storey in blockout.get_node(Builder.STRUCTURE).get_children():
		for piece in storey.get_children():
			_pieces[piece.get_meta(Builder.KEY_META)] = piece
			for mesh in _meshes(piece):
				var mat := mesh.material_override as StandardMaterial3D
				if mat != null and not seen.has(mat):
					seen[mat] = true
					_materials.append(
						{"material": mat, "alpha": mat.albedo_color.a, "mode": mat.transparency}
					)
	refresh()


func clear() -> void:
	if is_instance_valid(level) and level.has_method("filter_view"):
		level.filter_view(true, {})
	if is_instance_valid(_blockout):
		_blockout.get_parent().remove_child(_blockout)
		_blockout.queue_free()
	_blockout = null
	level = null
	info = {}
	picked = []
	_pieces.clear()
	_materials.clear()


func is_shown() -> bool:
	return is_instance_valid(_blockout) and is_instance_valid(level)


## Brings everything in line with the settings above.
func refresh() -> void:
	if not is_shown():
		return
	for layer in _blockout.get_children():
		if layer == _pointer:
			continue
		layer.visible = layers.get(String(layer.name), true)
		for storey in layer.get_children():
			storey.visible = not hidden_storeys.has(int(String(storey.name)))
	level.filter_view(show_dressing, hidden_storeys)
	_ghost(see_through and show_dressing and not level.visuals().is_empty())
	for name in MARKINGS:
		for node in _blockout.get_node(name).find_children("*", "GeometryInstance3D", true, false):
			if node is Label3D:
				node.no_depth_test = through_walls
			elif node.material_override is StandardMaterial3D:
				node.material_override.no_depth_test = through_walls
	for key in _pieces:
		var replaced: bool = level.replaced.has(key)
		_pieces[key].visible = show_replaced or not replaced
		var overlay: Material = null
		if picked.has(key):
			overlay = _picked_material
		elif replaced:
			overlay = _replaced_material
		for mesh in _meshes(_pieces[key]):
			mesh.material_overlay = overlay


## The box around the blockout, in the level's space.
func bounds() -> AABB:
	var box := AABB()
	for key in _pieces:
		var at := AABB(_pieces[key].position, Vector3.ZERO)
		box = at if box.size == Vector3.ZERO and box.position == Vector3.ZERO else box.merge(at)
	return box


## Stands a red pole on `tile`, seen through everything, and shows its storey.
func point_at(tile: Vector3i) -> void:
	hidden_storeys.erase(tile.y)
	if _pointer == null or not is_instance_valid(_pointer):
		_pointer = MeshInstance3D.new()
		var pole := CylinderMesh.new()
		pole.top_radius = 0.3
		pole.bottom_radius = 0.03
		pole.height = 3.0
		_pointer.mesh = pole
		var mat := _flat(POINTER_COLOR)
		mat.no_depth_test = true
		_pointer.material_override = mat
		_blockout.add_child(_pointer)
	_pointer.position = Vector3(tile) + Vector3.UP * 1.5
	refresh()


func storeys() -> Array:
	return info.get("storeys", [])


func _ghost(on: bool) -> void:
	for row in _materials:
		var mat: StandardMaterial3D = row["material"]
		mat.albedo_color.a = GHOST_ALPHA if on else row["alpha"]
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if on else row["mode"]


# --------------------------------------------------------------------------
# Picking pieces
# --------------------------------------------------------------------------


## Picks the first visible piece along a ray, or none. With `add`, toggles it beside those already
## picked. Returns its key, or "".
func pick(from: Vector3, direction: Vector3, add := false) -> String:
	var key := piece_at(from, direction)
	if not add:
		picked = PackedStringArray([key]) if key != "" else PackedStringArray()
	elif key != "":
		var at := picked.find(key)
		if at < 0:
			picked.append(key)
		else:
			picked.remove_at(at)
	refresh()
	return key


func piece_at(from: Vector3, direction: Vector3) -> String:
	var best := ""
	var nearest := INF
	if not is_shown():
		return best
	for key in _pieces:
		if not _pieces[key].is_visible_in_tree():
			continue
		for mesh in _meshes(_pieces[key]):
			var into: Transform3D = mesh.global_transform.affine_inverse()
			var hit = mesh.get_aabb().intersects_ray(into * from, into.basis * direction)
			if hit == null:
				continue
			var distance := from.distance_to(mesh.global_transform * (hit as Vector3))
			if distance < nearest:
				nearest = distance
				best = key
	return best


## The tile of a piece, or null.
func tile_of(key: String):
	return _pieces[key].get_meta(Builder.TILE_META) if _pieces.has(key) else null


## A copy of a piece to edit at will, with materials of its own: the mesh itself when it is made of
## one, otherwise a node holding them. Placed as the piece is, relative to the level.
func copy_of(key: String) -> Node3D:
	var piece: Node3D = _pieces[key]
	var meshes := _meshes(piece)
	var copy: Node3D
	if meshes.size() == 1:
		copy = _plain_copy(meshes[0])
		copy.transform = piece.transform * meshes[0].transform
	else:
		copy = Node3D.new()
		copy.transform = piece.transform
		for mesh in meshes:
			copy.add_child(_plain_copy(mesh))
	copy.name = piece.name
	return copy


func _plain_copy(mesh: MeshInstance3D) -> MeshInstance3D:
	var copy := MeshInstance3D.new()
	copy.name = "Mesh"
	copy.transform = mesh.transform
	copy.mesh = mesh.mesh.duplicate()
	var mat := mesh.material_override as StandardMaterial3D
	if mat != null:
		mat = mat.duplicate()
		for row in _materials:
			if row["material"] == mesh.material_override:
				mat.albedo_color.a = row["alpha"]
				mat.transparency = row["mode"]
		copy.material_override = mat
	return copy


static func _meshes(piece: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for child in piece.get_children():
		if child is MeshInstance3D:
			out.append(child)
	return out


static func _flat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat
