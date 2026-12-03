## Headless check on two pieces of encounter-screen feedback: the turn-order cell's badge when an
## ability has made an individual likelier to Talk or Meditate (Hyping Up and the like), and the
## cells sliding to their new place when the turn order changes.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_ui_feedback_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends Node

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const TimelineEntry := preload("res://scripts/ui/encounter_timeline_entry.gd")

var _fails: Array[String] = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  OK   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fails.append(label)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin([&"ravbak", &"razel"], [&"kalilk", &"skorpis"], {}, [], 5)
	for i in 3:
		await get_tree().process_frame
	await _check_weight_badge(ui)
	await _check_slide(ui)
	ui.queue_free()
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)


func _entry_of(ui, individual):
	for c in ui._timeline_row.get_children():
		if not c.is_queued_for_deletion() and c.get_meta("individual", null) == individual:
			return c
	return null


func _check_weight_badge(ui) -> void:
	print("[the weight badge]")
	var m: EncounterManager = ui._manager
	var rival: EncounterIndividual = m.rivals[0]
	_check(TimelineEntry.weight_text(rival) == "", "no weight, no badge")
	rival.add_action_weight(EncounterAction.Kind.TALK, 0.36)
	ui._refresh_timeline()
	await get_tree().process_frame
	var expected := String(TranslationServer.translate(&"UI_TIMELINE_TALK_MORE")) % 36
	var entry = _entry_of(ui, rival)
	_check(
		entry != null and entry._weight_label.text == expected,
		"a rival made likelier to Talk says so (%s)" % (entry._weight_label.text if entry else "")
	)
	var other = _entry_of(ui, m.rivals[1])
	_check(other != null and other._weight_label.text == "", "the other rival shows nothing")
	rival.add_action_weight(EncounterAction.Kind.MEDITATE, 0.5)
	_check(
		TimelineEntry.weight_text(rival).contains(
			String(TranslationServer.translate(&"UI_TIMELINE_MEDITATE_MORE")) % 50
		),
		"and Meditate when that is weighted too"
	)


func _check_slide(ui) -> void:
	print("[cells slide when the order changes]")
	var m: EncounterManager = ui._manager
	ui._refresh_timeline()
	await get_tree().process_frame
	await get_tree().process_frame
	var order: Array = m.timeline.order
	var first = order[0]
	var last = order[order.size() - 1]
	var middle = order[1]
	# The first and the last swap places; the others stay.
	order[0] = last
	order[order.size() - 1] = first
	ui._refresh_timeline()
	var stale := 0
	for c in ui._timeline_row.get_children():
		if c.is_queued_for_deletion():
			stale += 1
	_check(stale == 0, "the old cells leave the row at once (%d left)" % stale)
	_check(ui._timeline_row.modulate.a == 0.0, "the reordered row hides while it lays out")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(ui._timeline_row.modulate.a == 1.0, "and shows again once the slide starts")
	var moved = _entry_of(ui, first)
	var stayed = _entry_of(ui, middle)
	_check(moved != null and moved.is_sliding(), "a cell that changed place slides")
	_check(
		moved != null and absf(moved._body.position.x) > 1.0,
		"it starts off its new place (%.0f px)" % (moved._body.position.x if moved else 0.0)
	)
	_check(stayed != null and not stayed.is_sliding(), "a cell that kept its place does not")
	await get_tree().create_timer(TimelineEntry.SLIDE_TIME + 0.2).timeout
	_check(moved != null and absf(moved._body.position.x) < 0.5, "it ends at its new place")
	ui._refresh_timeline()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not _entry_of(ui, first).is_sliding(), "a refresh with the same order slides nothing")
	# A rival's turn and the end of the round run in one go: the row is rebuilt, then rebuilt
	# again for the new order before it has laid the first rebuild out.
	ui._refresh_timeline()
	order[0] = first
	order[order.size() - 1] = last
	ui._refresh_timeline()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(
		not _entry_of(ui, middle).is_sliding(),
		"two rebuilds in one frame: a cell that kept its place still does not slide"
	)
	_check(_entry_of(ui, last).is_sliding(), "and one that moved does")
