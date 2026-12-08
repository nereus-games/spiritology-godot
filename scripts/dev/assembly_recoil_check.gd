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
## Against the left edge of the desk: a step left is refused.
const AT_EDGE := Vector2i(0, 4)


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
	logic.select(PIECE)
	screen.refresh(false)
	var view = screen._views[PIECE]
	var home: Vector2 = Logic.tile_to_px(AT_EDGE, screen._tile_px, screen._desk_rect.position)

	print("[an arrow held against the edge]")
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

	screen.queue_free()
	await get_tree().process_frame
	GameSession.encyclopaedia.clear()
	_finish()
