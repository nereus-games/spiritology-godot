## Puts mechanisms on a dungeon's layout: what the loader of map files and the test scenarios share.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const DungeonDarkness := preload("res://scripts/exploration/dungeon_darkness.gd")


## Instantiates a mechanism, applies `props`, puts it on `tile` and adds it to the dungeon.
static func place(dm, script, tile: Vector3i, props: Dictionary = {}) -> Node:
	var m = script.new()
	for k in props:
		m.set(k, props[k])
	m.position = dm.tile_to_world(tile)
	dm.add_child(m)
	return m


## A bridge plank: a narrow brown box along the direction of travel, its top face level with the
## tile's floor — which the pit marking left empty.
static func spawn_plank(dm, tile: Vector3i, along_x := false) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(dm.TILE_SIZE, 0.1, 0.35) if along_x else Vector3(0.35, 0.1, dm.TILE_SIZE)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.52, 0.38, 0.24)
	mi.material_override = mat
	mi.position = dm.tile_to_world(tile) + Vector3(0.0, -0.05, 0.0)
	mi.set_meta(DungeonDarkness.TILE_META, tile)
	mi.set_meta(DungeonDarkness.PIECE_META, "plank")
	dm.add_child(mi)
