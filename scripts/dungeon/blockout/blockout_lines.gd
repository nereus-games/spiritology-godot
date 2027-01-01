## Thick lines, dots and arrows gathered into one mesh per colour: what the blockout's markings are
## drawn with. Engine lines are one pixel wide whatever the distance, which does not read.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const THICKNESS := 0.045

## Color -> SurfaceTool.
var _tools: Dictionary = {}


func line(a: Vector3, b: Vector3, color: Color, thickness := THICKNESS) -> void:
	var along := b - a
	if along.length() < 0.001:
		return
	var up := Vector3.UP if absf(along.normalized().y) < 0.99 else Vector3.RIGHT
	var basis := Basis.looking_at(along, up)
	# Half a thickness longer at each end, so that two lines meeting at a corner close it.
	var size := Vector3(thickness, thickness, along.length() + thickness)
	_box(Transform3D(basis, (a + b) * 0.5), size, color)


func dot(at: Vector3, color: Color, size := 0.2) -> void:
	_box(Transform3D(Basis.IDENTITY, at), Vector3(size, size * 0.5, size), color)


## A line with a head at `b`.
func arrow(a: Vector3, b: Vector3, color: Color) -> void:
	line(a, b, color)
	var along := (b - a).normalized()
	var side := along.cross(Vector3.UP)
	if side.length() < 0.1:
		side = along.cross(Vector3.RIGHT)
	side = side.normalized() * 0.16
	line(b, b - along * 0.25 + side, color)
	line(b, b - along * 0.25 - side, color)


## One [MeshInstance3D] per colour, unshaded.
func meshes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for color in _tools:
		var mi := MeshInstance3D.new()
		mi.mesh = _tools[color].commit()
		mi.material_override = flat_material(color)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.append(mi)
	return out


static func flat_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


func _box(at: Transform3D, size: Vector3, color: Color) -> void:
	if not _tools.has(color):
		_tools[color] = SurfaceTool.new()
		_tools[color].begin(Mesh.PRIMITIVE_TRIANGLES)
	var box := BoxMesh.new()
	box.size = size
	_tools[color].append_from(box, 0, at)
