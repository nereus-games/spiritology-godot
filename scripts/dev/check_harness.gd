## What every headless check shares: [method _check] records a result, [method _finish] prints
## the verdict and quits with the code `tools/run_checks.sh` reads. A check extends it by path,
## `extends "res://scripts/dev/check_harness.gd"`, and runs as a start scene rather than through
## --script, which would leave the autoloads out.
extends Node

var _fails: Array[String] = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  OK   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fails.append(label)


func _finish() -> void:
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)
