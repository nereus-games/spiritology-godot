## Turns a dungeon built from its map files into the BLOCKOUT the Godot editor shows: plain
## meshes, without a script, sorted into layers and storeys that can be shown or hidden.
##
## The dungeon handed over is the game's own ([code]dungeon_loader.gd[/code] and
## [code]dungeon_renderer.gd[/code] built it), so the blockout is what the player walks through and
## a mechanism added to the game tomorrow shows up here with nothing to write.
##
## The tree: `Blockout / <layer> / <storey>`, a storey named by its number. What the dock needs to
## know travels as metadata on the root: [constant INFO_META].
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const DungeonDarkness := preload("res://scripts/exploration/dungeon_darkness.gd")
const Pieces := preload("res://scripts/dungeon/blockout/blockout_pieces.gd")
const Falls := preload("res://scripts/dungeon/blockout/blockout_falls.gd")
const Lines := preload("res://scripts/dungeon/blockout/blockout_lines.gd")
const Texts := preload("res://scripts/dungeon/editor/dungeon_editor_texts.gd")
const View := preload("res://scripts/dungeon/dungeon_view.gd")
const Stairs := preload("res://scripts/exploration/mechanisms/stairs.gd")

const INFO_META := &"blockout_info"
## The key of a replaceable piece ([code]blockout_pieces.gd[/code]), on its node.
const KEY_META := &"blockout_key"
const TILE_META := DungeonDarkness.TILE_META

const STRUCTURE := "structure"
const MECHANISMS := "mechanisms"
const LABELS := "labels"
const FALLS := "falls"
const LINKS := "links"
const POINTS := "points"
const ZONES := "zones"
## Invisible: what an asset dropped into the view lands on.
const COLLIDERS := "colliders"
const LAYERS: Array[String] = [
	STRUCTURE, MECHANISMS, LABELS, FALLS, LINKS, POINTS, ZONES, COLLIDERS
]

const STAIRS_COLOR := Color(0.35, 0.80, 1.0)
const LIFT_COLOR := Color(0.35, 1.0, 0.45)
const GATE_COLOR := Color(0.90, 0.55, 1.0)
const ENTRANCE_COLOR := Color(0.30, 1.0, 0.60)
const EXIT_COLOR := Color(0.95, 0.95, 1.0)
const EMERGE_COLOR := Color(0.25, 0.60, 1.0)
const WET_COLOR := Color(0.75, 0.97, 1.0)
const SPAWN_COLOR := Color(1.0, 0.25, 0.25)
const SPECIAL_COLOR := Color(1.0, 0.25, 0.85)

## The markings float this far above the floor, clear of it.
const LIFT_OFF := 0.12
## Kinds whose shape says enough without a name over it, or that [constant POINTS] names.
const UNLABELLED: Array[StringName] = [
	&"stairs", &"bridge", &"guardrail", &"rival_spawn", &"special_spawn"
]

var _dm
var _plan
var _root: Node3D
var _meshes: Dictionary = {}  # size and class -> shared mesh


## The blockout of `dm`, already rendered, built from `plan`. `issues` are the validator's.
func build(dm, plan, issues: Array) -> Node3D:
	_dm = dm
	_plan = plan
	_root = Node3D.new()
	_root.name = "Blockout"
	for layer in LAYERS:
		var node := Node3D.new()
		node.name = layer
		_root.add_child(node)
	_copy_visuals()
	_add_labels()
	var falls := Falls.all(dm)
	_draw_falls(falls)
	_draw_links()
	_draw_points()
	_draw_zones()
	(
		_root
		. set_meta(
			INFO_META,
			{
				"slug": String(plan.slug),
				"storeys": _storeys(),
				"heights": _heights(falls),
				"issues": issues.map(_issue_row),
			}
		)
	)
	_own(_root)
	return _root


# --------------------------------------------------------------------------
# What the game draws
# --------------------------------------------------------------------------


func _copy_visuals() -> void:
	for child in _dm.get_children():
		if not child is Node3D:
			continue
		var key := Pieces.key_of(child)
		if key == "":
			if child.is_in_group("dungeon_mechanism"):
				_copy_flat(child, _storey(MECHANISMS, child.tile.y), child.tile)
			continue
		var tile: Vector3i = (
			child.get_meta(TILE_META) if child.has_meta(TILE_META) else child.get("tile")
		)
		var piece := Node3D.new()
		piece.name = "%s %s" % [key.get_slice(" ", 0), View.tile_name(tile, true)]
		piece.position = child.position
		piece.set_meta(KEY_META, key)
		piece.set_meta(TILE_META, tile)
		_storey(STRUCTURE, tile.y).add_child(piece)
		_copy_flat(child, piece, tile)
		_add_collider(child, tile)


## Copies every visual at or under `node` straight into `into`, at the place it holds in the
## dungeon. Their scripts and the state behind them stay out.
func _copy_flat(node: Node3D, into: Node3D, tile: Vector3i) -> void:
	if node is VisualInstance3D:
		var copy: VisualInstance3D = node.duplicate(0)
		for child in copy.get_children():
			copy.remove_child(child)
			child.free()
		copy.set_script(null)
		# A trap the player has not found yet is hidden from them, not from its designer.
		copy.visible = true
		copy.name = node.name.validate_node_name().lstrip("_@")
		copy.set_meta(TILE_META, tile)
		if copy is MeshInstance3D:
			copy.mesh = _shared(copy.mesh)
		into.add_child(copy)
		copy.transform = _place_of(into).affine_inverse() * _place_of(node)
	for child in node.get_children():
		if child is Node3D:
			_copy_flat(child, into, tile)


## The transform of `node` relative to the dungeon, or to the blockout's root.
func _place_of(node: Node3D) -> Transform3D:
	var at := Transform3D.IDENTITY
	var walked: Node = node
	while walked is Node3D and walked != _dm and walked != _root:
		at = walked.transform * at
		walked = walked.get_parent()
	return at


## One mesh per size: thousands of slabs would otherwise each bring their own.
func _shared(mesh: Mesh) -> Mesh:
	if not (mesh is BoxMesh or mesh is PlaneMesh) or mesh.material != null:
		return mesh
	var key := "%s %s" % [mesh.get_class(), mesh.size]
	if not _meshes.has(key):
		_meshes[key] = mesh
	return _meshes[key]


## A solid for what the game draws as a box, so that an asset dragged from the file system into the
## view lands on the floor or the wall under the mouse.
func _add_collider(node: Node, tile: Vector3i) -> void:
	if not (node is MeshInstance3D and node.mesh is BoxMesh):
		return
	var storey := _storey(COLLIDERS, tile.y)
	var body: StaticBody3D = storey.get_child(0) if storey.get_child_count() > 0 else null
	if body == null:
		body = StaticBody3D.new()
		body.name = "Solid"
		storey.add_child(body)
	var shape := CollisionShape3D.new()
	var key := "shape %s" % node.mesh.size
	if not _meshes.has(key):
		var box := BoxShape3D.new()
		box.size = node.mesh.size
		_meshes[key] = box
	shape.shape = _meshes[key]
	shape.position = node.position
	body.add_child(shape)


# --------------------------------------------------------------------------
# The markings
# --------------------------------------------------------------------------


func _add_labels() -> void:
	for p in _plan.placements:
		if UNLABELLED.has(p["kind"]):
			continue
		var text := Texts.kind_label(p["kind"])
		var type := str(p["props"].get("label", p["props"].get("type", "")))
		if type != "":
			text += "\n" + type
		_label(LABELS, p["tile"], text, 0.8)


## Out over the edge, then down to a dot where the player lands: a colour per height, and a pale
## plate under the dot when it is water that catches them.
func _draw_falls(falls: Array) -> void:
	var by_storey := {}
	for fall in falls:
		var lines: Lines = _lines_of(by_storey, fall["from"].y)
		var color := Falls.color_of(fall)
		var start := _above(fall["from"])
		var edge := _above(fall["air"])
		lines.line(start, edge, color)
		if fall["bottomless"]:
			var end := edge + Vector3.DOWN * 1.5
			lines.arrow(edge, end, color)
			continue
		var landing := _above(fall["to"])
		lines.line(edge, landing, color)
		lines.dot(landing, color, 0.24)
		if fall["water"]:
			lines.dot(landing + Vector3.DOWN * 0.1, WET_COLOR, 0.44)
	_lay_lines(FALLS, by_storey)


func _draw_links() -> void:
	var by_storey := {}
	for child in _dm.get_children():
		if not child.is_in_group("dungeon_mechanism"):
			continue
		var lines: Lines = _lines_of(by_storey, child.tile.y)
		if child is Stairs:
			lines.arrow(
				_above(child.level_link_from()), _above(child.level_link_to()), STAIRS_COLOR
			)
		elif child.has_method("far_end"):
			var from := _above(child.tile)
			for stop in child.path:
				lines.line(from, _above(stop), LIFT_COLOR)
				from = _above(stop)
			lines.dot(from, LIFT_COLOR, 0.3)
		elif child.has_method("is_teleport") and child.is_teleport():
			lines.arrow(_above(child.tile), _above(child.arrival_tile), GATE_COLOR)
	_lay_lines(LINKS, by_storey)


func _draw_points() -> void:
	if _plan.has_entrance:
		_point(_plan.entrance, ENTRANCE_COLOR, Texts.t("UI_DEV_EDITOR_HOVER_ENTRANCE"))
	for tile in _plan.exits:
		_point(tile, EXIT_COLOR, Texts.t("UI_DEV_EDITOR_HOVER_EXIT"))
	for tile in _emerge_tiles():
		_point(tile, EMERGE_COLOR, Texts.t("UI_DEV_3D_EMERGE"))
	for p in _plan.placements:
		if p["kind"] == &"rival_spawn":
			_point(p["tile"], SPAWN_COLOR, Texts.kind_label(p["kind"]))
		elif p["kind"] == &"special_spawn":
			var faction := str(p["props"].get("faction", ""))
			_point(p["tile"], SPECIAL_COLOR, "%s\n%s" % [Texts.kind_label(p["kind"]), faction])


## Where a fall into water comes back up: the dungeon's emerge tile, and those `rules.cfg` gives to
## a body of water of its own (`[water] emerge_from`).
func _emerge_tiles() -> Dictionary:
	var out := {}
	if _dm.layout.has_emerge_tile():
		out[_dm.layout.emerge_tile()] = true
	var own = _plan.rule("water", "emerge_from", {})
	if own is Dictionary:
		for cell in own.values():
			var tile = View.Kinds.parse_tile(String(cell), 0)
			if tile != null:
				out[tile] = true
	return out


## A pole standing on `tile`, with its name.
func _point(tile: Vector3i, color: Color, text: String) -> void:
	var lines := Lines.new()
	var foot := _dm.tile_to_world(tile) as Vector3
	lines.line(foot, foot + Vector3.UP * 0.7, color)
	lines.dot(foot + Vector3.UP * 0.7, color, 0.26)
	_lay_lines(POINTS, {tile.y: lines})
	_label(POINTS, tile, text, 0.95, color)


func _draw_zones() -> void:
	var rank := 0
	for zone in _plan.zones:
		var color := Color.from_hsv(fmod(rank * 0.381966, 1.0), 0.7, 1.0, 0.3)
		rank += 1
		var named := {}
		for tile in _plan.zones[zone]["tiles"]:
			var mi := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2.ONE * _dm.TILE_SIZE
			mi.mesh = _shared(plane)
			if not _meshes.has(color):
				_meshes[color] = Lines.flat_material(color)
			mi.material_override = _meshes[color]
			mi.position = _dm.tile_to_world(tile) + Vector3.UP * 0.03
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_storey(ZONES, tile.y).add_child(mi)
			if not named.has(tile.y):
				named[tile.y] = true
				_label(ZONES, tile, zone, 0.4, Color(color, 1.0))


func _label(
	layer: String, tile: Vector3i, text: String, height: float, color := Color.WHITE
) -> void:
	var label := Label3D.new()
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 40
	label.outline_size = 14
	label.pixel_size = 0.005
	label.modulate = color
	label.position = _dm.tile_to_world(tile) + Vector3.UP * height
	_storey(layer, tile.y).add_child(label)


func _above(tile: Vector3i) -> Vector3:
	return _dm.tile_to_world(tile) + Vector3.UP * LIFT_OFF


func _lines_of(by_storey: Dictionary, y: int) -> Lines:
	if not by_storey.has(y):
		by_storey[y] = Lines.new()
	return by_storey[y]


func _lay_lines(layer: String, by_storey: Dictionary) -> void:
	for y in by_storey:
		for mesh in by_storey[y].meshes():
			_storey(layer, y).add_child(mesh)


# --------------------------------------------------------------------------
# The tree and what goes with it
# --------------------------------------------------------------------------


func _storey(layer: String, y: int) -> Node3D:
	var parent := _root.get_node(layer)
	var name := str(y)
	if not parent.has_node(name):
		var node := Node3D.new()
		node.name = name
		parent.add_child(node)
	return parent.get_node(name)


func _storeys() -> Array[int]:
	var seen := {}
	for layer in _root.get_children():
		for storey in layer.get_children():
			seen[int(String(storey.name))] = true
	var out: Array[int] = []
	out.assign(seen.keys())
	out.sort()
	return out


## The heights found, for the colour key: `{levels, damage, color, count}`, lowest first, a
## bottomless fall last as level 0.
func _heights(falls: Array) -> Array:
	var rows := {}
	for fall in falls:
		var levels: int = 0 if fall["bottomless"] else maxi(fall["levels"], 1)
		if not rows.has(levels):
			rows[levels] = {
				"levels": levels,
				"damage": _dm.fall_damage(levels),
				"color": Falls.color_of(fall),
				"count": 0,
			}
		rows[levels]["count"] += 1
	var order := rows.keys()
	order.sort_custom(func(a, b): return b == 0 or (a != 0 and a < b))
	return order.map(func(levels): return rows[levels])


func _issue_row(issue: Dictionary) -> Dictionary:
	return {
		"severity": "waived" if issue.has("waived") else String(issue["severity"]),
		"tile": issue["tile"],
		"text": Texts.issue_text(issue),
	}


## Everything in the tree belongs to the root, which is what makes it part of the saved scene.
func _own(node: Node) -> void:
	for child in node.get_children():
		child.owner = _root
		_own(child)
