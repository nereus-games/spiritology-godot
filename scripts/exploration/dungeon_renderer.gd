## Drawing a dungeon: turns the LOGICAL grid into visible meshes.
##
## Kept apart from [DungeonManager], which holds the model — where the floor is, what blocks,
## who occupies what. This script only makes boxes out of it, and reads the dungeon through its
## PUBLIC API alone ([method DungeonLayout.floor_tiles], [method DungeonLayout.pit_tiles],
## [method DungeonLayout.fall_landing], [member DungeonManager.safe_areas]). That is what makes
## the boundary real: if rendering needs a fact, the model has to name it rather than leave it
## lying around in private.
##
## No `class_name` (the CLI class-cache trap): obtained by `preload`.
extends RefCounted

const DungeonDarkness := preload("res://scripts/exploration/dungeon_darkness.gd")

const FLOOR_COLOR := Color(0.24, 0.24, 0.30)
const PIT_COLOR := Color(0.12, 0.12, 0.16)
const WALL_COLOR := Color(0.14, 0.14, 0.17)
## The mark of a way out.
const EXIT_COLOR := Color(0.85, 0.85, 0.95)
## Water: a flat, saturated blue that nothing else in the dungeon shares, so a pond reads as one.
const WATER_COLOR := Color(0.12, 0.38, 0.72)
## A safe area's floor: the same slab, tinted green, so the player can tell where it starts.
const SAFE_FLOOR_COLOR := Color(0.22, 0.34, 0.27)


## Lays the visible geometry into `dm`: a one-tile wall block on each of `wall_tiles`, and a
## THIN SLAB ([constant DungeonManager.FLOOR_THICKNESS] thick, doubling as the ceiling of the
## tile below) on each floor tile with NO wall underneath — where there is a wall, its top face
## serves as the floor, per the design doc's "Walls + Decors".
static func render_grid(dm, wall_tiles: Dictionary) -> void:
	render_exits(dm)
	var floor_mat := _material(FLOOR_COLOR)
	var safe_mat := _material(SAFE_FLOOR_COLOR)
	for c in dm.layout.floor_tiles():
		if dm.layout.pit_tiles().has(c):
			continue  # the lowered slab is rendered further down; the bridge plank goes over it
		if wall_tiles.has(c + Vector3i.DOWN):
			continue  # a wall block serves as the floor, so no slab on top of it
		var mat := safe_mat if dm.safe_areas.has(c) else floor_mat
		var slab := _make_slab(dm, dm.tile_to_world(c), mat)
		slab.set_meta(DungeonDarkness.TILE_META, c)
		dm.add_child(slab)

	# Water: a thin slab like a floor, its top just under the tile's floor level. A plank laid over
	# it is a floor tile as well, drawn by whoever placed it, above the water.
	var water_mat := _water_material()
	for c in dm.layout.water_tiles():
		var pos: Vector3 = dm.tile_to_world(c) + Vector3(0.0, -dm.WATER_SURFACE_DROP, 0.0)
		var surface := _make_slab(dm, pos, water_mat)
		surface.set_meta(DungeonDarkness.TILE_META, c)
		dm.add_child(surface)

	# Pits get a dark bottom slab below them ONLY when there is no real floor further down —
	# otherwise we would hide the very ravine you are meant to be able to fall into.
	var pit_mat := _material(PIT_COLOR)
	for c in dm.layout.pit_tiles():
		if dm.layout.fall_landing(c) != c:
			continue  # a lower storey (or the water below) already serves as the bottom
		if dm.layout.is_water(c):
			continue  # the water of its own tile is the bottom
		var pos: Vector3 = dm.tile_to_world(c) + Vector3(0.0, -dm.PIT_DEPTH, 0.0)
		var bottom := _make_slab(dm, pos, pit_mat)
		bottom.set_meta(DungeonDarkness.TILE_META, c)
		dm.add_child(bottom)

	var wall_mat := _material(WALL_COLOR)
	for w in wall_tiles:
		# A wall with a floor tile above it wears the floor material on its top face: it IS the
		# floor of the storey above.
		var top_mat: StandardMaterial3D = (
			floor_mat if dm.layout.floor_tiles().has(w + Vector3i.UP) else null
		)
		var block := _make_wall_block(dm, dm.tile_to_world(w), wall_mat, top_mat)
		block.set_meta(DungeonDarkness.TILE_META, w)
		if top_mat != null:
			block.get_child(0).set_meta(DungeonDarkness.TILE_META, w + Vector3i.UP)
		dm.add_child(block)
	# What a dark dungeon leaves unseen is painted out; see `dungeon_darkness.gd`.
	DungeonDarkness.attach(dm)


## A flat mark on each of the exits other than the entrance, so that a way out can be found.
static func render_exits(dm) -> void:
	var mat := _material(EXIT_COLOR)
	mat.emission_enabled = true
	mat.emission = EXIT_COLOR
	for tile in dm.layout.exit_tiles():
		if dm.layout.has_entrance() and tile == dm.layout.entrance_tile():
			continue
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.7, 0.02, 0.7) * dm.TILE_SIZE
		mi.mesh = box
		mi.material_override = mat
		mi.position = dm.tile_to_world(tile) + Vector3(0.0, 0.01, 0.0)
		dm.add_child(mi)


## Minimal rendering of a demo room: one flat floor in a single piece, plus wall boxes around
## the outside and on the blocked tiles. Scaffolding, like the room itself.
static func build_demo_visuals(dm, width: int, depth: int, blocked: Dictionary) -> void:
	var floor_mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(width * dm.TILE_SIZE, depth * dm.TILE_SIZE)
	floor_mi.mesh = plane
	floor_mi.position = Vector3(
		(width - 1) * dm.TILE_SIZE * 0.5, 0.0, (depth - 1) * dm.TILE_SIZE * 0.5
	)
	dm.add_child(floor_mi)

	var wall_tiles := {}
	for x in range(-1, width + 1):
		wall_tiles[Vector3i(x, 0, -1)] = true
		wall_tiles[Vector3i(x, 0, depth)] = true
	for z in range(-1, depth + 1):
		wall_tiles[Vector3i(-1, 0, z)] = true
		wall_tiles[Vector3i(width, 0, z)] = true
	for w in blocked:
		wall_tiles[w] = true
	var wall_mat := _material(WALL_COLOR)
	for tile in wall_tiles:
		dm.add_child(_make_wall_block(dm, dm.tile_to_world(tile), wall_mat))


static func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	return mat


## Water's material: flat blue, a little glossy, and lit from within so that it still reads as
## water in a dark dungeon.
static func _water_material() -> StandardMaterial3D:
	var mat := _material(WATER_COLOR)
	mat.roughness = 0.2
	mat.emission_enabled = true
	mat.emission = WATER_COLOR
	mat.emission_energy_multiplier = 0.35
	return mat


## A thin floor/ceiling slab on a tile: its TOP face is at `floor_pos`, and its thickness hangs
## below that.
static func _make_slab(dm, floor_pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(dm.TILE_SIZE, dm.FLOOR_THICKNESS, dm.TILE_SIZE)
	mi.mesh = box
	mi.material_override = mat
	mi.position = floor_pos + Vector3(0.0, -dm.FLOOR_THICKNESS * 0.5, 0.0)
	return mi


## A solid wall block: a one-tile cube filling the tile's volume above its floor, and so never
## more than one storey tall — the storey above stays free.
##
## A non-null `top_mat` means a floor tile rests on this wall, so the floor material is laid on
## its top face. No slab goes over it: the wall IS the floor.
static func _make_wall_block(
	dm, floor_pos: Vector3, mat: StandardMaterial3D, top_mat: StandardMaterial3D = null
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(dm.TILE_SIZE, dm.TILE_SIZE, dm.TILE_SIZE)
	mi.mesh = box
	mi.material_override = mat
	if top_mat != null:
		var skin := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(dm.TILE_SIZE, dm.TILE_SIZE)
		skin.mesh = plane
		skin.material_override = top_mat
		skin.position = Vector3(0.0, dm.TILE_SIZE * 0.5 + 0.002, 0.0)  # just above the top face
		mi.add_child(skin)
	mi.position = floor_pos + Vector3(0.0, dm.TILE_SIZE * 0.5, 0.0)
	return mi
