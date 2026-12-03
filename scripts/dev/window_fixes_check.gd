## Headless check on what a session of testing in a window turned up: IFP logged under the turn
## that earned them, namesakes told apart, a portrait for a variety without artwork, and a
## mini-map that follows the player and keeps the dark.
##
## Run with: Godot --headless --path . res://scenes/dev/window_fixes_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const TimelineEntry := preload("res://scripts/ui/encounter_timeline_entry.gd")
const Minimap := preload("res://scripts/ui/exploration_minimap.gd")


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_check_namesakes()
	await _check_gains_order()
	_check_minimap()
	await _check_encyclopaedia_anywhere()
	_finish()


func _check_namesakes() -> void:
	print("[namesakes]")
	var p := EncounterManager.make_individual(&"ravbak", true)
	var q := EncounterManager.make_individual(&"kalilk", true)
	var r := EncounterManager.make_individual(&"ravbak", false)
	var m := EncounterManager.new()
	m.setup([p, q], [r], 1)
	_check(p.display_name() == "ravbak 1", "the first of two is 1 (%s)" % p.display_name())
	_check(r.display_name() == "ravbak 2", "the second is 2 (%s)" % r.display_name())
	_check(q.display_name() == "kalilk", "a variety present once keeps its name")
	m.free()


func _check_gains_order() -> void:
	print("[gains and portraits]")
	GameSession.reset()
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin([&"granop", &"razel"], [&"kalilk"], {}, [], 5)
	for i in 3:
		await get_tree().process_frame
	var m: EncounterManager = ui._manager
	var me: EncounterIndividual = m.all_players[0]
	var logged: Array[String] = []
	ui._log.clear()
	m.turn_started.emit(me)
	m.ifp_earned.emit(&"kalilk", GameEnums.IfpAction.EXAMINE_RIVAL, false, true, 1.0)
	var early: String = ui._log.get_parsed_text()
	m.turn_taken.emit(
		me, EncounterAction.of_kind(EncounterAction.Kind.EXAMINE), PackedStringArray(["line"])
	)
	var text: String = ui._log.get_parsed_text()
	_check(not early.contains("IFP"), "a gain waits for its turn's header")
	_check(
		text.contains("IFP") and text.find("granop") < text.find("IFP"), "...and is logged under it"
	)
	var entry = TimelineEntry.new()
	add_child(entry)
	entry._fill(me, true, false, GameEnums.Energy.HEAT, true, false)
	_check(entry._name_label.text == me.display_name(), "a cell carries the name alone")
	_check(entry._initial.visible and entry._initial.text == "G", "no artwork: the initial shows")
	entry._fill(m.all_rivals[0], true, false, GameEnums.Energy.HEAT, true, false)
	_check(not ui._target_label(me).contains("·"), "a target carries no turn number")
	_check(not entry._initial.visible, "with artwork it does not")
	entry.free()
	_check_target_labels(ui, m)
	ui.queue_free()


## The target lists keep the same veil as the turn order.
func _check_target_labels(ui, m: EncounterManager) -> void:
	var rival: EncounterIndividual = m.all_rivals[0]
	ui._debug_view = false
	GameSession.reset()  # the gain logged above made the rival known
	_check(not ui._target_label(rival).contains("DEN"), "an unknown rival's DEN is not listed")
	GameSession.add_ifp(&"kalilk", 10)
	_check(ui._target_label(rival).contains("DEN"), "a known one's is")
	GameSession.psy_score = 31
	_check(not ui._target_label(rival).contains("DEN"), "...not above PSY 30")
	_check(ui._target_label(m.all_players[0]).contains("DEN"), "a player's always is")
	GameSession.psy_score = 0


## The encyclopaedia opens over any scene, pausing it, and closes back to it.
func _check_encyclopaedia_anywhere() -> void:
	print("[encyclopaedia from anywhere]")
	GameSession.reset()
	# A reset duo starts without it; the lock itself is encyclopaedia_lock_check's.
	GameSession.give_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA)
	var before := process_mode
	var screen: Control = TransitionManager.open_encyclopaedia()
	await get_tree().process_frame
	_check(screen != null and screen.is_inside_tree(), "it opens over the scene")
	_check(process_mode == Node.PROCESS_MODE_DISABLED, "...which is paused")
	_check(TransitionManager.open_encyclopaedia() == null, "...and does not open twice")
	screen._close()
	await get_tree().process_frame
	_check(process_mode == before, "closing gives the scene back")
	var player := FakePoisoned.new()
	player.add_to_group("player")
	add_child(player)
	GameSession.psy_score = 45
	screen = TransitionManager.open_encyclopaedia()
	await get_tree().process_frame
	_check(screen.poisoned and screen.is_forbidden(), "a poisoned player above 40 is refused")
	TransitionManager.close_encyclopaedia()
	player.free()
	GameSession.psy_score = 0


class FakePoison:
	extends RefCounted

	func has_poison() -> bool:
		return true


class FakePoisoned:
	extends Node
	var affliction := FakePoison.new()


func _check_minimap() -> void:
	print("[mini-map]")
	var here := Vector3i(5, 0, 5)
	var spot: Vector2 = Minimap._tile_px(here, Vector2.ZERO, 0, 0)
	var north: Vector2 = Minimap._tile_px(here + Vector3i(0, 0, -1), Vector2.ZERO, 0, 0)
	var east: Vector2 = Minimap._tile_px(here + Vector3i(1, 0, 0), Vector2.ZERO, 0, 0)
	_check(north.y < spot.y and north.x == spot.x, "north is up the map")
	_check(east.x > spot.x and east.y == spot.y, "...and east to the right")
	var middle := spot + Vector2.ONE * Minimap.TILE_PX * 0.5
	_check(
		Minimap.edge_bar(spot, Vector3i(0, 0, -1)).get_center().y < middle.y,
		"a gate on the north edge is drawn on top"
	)
	_check(
		Minimap.edge_bar(spot, Vector3i(1, 0, 0)).get_center().x > middle.x,
		"...and one on the east edge on the right"
	)
	var frame := Vector2(170, 170)
	var small: Vector2 = Minimap.map_origin(Vector2(55, 99), frame, Vector2.ZERO)
	_check(small == (frame - Vector2(55, 99)) * 0.5, "a map that fits stays centred")
	var tall := Vector2(55, 231)
	for y in [5.0, 115.0, 226.0]:
		var origin: Vector2 = Minimap.map_origin(tall, frame, Vector2(27, y))
		var at: float = origin.y + y
		_check(at >= 0.0 and at <= frame.y, "a tall map keeps the player in frame (%d)" % int(y))
		_check(origin.y <= 0.0 and origin.y + tall.y >= frame.y, "...with no empty margin")
