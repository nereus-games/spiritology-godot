## Headless check of what makes a window drivable by automation tools: the `--no-mouse-capture`
## switch, and a step or turn pressed and released between two frames, which polling alone
## would miss.
##
## Run with: Godot --headless --path . res://scenes/dev/window_test_mode_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")

## Frames to wait for a step or a turn to play out: well over a second at the headless rate.
const SETTLE_FRAMES := 120


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_check_mouse_mode()
	await _check_taps()
	_finish()


func _check_mouse_mode() -> void:
	print("[--no-mouse-capture leaves the cursor free, and remembers what was asked]")
	var tm = TransitionManager
	var captured := Input.MOUSE_MODE_CAPTURED
	var visible := Input.MOUSE_MODE_VISIBLE
	_check(tm.effective_mouse_mode(captured, true) == visible, "a capture stays a free cursor")
	_check(tm.effective_mouse_mode(captured, false) == captured, "without the switch it captures")
	_check(tm.effective_mouse_mode(visible, true) == visible, "a free cursor stays free")
	var was: bool = tm.mouse_capture_disabled
	tm.mouse_capture_disabled = true
	tm.request_mouse_mode(captured)
	_check(tm.requested_mouse_mode == captured, "the request is kept as asked")
	tm.mouse_capture_disabled = was
	_check(not was, "the switch is off when not given on the command line")


func _check_taps() -> void:
	print("[a step or a turn tapped between two frames is not lost]")
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var player = scene.get_node("Player")
	await _settle(player)

	var yaw: float = player._move_yaw_deg
	await _tap(&"rotate_left", player)
	_check(
		is_equal_approx(wrapf(player._move_yaw_deg - yaw, -180.0, 180.0), 90.0),
		"a tapped turn turns"
	)

	# Whichever way is open: the scenario's start may face a wall.
	var moved := false
	for action in [&"move_forward", &"move_back", &"move_left", &"move_right"]:
		var tile: Vector3i = player.tile
		await _tap(action, player)
		if player.tile != tile:
			moved = true
			break
	_check(moved, "a tapped step steps")

	scene.queue_free()
	await get_tree().process_frame


## Presses and releases `action` before the next frame, then lets the result play out.
func _tap(action: StringName, player) -> void:
	for pressed in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame
	await _settle(player)


func _settle(player) -> void:
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
		if player.is_at_rest() and i > 2:
			return
