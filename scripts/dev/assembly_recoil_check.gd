## Headless check of the assembly screen's recoil: a piece shaken or pushed back always comes back
## to its tile, however often it is, and a held arrow stops repeating against what refuses it.
##
## Néd held an arrow against an obstacle: each repeat shook the piece again from wherever the last
## shake had left it, until it drifted off screen, and kept staining it all the while.
##
## Run with: Godot --headless --path . res://scenes/dev/assembly_recoil_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const Screen := preload("res://scenes/ui/encyclopaedia_assembly.tscn")
const Fragment := preload("res://scripts/encyclopaedia/puzzle_fragment.gd")
const Logic := preload("res://scripts/ui/encyclopaedia_assembly_logic.gd")

const SPECIES := &"kalilk"
const PIECE := 6
## Against another fragment, on its left: a step left is refused. (The desk's edges can be
## crossed now, so they refuse nothing any more.)
const AT_EDGE := Vector2i(4, 4)
const BLOCKER := 7
const BLOCKER_AT := Vector2i(0, 4)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1280, 720)
	GameSession.encyclopaedia.clear()
	GameSession.encyclopaedia.add_ifp(SPECIES, 60)
	GameSession.encyclopaedia.set_arranged(SPECIES, false, 0)
	var screen := Screen.instantiate()
	screen.species_id = SPECIES
	get_tree().root.add_child(screen)
	for i in 10:
		await get_tree().process_frame
	var logic: Variant = screen.logic
	logic.desk.restore_fragment(PIECE, Fragment.Area.DESK, AT_EDGE, 0, false, 0.0)
	logic.desk.restore_fragment(BLOCKER, Fragment.Area.DESK, BLOCKER_AT, 0, false, 0.0)
	logic.select(PIECE)
	screen.refresh(false)
	var view = screen._views[PIECE]
	var home: Vector2 = Logic.tile_to_px(AT_EDGE, screen._tile_px, screen._desk_rect.position)

	print("[an arrow held against another fragment]")
	for i in 12:
		screen._held = Vector2i.LEFT
		screen._act_on(Vector2i.LEFT)
		_check(screen._held == Vector2i.ZERO, "refused: the arrow stops repeating (%d)" % i)
		for f in 2:
			await get_tree().process_frame
	for i in 60:
		await get_tree().process_frame
	_check(
		view.position.distance_to(home) < 0.5,
		"twelve shakes later the piece is back on its tile (%s vs %s)" % [view.position, home]
	)
	_check(logic.desk.fragment(PIECE).position == AT_EDGE, "the desk never moved it")

	# Néd: with no new fragment left, the new fragment area should not be shown at all.
	print("[the new fragment area, empty]")
	_check(screen._new_shown and screen._desk_area.position.x > 0.0, "shown while it holds some")
	logic.release()
	for id in logic.desk.ids():
		if logic.desk.fragment(id).area == Fragment.Area.NEW:
			logic.desk.restore_fragment(id, Fragment.Area.DESK, Vector2i(20, 20), 0, false, 0.0)
	var desk_at: Rect2 = screen._desk_rect
	screen.refresh(false)
	# Néd, again: no resizing while assembling — the area goes only when the page is reopened.
	_check(screen._new_shown, "emptied while assembling, it stays")
	_check(screen._desk_rect == desk_at, "...and the desk keeps its size")
	var state: Dictionary = logic.save_state()
	screen.queue_free()
	await get_tree().process_frame
	GameSession.encyclopaedia.set_puzzle_state(SPECIES, false, state)
	screen = Screen.instantiate()
	screen.species_id = SPECIES
	get_tree().root.add_child(screen)
	for i in 10:
		await get_tree().process_frame
	logic = screen.logic
	_check(not screen._new_shown, "reopened empty, it is not shown")
	_check(screen._desk_area.position.x == 0.0, "...and the desk takes the whole width")
	_check(not screen._new_label.visible, "...its labels gone too")
	logic.desk.restore_fragment(PIECE, Fragment.Area.DESK, Vector2i(30, 4), 0, false, 0.0)
	logic.select(PIECE)
	logic.stash()
	screen.refresh(true)
	_check(screen._new_shown and screen._new_label.visible, "back as soon as one is sent there")

	screen.queue_free()
	await get_tree().process_frame
	GameSession.encyclopaedia.clear()
	_finish()
