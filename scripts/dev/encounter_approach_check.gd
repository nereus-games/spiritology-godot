## Headless check of what comes between contact with a rival and the encounter screen: the view
## turns to the tile the rival comes from, the rival is drawn coming onto the duo's tile, the
## screen goes black, and only then does the encounter open.
##
## Néd reported it missing twice: on the lake's staircase first (J26 and J28), then everywhere.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_approach_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")

const HOLDER := &"encounter_approach"
## Open floor in the "water" scenario, which has no rival of its own.
const HERE := Vector3i(4, 0, 1)
const SIDES: Array[Vector3i] = [
	Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0)
]


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	for side in SIDES:
		await _check_rival_comes(side, true)
	await _check_rival_comes(Vector3i(1, 0, 0), false)
	await _check_from_another_floor()
	await _check_same_tile()
	await _check_falling_onto_the_duo()
	await _check_wiped_out_meanwhile()
	ScenarioCatalog.reset_session()
	_finish()


func _setup() -> Dictionary:
	ScenarioCatalog.selected_id = &"water"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var player = scene.get_node("Player")
	player.teleport_to(HERE)
	player.set_start_yaw(0.0)
	return {"scene": scene, "dm": scene.get_node("DungeonManager"), "player": player}


func _teardown(ctx: Dictionary) -> void:
	if TransitionManager._encounter != null:
		TransitionManager._encounter.finished.emit(&"fled", [])
	ctx.scene.queue_free()
	await get_tree().process_frame


func _rival(dm, tile: Vector3i) -> Node:
	var r = RIVAL_SCENE.instantiate()
	r.position = dm.tile_to_world(tile)
	dm.add_child(r)
	return r


## Follows the approach frame by frame until it lets go of the player. What it saw: the nearest
## the rival came, whether it moved before the view was on it, whether the encounter was there
## before the black, and how dark the silhouette and the screen got.
func _watch(ctx: Dictionary, rival: Node) -> Dictionary:
	var player = ctx.player
	var home: Vector3 = rival.global_position
	var sprite: Sprite3D = rival.get_node("Sprite3D")
	var seen := {"nearest": INF, "early": false, "open_in_light": false, "ink": 1.0, "flood": 0.0}
	await get_tree().process_frame
	while player.is_held_by(HOLDER):
		var at: Vector3 = rival.global_position
		seen["nearest"] = minf(seen["nearest"], at.distance_to(player.global_position))
		var to: Vector3 = home - player.global_position
		var facing: Vector3 = -player.global_transform.basis.z
		var off := Vector2(facing.x, facing.z).angle_to(Vector2(to.x, to.z))
		if at.distance_to(home) > 0.01 and absf(rad_to_deg(off)) > 1.0:
			seen["early"] = true
		if TransitionManager._encounter != null and TransitionManager.flood_amount() < 0.99:
			seen["open_in_light"] = true
		seen["ink"] = minf(seen["ink"], sprite.modulate.v)
		seen["flood"] = maxf(seen["flood"], TransitionManager.flood_amount())
		await get_tree().process_frame
	return seen


func _check_rival_comes(side: Vector3i, by_rival: bool) -> void:
	print("[a rival at %s, contact made by the %s]" % [side, "rival" if by_rival else "player"])
	var ctx := await _setup()
	var rival := _rival(ctx.dm, HERE + side)
	var turns: int = ctx.dm.turn_count
	if by_rival:
		rival._move_by(-side, HERE)
	else:
		ctx.player.try_move(Vector3(side))  # facing -z: a local direction is a world one
	_check(ctx.player.is_held_by(HOLDER), "the controls are held from the contact on")
	_check(TransitionManager._encounter == null, "the encounter does not open on the spot")
	var seen := await _watch(ctx, rival)
	_check(seen["nearest"] < 0.35, "the rival comes onto the duo's tile (%.2f m)" % seen["nearest"])
	_check(not seen["early"], "...once the view is on it, not before")
	_check(ctx.player.facing_delta() == side, "the duo faces the tile it came from")
	_check(seen["ink"] < 0.3, "its silhouette turns black (%.2f)" % seen["ink"])
	_check(seen["flood"] > 0.8, "and so does the screen (%.2f)" % seen["flood"])
	_check(not seen["open_in_light"], "the encounter never opens in plain sight")
	_check(TransitionManager._encounter != null, "then the encounter opens")
	_check(ctx.dm.turn_count == turns, "the approach costs no turn")
	_check(
		rival.tile == HERE + side and ctx.dm.occupant_at(HERE + side) == rival,
		"in the model, the rival has kept its tile"
	)
	_check(
		rival.global_position.is_equal_approx(ctx.dm.tile_to_world(rival.tile)),
		"and is drawn back on it"
	)
	_check(rival.get_node("Sprite3D").modulate == Color.WHITE, "...in its own colours")
	await get_tree().create_timer(TransitionManager.FADE_TIME + 0.2).timeout
	_check(TransitionManager.get_child_count() == 1, "the black is gone from over the encounter")
	await _teardown(ctx)


## A rival at the foot or the top of a staircase makes contact two tiles and a floor away.
func _check_from_another_floor() -> void:
	print("[a rival one floor up, at the other end of a staircase]")
	var ctx := await _setup()
	var top := HERE + Vector3i(2, 1, 0)
	ctx.dm.layout.add_floor(top)
	var rival := _rival(ctx.dm, top)
	ctx.dm.request_encounter(rival, true)
	var rig = ctx.player.get_node("CameraRig")
	var highest := 0.0
	await get_tree().process_frame
	var nearest := INF
	while ctx.player.is_held_by(HOLDER):
		highest = maxf(highest, rig.pitch_deg())
		nearest = minf(nearest, rival.global_position.distance_to(ctx.player.global_position))
		await get_tree().process_frame
	_check(highest > 15.0, "the view goes up to it (%.0f degrees)" % highest)
	_check(nearest < 0.4, "it comes all the way down (%.2f m)" % nearest)
	_check(ctx.player.facing_delta() == Vector3i(1, 0, 0), "the duo faces the staircase")
	_check(TransitionManager._encounter != null, "the encounter opens")
	await _teardown(ctx)


func _check_same_tile() -> void:
	print("[a rival already on the duo's tile, after a fall together]")
	var ctx := await _setup()
	var rival := _rival(ctx.dm, HERE)
	ctx.dm.request_encounter(rival, true)
	var seen := await _watch(ctx, rival)
	_check(seen["flood"] > 0.5, "the screen goes black (%.2f)" % seen["flood"])
	_check(ctx.player.facing_delta() == Vector3i(0, 0, -1), "the view stays where it was")
	_check(TransitionManager._encounter != null, "and the encounter opens")
	await _teardown(ctx)


## A rival that falls onto the duo is drawn all the way down before the screen goes black.
func _check_falling_onto_the_duo() -> void:
	print("[a rival falling onto the duo]")
	var ctx := await _setup()
	var edge := HERE + Vector3i(0, 2, 0)
	var rival := _rival(ctx.dm, edge + Vector3i(1, 0, 0))
	rival.fall_down(edge)
	_check(ctx.player.is_held_by(HOLDER), "the controls are held from the fall on")
	var dark_in_the_air := false
	var heights := {}
	while ctx.player.is_held_by(HOLDER):
		var height: float = rival.global_position.y
		heights[snappedf(height, 0.01)] = true
		if height > 0.05 and TransitionManager.flood_amount() > 0.0:
			dark_in_the_air = true
		await get_tree().process_frame
	_check(heights.size() > 3, "it is seen falling (%d heights)" % heights.size())
	_check(not dark_in_the_air, "...and the screen only darkens once it is down")
	_check(TransitionManager._encounter != null, "then the encounter opens")
	await _teardown(ctx)


func _check_wiped_out_meanwhile() -> void:
	print("[the duo is wiped out during the approach]")
	var ctx := await _setup()
	var rival := _rival(ctx.dm, HERE + Vector3i(1, 0, 0))
	ctx.dm.request_encounter(rival, true)
	await get_tree().process_frame
	await get_tree().process_frame
	ctx.scene._leaving = true
	while ctx.player.is_held_by(HOLDER):
		await get_tree().process_frame
	_check(TransitionManager._encounter == null, "no encounter opens")
	await get_tree().create_timer(TransitionManager.FADE_TIME + 0.2).timeout
	_check(TransitionManager.flood_amount() == 0.0, "and the black lifts")
	await _teardown(ctx)
