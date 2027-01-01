## Headless check of exploration rules that were once wrong in a way no other check could see.
## Each section names what it guards against.
##
## Run with: Godot --headless --path . res://scenes/dev/exploration_fixes_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const ExplorationAction := preload("res://scripts/exploration/exploration_action.gd")


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_bridge_never_strands()
	await _check_bridge_tile_is_a_move()
	await _check_a_collision_lets_go_of_the_plank()
	await _check_poison_on_the_contact_turn()
	await _check_no_encounter_after_a_wipe()
	await _check_spawns_avoid_safe_areas()
	await _check_input_locks()
	await _check_mouse_after_the_encyclopaedia()
	await _check_blocked_step_keeps_disarray()
	_finish()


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


## Waits until the rival that made contact has come at the player, and the encounter with it is
## open, or was called off.
func _approach_over(player) -> void:
	await get_tree().process_frame
	while player.is_held_by(&"encounter_approach"):
		await get_tree().process_frame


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
	scene.bridge.active = bridge
	scene.bridge.from_tile = from
	scene.bridge.direction = Vector3i(1, 0, 0)
	await scene.bridge.advance_tile(player)
	_check(
		ctx.dm.is_floor(player.tile),
		"the player stands on floor (%s), not in the air above the ravine" % player.tile
	)
	_check(not player.input_locked, "and can move again")
	await _teardown(ctx)


func _check_bridge_tile_is_a_move() -> void:
	print("[a plank crossed counts down stealth like any step]")
	var ctx := await _setup(&"bridge")
	var scene = ctx.scene
	var player = ctx.player
	var from := Vector3i(1, 2, 2)
	player.teleport_to(from)
	player.invisible_moves = 3
	player.unpursued_moves = 3
	var bridge = _bridge_at(ctx.dm, from)
	bridge.engage(Vector3i(0, 0, 1), false)
	scene.bridge.active = bridge
	scene.bridge.from_tile = from
	scene.bridge.direction = Vector3i(0, 0, 1)
	await scene.bridge.advance_tile(player)
	_check(
		player.invisible_moves == 2 and player.unpursued_moves == 2,
		(
			"invisible and not chased for one tile less (%d, %d)"
			% [player.invisible_moves, player.unpursued_moves]
		)
	)
	scene.bridge.finish(player)
	await _teardown(ctx)


func _check_a_collision_lets_go_of_the_plank() -> void:
	print("[a rival walking into the player on a plank: both fall, and the plank lets go]")
	var ctx := await _setup(&"bridge_rival")
	var player = ctx.player
	var rival: Node = ctx.dm.rivals()[0]
	rival.members[0]["den"] = 1  # the fall devitalises it, so no encounter opens here
	var plank := Vector3i(1, 2, 3)
	player.teleport_to(plank)
	player.last_step = Vector3i(0, 0, 1)
	ctx.dm.notify_entered(plank, player)
	await get_tree().process_frame
	_check(player.is_held_by(&"bridge"), "the player is balancing")
	ctx.dm.request_bridge_collision(rival, plank)
	await get_tree().create_timer(0.6).timeout
	var landing: Vector3i = ctx.dm.layout.fall_end(plank)
	_check(player.tile == landing, "the player is down on %s (%s)" % [landing, player.tile])
	_check(not player.is_held_by(&"bridge"), "and no longer balancing")
	_check(
		player.global_position.distance_to(ctx.dm.tile_to_world(landing)) < 0.05,
		"drawn there too, not back up on the plank"
	)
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
	await _approach_over(ctx.player)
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
	await _approach_over(ctx.player)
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


# --------------------------------------------------------------------------
# Input locks: one per system that holds the player still, and the HUD respects them
# --------------------------------------------------------------------------


func _check_input_locks() -> void:
	print("[the player is held still until every system holding it lets go]")
	var ctx := await _setup(&"abilities")
	var player = ctx.player
	var hud = ctx.scene.get_node("HudExploration")
	player.lock_input(&"bridge")
	player.lock_input(&"die")
	player.unlock_input(&"bridge")
	_check(player.input_locked, "a die still rolling keeps the player still once a bridge is done")
	player.unlock_input(&"die")
	_check(not player.input_locked, "and lets go when it lands")

	var confirmed := [0]
	await get_tree().process_frame
	hud.set_process(false)  # the menu below stays as set, not rebuilt from the tile
	hud._action_menu.set_actions(
		[ExplorationAction.new(&"probe", "UI_ACTION_MENU", func(): confirmed[0] += 1)]
	)
	player.lock_input(&"bridge")
	var interact := InputEventAction.new()
	interact.action = &"interact"
	interact.pressed = true
	hud._unhandled_input(interact)
	_check(confirmed[0] == 0, "the action menu does not act while the player is held still")
	player.unlock_input(&"bridge")
	hud._unhandled_input(interact)
	_check(confirmed[0] == 1, "it does once the player is free")

	print("[Escape closes the ability stack and goes no further]")
	hud._refresh_actions()
	var stack = hud._extra_actions.stack
	if stack.open():
		var cancel := InputEventAction.new()
		cancel.action = &"ui_cancel"
		cancel.pressed = true
		get_viewport().push_input(cancel)
		_check(get_viewport().is_input_handled(), "the Escape that closed a level is consumed")
	else:
		_check(false, "the ability stack opens in the abilities scenario")
	await _teardown(ctx)


# --------------------------------------------------------------------------
# The mouse comes back as the screen under the encyclopaedia had it
# --------------------------------------------------------------------------


func _check_mouse_after_the_encyclopaedia() -> void:
	print("[closing the encyclopaedia over a menu leaves the cursor free]")
	# The map, last, had captured the mouse; then the scenario picker came up.
	TransitionManager.request_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	var picker = load("res://scenes/dev/scenario_select.tscn").instantiate()
	get_tree().root.add_child(picker)
	await get_tree().process_frame
	TransitionManager.open_encyclopaedia()
	await get_tree().process_frame
	TransitionManager.close_encyclopaedia()
	await get_tree().process_frame
	_check(
		TransitionManager.requested_mouse_mode == Input.MOUSE_MODE_VISIBLE,
		"the cursor is free on the picker (%d)" % TransitionManager.requested_mouse_mode
	)
	picker.queue_free()
	await get_tree().process_frame


# --------------------------------------------------------------------------
# A step into a wall is no move: it costs no turn, and no disarray either
# --------------------------------------------------------------------------


func _check_blocked_step_keeps_disarray() -> void:
	print("[walking into a wall spends no disarray]")
	var ctx := await _setup(&"movement")
	var dm = ctx.dm
	var player = ctx.player
	var wall_dir := Vector3i.ZERO
	for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		var t: Vector3i = player.tile + d
		if not dm.is_floor(t) and dm.layout.fall_landing(t) == t and not dm.layout.is_bottomless(t):
			wall_dir = d
			break
	_check(wall_dir != Vector3i.ZERO, "a wall next to the start")
	_face(player, wall_dir)
	await get_tree().process_frame
	var queue: Array[bool] = [false, false]
	player.affliction._disarray_queue = queue
	var turn: int = dm.turn_count
	await player.try_move(Vector3.FORWARD)
	_check(dm.turn_count == turn, "no turn passes")
	_check(
		player.affliction.remaining_disarray() == 2,
		"no disarray is spent (%d left)" % player.affliction.remaining_disarray()
	)
	await _teardown(ctx)
