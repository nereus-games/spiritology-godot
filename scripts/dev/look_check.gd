## Headless check of how squarely the player must look at decor for Examine to be offered, and of
## the view turning onto the decor once it is examined.
##
## Néd found the interaction offered too early while turning: free look commits a quarter turn
## only at about 50 degrees, and the tile ahead was interactive all that while. It is now
## interactive within [member PlayerController.interact_tolerance_deg] of the facing.
##
## It measures no real time, so a loaded machine cannot fail it: `--frame-delay 300` on the command
## line below makes one of any machine.
##
## Run with: Godot --headless --path . res://scenes/dev/look_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")

## In the "walls" scenario, a poster sits on (0, 0, 1); this tile is east of it.
const BESIDE_DECOR := Vector3i(1, 0, 1)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	ScenarioCatalog.selected_id = &"walls"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var player = scene.get_node("Player")
	var hud = scene.get_node("HudExploration")
	player.teleport_to(BESIDE_DECOR)
	player.face_tile(BESIDE_DECOR + Vector3i(-1, 0, 0))  # facing -x, the poster
	await get_tree().process_frame
	var tolerance: float = player.interact_tolerance_deg

	print("[looking straight at the poster]")
	_check(player.looks_ahead(), "the view is on the facing")
	_check(_offered(hud).has(&"examine"), "Examine is offered")

	print("[free look drifting off it]")
	_look(player, tolerance - 5.0)
	_check(_offered(hud).has(&"examine"), "still offered %d degrees off" % (tolerance - 5.0))
	_look(player, tolerance + 10.0)
	_check(
		not _offered(hud).has(&"examine"),
		"no longer offered %d degrees off, short of the quarter turn" % (tolerance + 10.0)
	)
	_check(_offered(hud).has(&"menu"), "...while the rest of the menu stays")

	print("[Examine turns the view onto the poster]")
	_look(player, tolerance - 5.0)
	var examine = _find(hud, &"examine")
	_check(examine != null, "Examine is there to press")
	if examine != null:
		var rig = player.get_node("CameraRig")
		rig.set_pitch(-20.0)  # looking down at it, too
		var off := tolerance - 5.0
		var before := get_tree().get_processed_tweens()
		examine.callable.call()
		_check(
			is_equal_approx(player.current_yaw_deg(), 90.0),
			"the view turns back onto the facing (%.1f)" % player.current_yaw_deg()
		)
		_check(player.input_locked, "controls are held while the camera moves")
		var glide := _new_tween(before)
		_check(glide != null, "a camera move, not a jump")
		if glide != null:
			# Stepped by hand, never by the frames: however slow the machine, the camera is where
			# these durations put it.
			glide.pause()
			var length: float = player.center_view_duration()
			glide.custom_step(length * 0.5)
			var gap := _off_by(player)
			_check(
				absf(gap - off * 0.5) < 0.5,
				"half-way through, half the way: %.1f of %.1f degrees left" % [gap, off]
			)
			glide.custom_step(length * 0.45)
			_check(player.input_locked, "still moving just short of a quarter turn's time")
			glide.custom_step(length * 0.1)
		_check(not player.input_locked, "controls come back after a quarter turn's time")
		_check(_off_by(player) < 0.5, "the body is on the facing (%.1f)" % _off_by(player))
		_check(absf(rig.pitch_deg()) < 0.5, "and level again (%.1f)" % rig.pitch_deg())
		for i in 10:
			await get_tree().process_frame
		_check(_off_by(player) < 0.5, "and stays there once the controls are back")
		_check(absf(rig.pitch_deg()) < 0.5, "the pitch too (%.1f)" % rig.pitch_deg())
		_check(player.facing_delta() == Vector3i(-1, 0, 0), "the facing has not moved")

	scene.queue_free()
	await get_tree().process_frame
	ScenarioCatalog.reset_session()
	_finish()


## Sets the body `deg` degrees to the left of the facing, as free look would. No frame passes
## before the menu is read, so the input handler has no time to pull it back.
func _look(player, deg: float) -> void:
	player.rotation.y = deg_to_rad(90.0 + deg)
	player.set_yaw_target(90.0 + deg)


## How far, in degrees, the body still is from the facing (yaw 90, towards -x).
func _off_by(player) -> float:
	return absf(rad_to_deg(angle_difference(player.rotation.y, PI / 2.0)))


## The one tween started since `before` was taken, or null when there is not exactly one.
func _new_tween(before: Array[Tween]) -> Tween:
	var started := get_tree().get_processed_tweens().filter(func(t): return not before.has(t))
	return started[0] if started.size() == 1 else null


func _offered(hud) -> Array:
	hud._refresh_actions()
	var ids: Array = []
	for a in hud._action_menu._actions:
		ids.append(a.id)
	return ids


func _find(hud, id: StringName):
	hud._refresh_actions()
	for a in hud._action_menu._actions:
		if a.id == id:
			return a
	return null
