## Headless check of exploration rules that were once wrong in a way no other check could see.
## Each section names what it guards against.
##
## Run with: Godot --headless --path . res://scenes/dev/exploration_fixes_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends Node

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")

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
	await _check_bridge_never_strands()
	await _check_poison_on_the_contact_turn()
	await _check_no_encounter_after_a_wipe()
	await _check_spawns_avoid_safe_areas()
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## Builds a scenario and returns {scene, dm, player}.
func _setup(id: StringName) -> Dictionary:
	ScenarioCatalog.selected_id = id
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	return {
		"scene": scene, "dm": scene.get_node("DungeonManager"), "player": scene.get_node("Player")
	}


func _teardown(ctx: Dictionary) -> void:
	ctx.scene.queue_free()
	await get_tree().process_frame


## Faces the player along `dir`, a cardinal tile delta, the way the game turns it from outside:
## the input handler follows, rather than writing its own heading back over it next frame.
func _face(player, dir: Vector3i) -> void:
	player.face_tile(player.tile + dir)


func _bridge_at(dm, tile: Vector3i):
	for m in dm.mechanisms_at(tile):
		if m.has_method("is_engaged"):
			return m
	return null


# --------------------------------------------------------------------------
# Narrow bridge: a crossing never ends in mid-air
# --------------------------------------------------------------------------


func _check_bridge_never_strands() -> void:
	print("[a crossing that leads off the plank falls, it does not float]")
	var ctx := await _setup(&"bridge")
	var scene = ctx.scene
	var player = ctx.player
	var from := Vector3i(1, 2, 2)
	player.teleport_to(from)
	var bridge = _bridge_at(ctx.dm, from)
	bridge.engage(Vector3i(1, 0, 0), false)
	bridge._engaged = false  # as when its test completes, which is when the driver advances
	scene._active_bridge = bridge
	scene._bridge_from = from
	scene._bridge_dir = Vector3i(1, 0, 0)
	await scene._advance_bridge_tile(player)
	_check(
		ctx.dm.is_floor(player.tile),
		"the player stands on floor (%s), not in the air above the ravine" % player.tile
	)
	_check(not player.input_locked, "and can move again")
	await _teardown(ctx)


# --------------------------------------------------------------------------
# The turn a rival makes contact: the encounter opens once the turn is over
# --------------------------------------------------------------------------


func _check_poison_on_the_contact_turn() -> void:
	print("[poison taken on the turn of a contact is not undone by the encounter]")
	var ctx := await _setup(&"rivals")
	var rival: Node = ctx.dm.rivals()[0]
	var main := GameSession.PartySlot.MAIN
	var den_before := GameSession.get_den(main)
	# As advance_turn plays it: the rival makes contact, then poison ticks.
	ctx.dm.request_encounter(rival, true)
	_check(TransitionManager._encounter == null, "the encounter waits for the turn to end")
	GameSession.apply_den_damage(main, 7)
	await get_tree().process_frame
	var ui = TransitionManager._encounter
	_check(ui != null, "then it opens")
	if ui != null:
		var main_individual: EncounterIndividual = ui._player_slots[0]["individual"]
		_check(
			main_individual.den <= den_before - 7,
			"with the poison already off the duo's DEN (%d)" % main_individual.den
		)
		ui.finished.emit(&"fled", [])
		await get_tree().process_frame
	await _teardown(ctx)
	GameSession.set_den(main, den_before)


func _check_no_encounter_after_a_wipe() -> void:
	print("[a duo wiped out leaves; no rival opens an encounter on the way]")
	var ctx := await _setup(&"rivals")
	var rival: Node = ctx.dm.rivals()[0]
	ctx.dm.request_encounter(rival, true)
	GameSession.set_den(GameSession.PartySlot.MAIN, 0)
	GameSession.set_den(GameSession.PartySlot.TEAMMATE, 0)
	GameSession.resolve_party_wipe()
	await get_tree().process_frame
	_check(TransitionManager._encounter == null, "no encounter opens")
	if TransitionManager._encounter != null:
		TransitionManager._encounter.finished.emit(&"fled", [])
		await get_tree().process_frame
	await _teardown(ctx)


# --------------------------------------------------------------------------
# Rivals that appear near something (examined decor, the die) never appear in a safe area
# --------------------------------------------------------------------------


func _check_spawns_avoid_safe_areas() -> void:
	print("[no rival appears inside a safe area]")
	var ctx := await _setup(&"elevator_safeguards")
	var dm = ctx.dm
	var safe := []
	for x in 20:
		for y in 3:
			for z in 20:
				var t := Vector3i(x, y, z)
				if dm.is_floor(t) and dm.safe_areas.has(t):
					safe.append(t)
	_check(not safe.is_empty(), "the scenario has a safe area (%d tiles)" % safe.size())
	var offered: Array = []
	for t in safe:
		for spot in dm.tile_search.free_tiles_for_rivals_near(t, 2):
			if dm.safe_areas.has(spot):
				offered.append(spot)
	_check(offered.is_empty(), "none of its tiles is offered to a rival (%s)" % [offered])
	await _teardown(ctx)
