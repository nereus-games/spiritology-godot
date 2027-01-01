@tool
## Has the blockout of a dungeon built by a second Godot, in the background, and tells whether the
## map files have changed since.
##
## The second one runs `scenes/dev/dungeon_blockout.tscn`, where the game's own code builds the
## dungeon. The result is kept in `.godot/`, out of git and out of the game.
extends RefCounted

const SCENE := "res://scenes/dev/dungeon_blockout.tscn"
const FOLDER := "res://.godot/dungeon_blockout/"

var _pid := -1
var _slug: StringName = &""


static func file_of(slug: StringName) -> String:
	return FOLDER + "%s.scn" % slug


static func log_of(slug: StringName) -> String:
	return FOLDER + "%s.log" % slug


## Starts a Godot on `scene` of this project. Returns its process id, or -1.
static func launch(scene: String, args: Array, options: Array = []) -> int:
	var line: Array = options + ["--path", ProjectSettings.globalize_path("res://"), scene, "--"]
	return OS.create_process(OS.get_executable_path(), PackedStringArray(line + args))


func start(slug: StringName, locale: String) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(FOLDER))
	_discard(file_of(slug))  # so that finding it again means this run wrote it
	_slug = slug
	var log_file := ProjectSettings.globalize_path(log_of(slug))
	_pid = launch(
		SCENE, [String(slug), file_of(slug), locale], ["--headless", "--log-file", log_file]
	)
	return _pid > 0


func is_running() -> bool:
	return _pid > 0


## Once the process started by [method start] is over: the blockout it built, or null when it
## failed ([method log_of] says why). Ask only when [method has_ended].
func take_result() -> Node3D:
	_pid = -1
	if not FileAccess.file_exists(file_of(_slug)):
		return null
	var scene := (
		ResourceLoader.load(file_of(_slug), "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
		as PackedScene
	)
	return scene.instantiate() as Node3D if scene != null else null


func has_ended() -> bool:
	return _pid > 0 and not OS.is_process_running(_pid)


## Changes whenever a file the dungeon is built from does: its maps, its rules, its config.
static func fingerprint(slug: StringName) -> String:
	var folder := "res://data/dungeons/%s/" % slug
	var parts: Array[String] = []
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".map") or file == "rules.cfg":
			parts.append("%s %d" % [file, FileAccess.get_modified_time(folder + file)])
	parts.sort()
	var config := "res://data/dungeons/%s.tres" % slug
	if FileAccess.file_exists(config):
		parts.append(str(FileAccess.get_modified_time(config)))
	return ", ".join(parts)


static func _discard(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
