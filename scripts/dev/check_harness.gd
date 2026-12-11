## What every headless check shares: [method _check] records a result, [method _finish] prints
## the verdict and quits with the code `tools/run_checks.sh` reads. A check extends it by path,
## `extends "res://scripts/dev/check_harness.gd"`, and runs as a start scene rather than through
## --script, which would leave the autoloads out.
extends Node

var _fails: Array[String] = []

## The [BalanceData] fields that make a rival Forlorn: the base chance and the doc's modifiers.
const FORLORN_ODDS: Array[String] = [
	"forlorn_chance",
	"forlorn_bonus_main_origin",
	"forlorn_bonus_teammate_origin",
	"forlorn_bonus_page_complete",
	"forlorn_bonus_all_pages_complete",
]


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  OK   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fails.append(label)


## No rival turns Forlorn, whatever the duo or the encyclopaedia: for a check whose bounds a
## Forlorn member's larger maximums would break. Returns the odds to hand back to
## [method _restore_forlorn_odds].
func _no_forlorn() -> Dictionary:
	var balance := BalanceData.current()
	var saved := {}
	for field in FORLORN_ODDS:
		saved[field] = balance.get(field)
		balance.set(field, 0.0)
	return saved


func _restore_forlorn_odds(saved: Dictionary) -> void:
	var balance := BalanceData.current()
	for field in saved:
		balance.set(field, saved[field])


## No Coal Vetch agent comes into an encounter: for a check whose individuals a rival joining
## half-way would upset. Every player character's first Use Ability may call one otherwise.
func _no_coal_vetch() -> void:
	BalanceData.current().coal_vetch_chance = 0.0


func _finish() -> void:
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)
