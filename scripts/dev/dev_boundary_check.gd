## Checks that the game does not need its dev folders: an export must be able to leave out
## `scripts/dev/` and `scenes/dev/`. A preload, or a resource a scene refers to, would keep them in
## (or break the build without them); only the two doors below may name them, by path.
##
##   godot --headless --path . res://scenes/dev/dev_boundary_check.tscn
extends "res://scripts/dev/check_harness.gd"

const DevScenarios := preload("res://scripts/dungeon/dev_scenarios.gd")
const DungeonCatalog := preload("res://scripts/dungeon/dungeon_catalog.gd")

const ROOTS: Array[String] = [
	"res://autoloads", "res://scripts", "res://scenes", "res://resources", "res://data"
]
const DEV: Array[String] = ["res://scripts/dev", "res://scenes/dev"]
## The files allowed to name a dev path: they check it exists before using it.
const DOORS: Array[String] = [
	"res://scripts/dungeon/dev_scenarios.gd", "res://autoloads/transition_manager.gd"
]


func _ready() -> void:
	await get_tree().process_frame
	var files: Array[String] = []
	for root in ROOTS:
		_collect(root, files)
	_check(files.size() > 200, "the shipped files are read (%d)" % files.size())
	var offenders: Array[String] = []
	var preloaded: Array[String] = []
	for path in files:
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if line.strip_edges().begins_with("#") or not _names_dev(line):
				continue
			if not DOORS.has(path):
				offenders.append(path)
			elif line.contains("load(") or line.contains("ext_resource"):
				preloaded.append(path)
	_check(offenders.is_empty(), "no shipped file refers to a dev folder %s" % [offenders])
	_check(preloaded.is_empty(), "the two doors hold a path, not a preload %s" % [preloaded])

	_check(DevScenarios.available(), "the scenarios are there in the project")
	var shown: Array = DungeonCatalog.on_world_map()
	_check(shown.size() > DungeonCatalog.real_dungeons().size(), "...and theirs are on the map")
	_finish()


func _names_dev(line: String) -> bool:
	return DEV.any(func(folder: String) -> bool: return line.contains(folder + "/"))


func _collect(folder: String, into: Array[String]) -> void:
	if DEV.has(folder):
		return
	for sub in DirAccess.get_directories_at(folder):
		_collect(folder.path_join(sub), into)
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() in ["gd", "tscn", "tres"]:
			into.append(folder.path_join(file))
