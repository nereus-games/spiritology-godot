## Checks the Dungeon Blockout add-on of the Godot editor: the blockout built from the maps (pieces,
## falls and their heights, what the validator said), how it is shown, picked and copied, that none
## of it ends up in a level scene, and that the game shows that scene in place of what it replaces.
##
## The plugin itself needs the editor and is not run here; everything it calls is.
##
##   godot --headless --path . res://scenes/dev/dungeon_blockout_check.tscn
extends "res://scripts/dev/check_harness.gd"

const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")
const DungeonDarkness := preload("res://scripts/exploration/dungeon_darkness.gd")
const Loader := preload("res://scripts/dungeon/dungeon_loader.gd")
const Parser := preload("res://scripts/dungeon/dungeon_map_parser.gd")
const Plan := preload("res://scripts/dungeon/dungeon_plan.gd")
const Pieces := preload("res://scripts/dungeon/blockout/blockout_pieces.gd")
const Falls := preload("res://scripts/dungeon/blockout/blockout_falls.gd")
const Builder := preload("res://scripts/dungeon/blockout/blockout_builder.gd")
const Level := preload("res://scripts/dungeon/dungeon_level.gd")
const Dressing := preload("res://scripts/dungeon/dungeon_dressing.gd")
const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const Dock := preload("res://addons/dungeon_blockout/dock.gd")
const View := preload("res://addons/dungeon_blockout/blockout_view.gd")
const Process := preload("res://addons/dungeon_blockout/blockout_process.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")

const LAKE := &"norgzevod_frozen_lake"
const TEMP_LEVEL := "user://dungeon_blockout_check_level.tscn"

## Two storeys over a pond and a hole: A2@2 is where everything falls from.
const FLOOR_2 := """[floor]
y = 2
[grid]
:.:
"""
const FLOOR_0 := """[floor]
y = 0
[grid]
E..
"""
const FLOOR_1 := """[floor]
y = 1
[grid]
   ___
   ~.:
   _.#
[tiles]
E3 guardrail edge=W
"""

var _dm: DungeonManager
var _blockout: Node3D


func _ready() -> void:
	await get_tree().process_frame
	_check_falls()
	await _check_the_blockout()
	_check_the_view()
	_check_what_is_saved()
	_check_the_dressing()
	_check_the_dark()
	_check_texts()
	await _check_the_process()
	await _check_the_game()
	_finish()


func _build(maps: Array) -> DungeonManager:
	var plan := Plan.new()
	plan.slug = &"blockout_check"
	var parser := Parser.new()
	for i in maps.size():
		parser.read_floor(plan, maps[i], "map_%d" % i)
	var dm := DungeonManager.new()
	add_child(dm)
	Loader.build_plan(plan, dm)
	dm.render_grid()
	return dm


func _check_falls() -> void:
	print("== falls")
	var dm := _build([FLOOR_0, FLOOR_1, FLOOR_2])
	var by_edge := {}
	for fall in Falls.all(dm):
		by_edge[[fall["from"], fall["air"]]] = fall
	var two: Dictionary = by_edge.get([Vector3i(1, 2, 0), Vector3i(0, 2, 0)], {})
	_check(
		two.get("to") == Vector3i(0, 0, 0), "off a ledge, down to the floor two below (%s)" % two
	)
	_check(two.get("levels") == 2, "...and its height is 2")
	# E2@1 is (4, 1, 1): water to the west, a hole to the east.
	var hole: Dictionary = by_edge.get([Vector3i(4, 1, 1), Vector3i(5, 1, 1)], {})
	_check(hole.get("bottomless", false), "a hole with nothing below is a bottomless fall")
	_check(
		not by_edge.has([Vector3i(4, 1, 1), Vector3i(3, 1, 1)]),
		"water on the same level is no fall: nobody walks into it"
	)
	_check(not by_edge.has([Vector3i(4, 1, 2), Vector3i(5, 1, 2)]), "nor is a step against a wall")
	_check(
		Falls.color_of(two) != Falls.color_of({"levels": 1, "bottomless": false}),
		"a fall of 2 has not the colour of a fall of 1"
	)
	_check(Falls.color_of(hole) == Falls.BOTTOMLESS_COLOR, "...nor a bottomless one")
	dm.free()
	# The guardrail: the same ledge with and without.
	var ledge := "[floor]\ny = 1\n[grid]\n_.\n[tiles]\nB1 guardrail edge=W\n"
	var ground := "[floor]\ny = 0\n[grid]\nE.\n"
	var barred := _build([ground, ledge])
	_check(_falls_between(barred, Vector3i(1, 1, 0), Vector3i(0, 1, 0)) == 0, "a guardrail bars it")
	barred.free()
	var open := _build([ground, ledge.get_slice("[tiles]", 0)])
	_check(
		_falls_between(open, Vector3i(1, 1, 0), Vector3i(0, 1, 0)) == 1, "...and without, it falls"
	)
	open.free()


func _falls_between(dm, from: Vector3i, air: Vector3i) -> int:
	return (
		Falls
		. all(dm)
		. filter(func(f: Dictionary) -> bool: return f["from"] == from and f["air"] == air)
		. size()
	)


func _check_the_blockout() -> void:
	print("== the blockout of the lake")
	_dm = DungeonManager.new()
	add_child(_dm)
	var built := Loader.build(LAKE, _dm)
	_dm.render_grid()
	await get_tree().process_frame
	_blockout = Builder.new().build(_dm, built["plan"], built["issues"])
	# As the editor gets it: written, then read back.
	var scene := PackedScene.new()
	_check(scene.pack(_blockout) == OK, "it packs into a scene")
	_blockout.free()
	_blockout = scene.instantiate()

	var in_game := Pieces.all(_dm)
	var in_editor := {}
	var scripted := 0
	for node in _blockout.find_children("*", "", true, false):
		if node.get_script() != null:
			scripted += 1
		if node.has_meta(Builder.KEY_META):
			in_editor[node.get_meta(Builder.KEY_META)] = true
	_check(scripted == 0, "it holds no script (%d)" % scripted)
	_check(in_game.size() > 500, "the game's dungeon has pieces to replace (%d)" % in_game.size())
	_check(
		in_game.has_all(in_editor.keys()) and in_editor.has_all(in_game.keys()),
		"the editor and the game name the same pieces (%d, %d)" % [in_editor.size(), in_game.size()]
	)
	var layout = _dm.layout
	_check(_count(in_game, "wall") == layout.wall_tiles().size(), "every wall is a piece")
	_check(_count(in_game, "water") == layout.water_tiles().size(), "...and every tile of water")
	_check(_count(in_game, "stairs") > 0, "...and the stairs")
	var key := Pieces.make_key("wall", layout.wall_tiles().keys()[0])
	_check(in_game[key].position.distance_to(_piece(key).position) < 0.001, "...at the same place")

	var info: Dictionary = _blockout.get_meta(Builder.INFO_META)
	_check(
		info["storeys"] == [-2, -1, 0, 1, 2], "its storeys, lowest first (%s)" % [info["storeys"]]
	)
	_check(info["issues"].size() == built["issues"].size(), "the validator's issues come along")
	var total := 0
	for row in info["heights"]:
		total += row["count"]
	_check(total == Falls.all(_dm).size(), "the colour key counts every fall (%d)" % total)
	var fall_meshes := _blockout.get_node(Builder.FALLS).find_children(
		"*", "MeshInstance3D", true, false
	)
	_check(fall_meshes.size() >= info["heights"].size(), "...and they are drawn")

	_dm.plan.rules["water"]["emerge_from"] = {"M15@0": "L17@0"}
	var builder := Builder.new()
	builder._dm = _dm
	builder._plan = _dm.plan
	_check(
		builder._emerge_tiles().has_all([Vector3i(5, 0, 24), Vector3i(11, 0, 16)]),
		(
			"a body of water's own emerge tile is marked beside the dungeon's (%s)"
			% [builder._emerge_tiles().keys()]
		)
	)
	_dm.plan.rules["water"].erase("emerge_from")


func _count(pieces: Dictionary, piece: String) -> int:
	return pieces.keys().filter(func(k: String) -> bool: return k.begins_with(piece + " ")).size()


func _piece(key: String) -> Node3D:
	for node in _blockout.get_node(Builder.STRUCTURE).find_children("*", "Node3D", true, false):
		if node.get_meta(Builder.KEY_META, "") == key:
			return node
	return null


func _check_the_view() -> void:
	print("== looking at it")
	var level := _new_level()
	var view := View.new()
	view.show_blockout(level, _blockout)
	_check(view.is_shown() and _blockout.get_parent() == level, "it stands under the level scene")
	_check(not _blockout.get_node(Builder.ZONES).visible, "zones start hidden")
	var down := Vector3.DOWN
	var over := Vector3(20, 20, 20)
	_check(view.pick(over, down) == "floor 20,0,20", "a click from above picks the floor there")
	_check(view.pick(over + Vector3(2, 0, 0), down, true) != "", "Shift adds a second")
	_check(view.picked.size() == 2, "...to the first")
	view.pick(over + Vector3(2, 0, 0), down, true)
	_check(Array(view.picked) == ["floor 20,0,20"], "...and takes it back on a second click")
	_check(view.pick(Vector3(500, 20, 500), down) == "", "a click beside the dungeon picks nothing")

	view.hidden_storeys[0] = true
	view.refresh()
	var below := view.piece_at(over, down)
	_check(below != "floor 20,0,20", "a hidden storey is not picked (%s)" % below)
	view.hidden_storeys.clear()
	view.refresh()

	var mat: StandardMaterial3D = _piece("floor 20,0,20").get_child(0).material_override
	_check(mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, "opaque with no dressing")
	var copy := view.copy_of("floor 20,0,20")
	level.art().add_child(copy)
	view.refresh()
	_check(mat.albedo_color.a < 0.5, "see-through once there is some")
	_check(
		copy.position.distance_to(_dm.tile_to_world(Vector3i(20, 0, 20))) < 0.1,
		"a copy stands where its piece does (%s)" % copy.position
	)
	var copied: StandardMaterial3D = copy.material_override
	_check(copied != mat and copied.albedo_color.a == 1.0, "...with a material of its own, opaque")
	var late := view.copy_of("floor 20,0,20")
	_check(late.material_override.albedo_color.a == 1.0, "...even copied while it is see-through")
	late.free()
	view.see_through = false
	view.refresh()
	_check(mat.albedo_color.a == 1.0, "opaque again when asked")

	level.replaced = ["floor 20,0,20"]
	view.refresh()
	_check(not _piece("floor 20,0,20").visible, "a replaced piece is not drawn")
	_check(view.piece_at(over, down) != "floor 20,0,20", "...nor picked")
	view.show_replaced = true
	view.refresh()
	_check(
		view.piece_at(over, down) == "floor 20,0,20", "...unless they are shown, to bring it back"
	)

	var dock := Dock.new(view)
	add_child(dock)
	dock.update_level()
	_check(dock.storey_box.get_child_count() == 5, "the panel lists the five storeys")
	_check(dock.issue_box.get_child_count() == view.info["issues"].size(), "...and the issues")
	dock.storey_box.get_child(0).button_pressed = false
	_check(view.hidden_storeys.has(-2), "unchecking a storey hides it")
	dock.free()
	view.hidden_storeys.clear()
	view.clear()
	level.free()


func _new_level() -> Node3D:
	var level: Node3D = Level.create(LAKE).instantiate()
	add_child(level)
	return level


func _check_what_is_saved() -> void:
	print("== what is saved")
	var level := _new_level()
	_check(level.slug == LAKE and level.art() != null, "a new level names its dungeon, and has Art")
	var view := View.new()
	view.show_blockout(level, load_blockout())
	var box := _box(Vector3(20, 0.5, 20), Vector3.ONE)
	level.art().add_child(box)
	box.owner = level
	view.hidden_storeys[0] = true
	view.refresh()
	_check(not box.visible, "hiding a storey hides what was placed on it")
	level.notification(NOTIFICATION_EDITOR_PRE_SAVE)
	var saved := PackedScene.new()
	saved.pack(level)
	level.notification(NOTIFICATION_EDITOR_POST_SAVE)
	_check(not box.visible, "...still after a save")
	var back := saved.instantiate()
	_check(back.get_child_count(true) == 1, "the file holds Art, and no blockout")
	_check(back.art().get_child(0).visible, "...and what a filter hides is not saved hidden")
	back.free()
	view.clear()
	_check(box.visible, "closing the blockout lifts the filters")
	_check(level.get_child_count(true) == 1, "...and leaves nothing behind")
	level.free()


func load_blockout() -> Node3D:
	return Builder.new().build(_dm, _dm.plan, [])


func _box(at: Vector3, size: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	mi.mesh.size = size
	mi.position = at
	return mi


func _check_the_dressing() -> void:
	print("== in the game")
	var level: Node3D = Level.create(LAKE).instantiate()
	level.art().add_child(_box(Vector3(20, 0.5, 20), Vector3.ONE))
	level.art().add_child(_box(Vector3(20.5, 1.5, 30), Vector3(1.8, 3, 0.8)))
	_check(
		level.tiles_of(level.art().get_child(0)) == [Vector3i(20, 0, 20)],
		"a block the size of a tile stands on that tile alone"
	)
	var wide: Array = level.tiles_of(level.art().get_child(1))
	_check(
		wide.size() == 6 and wide.has(Vector3i(21, 2, 30)),
		"a big one on all it covers (%s)" % [wide]
	)
	level.replaced = ["floor 20,0,20"]
	Dressing.lay(_dm, level)
	var pieces := Pieces.all(_dm)
	_check(not pieces["floor 20,0,20"].visible, "what a model replaces is not drawn")
	_check(pieces["floor 22,0,20"].visible, "...and its neighbours are")
	_check(_dm.is_floor(Vector3i(20, 0, 20)), "...but it can still be walked on")
	level.free()
	for key in pieces:
		pieces[key].visible = true
	var all: Node3D = Level.create(LAKE).instantiate()
	all.blockout_in_game = false
	Dressing.lay(_dm, all)
	var drawn := pieces.values().filter(func(n: Node3D) -> bool: return n.visible).size()
	_check(drawn == 0, "a level that does without the blockout draws none of it (%d)" % drawn)
	var chests := 0
	for child in _dm.get_children():
		if child.is_in_group("dungeon_mechanism") and not pieces.values().has(child):
			chests += 1 if child.visible else 0
	_check(chests > 10, "...and keeps its traps, chests and gates (%d)" % chests)
	all.free()
	for key in pieces:
		pieces[key].visible = true


func _check_the_dark() -> void:
	print("== in the dark")
	var level: Node3D = Level.create(LAKE).instantiate()
	level.art().add_child(_box(Vector3(20, 0.5, 20), Vector3.ONE))
	Dressing.lay(_dm, level)
	var darkness = _dm.get_node(DungeonDarkness.NODE_NAME)
	darkness._applied = true  # everything is unseen: no player stands in this dungeon
	darkness._shade(level, [])
	var seen: bool = _dm.sight.tile_visible(Vector3i(20, 0, 20))
	_check(
		darkness.is_blacked(level.art().get_child(0)) != seen,
		"a model is blacked out exactly when its tile is unseen (seen: %s)" % seen
	)
	darkness._applied = false
	level.free()


func _check_texts() -> void:
	print("== texts")
	var used := {}
	var re := RegEx.create_from_string('"(UI_DEV_3D_[A-Z_]+)"')
	var folder := "res://addons/dungeon_blockout/"
	var sources := FileAccess.get_file_as_string(
		"res://scripts/dungeon/blockout/blockout_builder.gd"
	)
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".gd"):
			sources += FileAccess.get_file_as_string(folder + file)
	for hit in re.search_all(sources):
		used[hit.get_string(1)] = true
	for hit in RegEx.create_from_string('_button\\([^"]*"(UI_DEV_3D_[A-Z_]+)"').search_all(sources):
		used[hit.get_string(1) + "_TIP"] = true
	for locale in ["en", "fr"]:
		var po: Translation = load("res://translations/%s.po" % locale)
		var missing := used.keys().filter(
			func(key: String) -> bool: return String(po.get_message(key)) == ""
		)
		_check(missing.is_empty(), "every text of the add-on exists in %s %s" % [locale, missing])
		var idle: Array = []
		for key in po.get_message_list():
			if String(key).begins_with("UI_DEV_3D_") and not used.has(String(key)):
				idle.append(key)
		_check(idle.is_empty(), "...and none is there for nothing %s" % [idle])


func _check_the_process() -> void:
	print("== the process that builds it")
	_check(Process.fingerprint(LAKE).contains("floor_0.map"), "the map files are watched")
	var process := Process.new()
	_check(process.start(LAKE, "fr"), "a second Godot starts")
	var until := Time.get_ticks_msec() + 40000
	while not process.has_ended() and Time.get_ticks_msec() < until:
		await get_tree().create_timer(0.1).timeout
	var made := process.take_result()
	_check(made != null, "...and hands the blockout over")
	if made != null:
		_check(
			made.get_meta(Builder.INFO_META)["slug"] == String(LAKE), "...of the dungeon asked for"
		)
		made.free()


## From the level file to the exploration scene, as the game does it.
func _check_the_game() -> void:
	print("== a dungeon entered")
	_dm.free()
	var level: Node3D = Level.create(LAKE).instantiate()
	var box := _box(Vector3(20, 0.5, 20), Vector3.ONE)
	box.name = "Statue"
	level.art().add_child(box)
	box.owner = level
	level.replaced = ["floor 20,0,20"]
	var scene := PackedScene.new()
	scene.pack(level)
	level.free()
	ResourceSaver.save(scene, TEMP_LEVEL)
	Dressing.path_override = TEMP_LEVEL
	ScenarioCatalog.selected_dungeon = LAKE
	var exploration := EXPLORATION.instantiate()
	add_child(exploration)
	await get_tree().process_frame
	var dm = exploration.get_node("DungeonManager")
	_check(dm.has_node("Level/Art/Statue"), "the model placed in the editor is in the dungeon")
	_check(not Pieces.all(dm)["floor 20,0,20"].visible, "...and the floor it replaces is not drawn")
	exploration.free()
	Dressing.path_override = ""
	ScenarioCatalog.selected_dungeon = &""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_LEVEL))
