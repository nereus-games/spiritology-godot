## What the dungeon editor opens on, handed over by the screen that opens it (the Dungeons tab of
## the dev picker): a dungeon to edit, or the name of a new one to create.
##
## A static, like `ScenarioCatalog.selected_dungeon`: the scene change forgets everything else.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const Parser := preload("res://scripts/dungeon/dungeon_map_parser.gd")

## The slug of the dungeon to edit or create.
static var slug: StringName = &""
## True when `slug` is a new dungeon: the editor starts empty instead of reading files.
static var create := false


static func edit(existing: StringName) -> void:
	slug = existing
	create = false


static func new_dungeon(new_slug: StringName) -> void:
	slug = new_slug
	create = true


## `-- <slug>` after the scene on the command line: how the Godot editor's Dungeon Blockout add-on
## opens a dungeon here. Only when no screen of the game has said what to open.
static func read_command_line() -> void:
	var args := OS.get_cmdline_user_args()
	if slug == &"" and not args.is_empty() and Parser.slugs().has(StringName(args[0])):
		edit(StringName(args[0]))
