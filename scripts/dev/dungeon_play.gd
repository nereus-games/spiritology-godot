## Enters a dungeon built from its map files straight away, without the menus.
##
##   godot --path . res://scenes/dev/dungeon_play.tscn -- <slug>
##
## What the Play button of the Dungeon Blockout add-on starts.
extends Node

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const Parser := preload("res://scripts/dungeon/dungeon_map_parser.gd")


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not Parser.slugs().has(StringName(args[0])):
		printerr("usage: dungeon_play.tscn -- <slug>  (have: %s)" % ", ".join(Parser.slugs()))
		get_tree().quit(2)
		return
	ScenarioCatalog.selected_dungeon = StringName(args[0])
	await get_tree().process_frame
	get_tree().change_scene_to_file("res://scenes/exploration/exploration.tscn")
