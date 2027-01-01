## Builds the blockout of a dungeon from its map files and saves it as a scene, for the Dungeon
## Blockout add-on of the Godot editor, which starts this in a Godot of its own.
##
##   godot --headless --path . res://scenes/dev/dungeon_blockout.tscn -- <slug> <out.scn> [locale]
##
## A process of its own because the game's scripts do not run inside the editor (they are no
## `@tool` scripts, and the autoloads are not there): here they do, so the blockout is built by the
## very code that builds the dungeon for the player. It takes about two seconds, and the editor
## stays free meanwhile.
##
## Exit code: 0 on success, 1 when the scene could not be written, 2 for a usage error.
extends Node

const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")
const Loader := preload("res://scripts/dungeon/dungeon_loader.gd")
const Parser := preload("res://scripts/dungeon/dungeon_map_parser.gd")
const Builder := preload("res://scripts/dungeon/blockout/blockout_builder.gd")


func _ready() -> void:
	await get_tree().process_frame
	get_tree().quit(await _run(OS.get_cmdline_user_args()))


func _run(args: PackedStringArray) -> int:
	if args.size() < 2:
		printerr("usage: dungeon_blockout.tscn -- <slug> <out.scn> [locale]")
		return 2
	if not Parser.slugs().has(StringName(args[0])):
		printerr("[blockout] no dungeon '%s' (have: %s)" % [args[0], ", ".join(Parser.slugs())])
		return 2
	if args.size() > 2:
		TranslationServer.set_locale(args[2])
	var blockout: Node3D = await make(self, StringName(args[0]))
	var error := save(blockout, args[1])
	blockout.free()
	if error != OK:
		printerr("[blockout] cannot write %s: %s" % [args[1], error_string(error)])
		return 1
	print("[blockout] %s -> %s" % [args[0], args[1]])
	return 0


## The blockout of `slug`, built under `host`, which has to be in the tree.
static func make(host: Node, slug: StringName) -> Node3D:
	var dm := DungeonManager.new()
	host.add_child(dm)
	var built := Loader.build(slug, dm)
	dm.render_grid()
	await host.get_tree().process_frame  # mechanisms that finish their look a frame later
	var blockout := Builder.new().build(dm, built["plan"], built["issues"])
	dm.queue_free()
	return blockout


static func save(blockout: Node3D, path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var scene := PackedScene.new()
	var error := scene.pack(blockout)
	return error if error != OK else ResourceSaver.save(scene, path)
