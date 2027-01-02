## Headless check on encounter-screen feedback: the turn-order cell's badge when an ability has
## made an individual likelier to Talk or Meditate (Hyping Up and the like), the cells sliding to
## their new place when the turn order changes, the weakness an unknown rival shows, the shake of
## whoever loses DEN, and the active name fading in and out.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_ui_feedback_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const HurtFeedback := preload("res://scripts/ui/hurt_feedback.gd")
const TimelineEntry := preload("res://scripts/ui/encounter_timeline_entry.gd")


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
	_check_forced_weakness(ui)
	await _check_hurt(ui)
	await _check_hurt_while_sliding(ui)
	await _check_name_fade(ui)
	ui.queue_free()
	_finish()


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


func _icon_of(ui, individual) -> String:
	return _entry_of(ui, individual)._weakness_icon.texture.resource_path


func _check_forced_weakness(ui) -> void:
	print("[the weakness of a rival not in the encyclopaedia]")
	var m: EncounterManager = ui._manager
	var rival: EncounterIndividual = m.rivals[0]
	GameSession.reset()
	ui._debug_view = false
	rival.weakness_hidden = false
	rival.reset_weakness()
	ui._refresh_timeline()
	_check(_icon_of(ui, rival) == TimelineEntry.ICON_UNKNOWN, "its own weakness is not shown")
	rival.override_weakness(GameEnums.Energy.ARCANE)
	ui._refresh_timeline()
	var arcane: String = TimelineEntry.WEAKNESS_ICONS[GameEnums.Energy.ARCANE]
	_check(_icon_of(ui, rival) == arcane, "one an ability gave it is")
	_check(_entry_of(ui, rival)._den_label.text == "", "...and still not its density")
	rival.override_weakness(GameEnums.Energy.NONE)
	ui._refresh_timeline()
	_check(
		_icon_of(ui, rival) == TimelineEntry.ICON_NONE, "a weakness an ability removed shows too"
	)
	rival.hide_weakness()
	ui._refresh_timeline()
	_check(_icon_of(ui, rival) == TimelineEntry.ICON_UNKNOWN, "a hidden weakness stays hidden")
	rival.weakness_hidden = false
	rival.reset_weakness()
	ui._refresh_timeline()
	_check(_icon_of(ui, rival) == TimelineEntry.ICON_UNKNOWN, "unknown again once it wears off")
	ui._debug_view = true
	ui._refresh_timeline()


func _art_of(ui, individual) -> Control:
	for c in ui._rivals_row.get_children():
		if not c.is_queued_for_deletion() and c.get_meta("individual", null) == individual:
			return c
	return null


func _at_rest(part: Control) -> bool:
	return (
		not HurtFeedback.is_playing(part)
		and part.offset_transform_position == Vector2.ZERO
		and part.self_modulate == Color.WHITE
	)


func _check_hurt(ui) -> void:
	print("[losing DEN]")
	var m: EncounterManager = ui._manager
	var rival: EncounterIndividual = m.rivals[0]
	var character: EncounterIndividual = m.players[0]
	var art := _art_of(ui, rival)
	await get_tree().create_timer(HurtFeedback.DURATION + 0.1).timeout
	rival.lock_den()
	rival.apply_damage(10)
	rival.den_locked = false
	rival.apply_damage(0)
	_check(_at_rest(art), "a hit that costs no DEN shakes nothing")
	rival.apply_damage(5)
	_check(HurtFeedback.is_playing(art), "a rival that loses DEN shakes centre screen")
	_check(_at_rest(_art_of(ui, m.rivals[1])), "...and not the other one")
	_check(not HurtFeedback.is_playing(_entry_of(ui, rival)._frame), "...nor its cell in the order")
	var furthest := 0.0
	var flashed := false
	for i in 200:
		if i == 5:
			rival.apply_damage(5)  # on top of the first
		if i == 8:
			rival.apply_damage(rival.den)
			ui._refresh_timeline()
		if i > 8 and not HurtFeedback.is_playing(art):
			break
		furthest = maxf(furthest, absf(art.offset_transform_position.x))
		flashed = flashed or art.self_modulate != Color.WHITE
		await get_tree().create_timer(0.01).timeout
	_check(furthest > 1.0 and furthest <= ui.HURT_SHAKE, "it moves (%.1f px)" % furthest)
	_check(flashed, "...and flashes")
	_check(_at_rest(art), "three hits, the last dissolving it: it ends at rest")
	_check(is_equal_approx(art.modulate.a, 0.25), "...faded, as a dissolved rival is")
	rival.den = rival.max_den

	character.apply_damage(5)
	_check(
		HurtFeedback.is_playing(_entry_of(ui, character)._frame),
		"a player character shakes in the turn order"
	)
	# What every turn does, and several run within one frame.
	ui._refresh_timeline()
	ui._refresh_timeline()
	var frame: Control = _entry_of(ui, character)._frame
	_check(HurtFeedback.is_playing(frame), "...and goes on when the row is rebuilt")
	_check(
		not HurtFeedback.is_playing(_entry_of(ui, m.players[1])._frame), "...its teammate does not"
	)
	await get_tree().create_timer(HurtFeedback.DURATION + 0.1).timeout
	_check(_at_rest(frame) and frame.modulate == Color.WHITE, "it ends at rest")
	ui._refresh_timeline()
	_check(
		not HurtFeedback.is_playing(_entry_of(ui, character)._frame),
		"a rebuild after that does not play it again"
	)


func _check_hurt_while_sliding(ui) -> void:
	print("[hurt as its cell slides]")
	var m: EncounterManager = ui._manager
	var order: Array = m.timeline.order
	await get_tree().process_frame
	await get_tree().process_frame
	var character: EncounterIndividual = m.players[0]
	var here := order.find(character)
	var there := 0 if here >= 2 else order.size() - 1
	order[here] = order[there]
	order[there] = character
	character.apply_damage(5)
	ui._refresh_timeline()
	await get_tree().process_frame
	await get_tree().process_frame
	var cell = _entry_of(ui, character)
	_check(cell.is_sliding() and HurtFeedback.is_playing(cell._frame), "both play together")
	await get_tree().create_timer(HurtFeedback.DURATION + 0.2).timeout
	_check(
		_at_rest(cell._frame) and absf(cell._body.position.x) < 0.5,
		"and the cell ends in its place"
	)


func _check_name_fade(ui) -> void:
	print("[the active name]")
	var m: EncounterManager = ui._manager
	var who: EncounterIndividual = m.players[0]
	var acting = ui._acting_individual
	ui._acting_individual = who
	ui._refresh_timeline()
	var label: Label = _entry_of(ui, who)._name_label
	var other: Label = _entry_of(ui, m.players[1])._name_label
	var lowest := 1.0
	var highest := 0.0
	var steady := true
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < TimelineEntry.NAME_FADE_PERIOD * 1100.0:
		await get_tree().create_timer(0.05).timeout
		var now := label.modulate.a
		lowest = minf(lowest, now)
		highest = maxf(highest, now)
		steady = steady and other.modulate.a == 1.0
	_check(lowest < 0.5 and highest > 0.9, "it fades out and in (%.2f to %.2f)" % [lowest, highest])
	_check(lowest >= TimelineEntry.NAME_FADE_LOW - 0.01, "...never out of sight")
	_check(steady, "the other names do not")
	var was := label.modulate.a
	ui._refresh_timeline()
	await get_tree().process_frame
	await get_tree().process_frame
	var rebuilt: float = _entry_of(ui, who)._name_label.modulate.a
	_check(absf(rebuilt - was) < 0.2, "a rebuilt row does not start it over")
	ui._acting_individual = acting
	ui._refresh_timeline()
