## Loads every GDScript file in the project, in one process, and fails on any that does not
## compile.
##
## The quick counterpart of `tools/parse_check.sh`, which parses each file with --check-only in
## a Godot of its own: that is the strictest sweep, and CI runs it, but it starts Godot once per
## file. Here the whole project loads in about two seconds, and since this runs as a start scene
## the autoloads are registered: no false positive to filter out.
##
## What it covers that the other checks do not: a script that no check ever loads (a dev tool,
## an ability nobody has tested) can be broken with nothing saying so.
##
## A script whose DEPENDENCY does not compile may load without complaint here; the dependency
## itself is reported, which is the file to fix.
##
## Run with: Godot --headless --path . res://scenes/dev/script_load_check.tscn
extends "res://scripts/dev/check_harness.gd"


func _ready() -> void:
	await get_tree().process_frame
	var files: Array[String] = []
	_collect("res://", files)
	var broken := 0
	for path in files:
		var script: Script = load(path)
		# An abstract script compiles but cannot be instantiated: only a failed compile counts.
		if script == null or not (script.can_instantiate() or script.is_abstract()):
			_check(false, "%s compiles" % path)
			broken += 1
	_check(files.size() > 100, "the sweep found the project's scripts (%d)" % files.size())
	_check(broken == 0, "every script compiles")
	_finish()


## Every .gd under [param dir], hidden directories (.godot, .claude…) left out.
func _collect(dir: String, out: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with("."):
			_collect(dir.path_join(sub), out)
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".gd"):
			out.append(dir.path_join(file))
