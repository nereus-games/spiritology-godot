## Headless check of what happens to a rival group on the map without its choosing: falling onto
## the duo (or the duo onto it), poison, and the moves disarray deflects.
##
## Run with: Godot --headless --path . res://scenes/dev/map_rival_rules_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Guardrail := preload("res://scripts/exploration/mechanisms/guardrail.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const NarrowBridge := preload("res://scripts/exploration/mechanisms/narrow_bridge.gd")
const Placer := preload("res://scripts/exploration/mechanism_placer.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const Stairs := preload("res://scripts/exploration/mechanisms/stairs.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const StartingDuo := preload("res://scripts/exploration/starting_duo.gd")

## Added to the "movement" scenario, away from its room: a lone tile two storeys above open floor,
## so that every step off it is a fall of two.
const LEDGE := Vector3i(20, 2, 20)
const OFF := Vector3i(21, 2, 20)
const BELOW := Vector3i(21, 0, 20)
const SIDES: Array[Vector3i] = [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)
]
## Out of everyone's way.
const FAR := Vector3i(3, 0, 0)
const TRIALS := 40

var _scene: Node
var _dm
var _player
## Encounters the dungeon asked for, as [rival, initiated_by_rival].
var _met: Array = []


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	# Not ravbak: Reconnaissance Glide would spare the duo the damage of its falls.
	StartingDuo.main_species = &"erzelak"
	await _check_rival_falls_on_duo()
	await _check_duo_falls_on_rival()
	await _check_teleported_onto_the_duo()
	await _check_plank_into_stairs()
	await _check_plank_collision()
	await _check_poison()
	await _check_poison_on_the_contact_turn()
	await _check_deflection_is_another_move()
	await _check_deflected_off_an_edge()
	ScenarioCatalog.reset_session()
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## Builds a scenario, its own rivals taken out unless `keep`. Encounters are recorded, and only
## opened when `opens`.
func _set_up(opens := false, id := &"movement", keep := false) -> void:
	ScenarioCatalog.selected_id = id
	_scene = EXPLORATION.instantiate()
	get_tree().root.add_child(_scene)
	await get_tree().process_frame
	_dm = _scene.get_node("DungeonManager")
	_player = _scene.get_node("Player")
	for x in range(15, 27):
		for z in range(15, 27):
			_dm.layout.add_floor(Vector3i(x, 0, z))
	_dm.layout.add_floor(LEDGE)
	if not keep:
		for r in _dm.rivals():
			r.remove_from_dungeon()
	if not opens:
		_dm.encounter_requested.disconnect(_scene._on_encounter_requested)
	_dm.encounter_requested.connect(func(r, by) -> void: _met.append([r, by]))
	_met.clear()
	await get_tree().process_frame


func _tear_down() -> void:
	if TransitionManager._encounter != null:
		TransitionManager._encounter.finished.emit(&"fled", [])
		await get_tree().process_frame
	_scene.queue_free()
	await get_tree().process_frame


## A neutral group, which gives chase, with one member for each of `dens`.
func _group(at: Vector3i, dens: Array) -> Node:
	var group = RIVAL_SCENE.instantiate()
	for den in dens:
		var member := RivalMember.new(&"razel", den, 40)
		member.mood = Mood.new()
		group.members.append(member)
	group.move_duration = 0.001
	group.position = _dm.tile_to_world(at)
	_dm.add_child(group)
	return group


func _dens(group) -> Array:
	return group.members.map(func(m): return m.den)


func _remove(group) -> void:
	if is_instance_valid(group):
		group.remove_from_dungeon()
	_met.clear()
	await get_tree().process_frame


func _trap(at: Vector3i, kind: Trap.Kind) -> Node:
	return Placer.place(_dm, Trap, at, {"kind": kind})


# --------------------------------------------------------------------------
# Falls that end on someone
# --------------------------------------------------------------------------


func _check_rival_falls_on_duo() -> void:
	print("[a rival group falls onto the duo]")
	await _set_up()
	_player.teleport_to(BELOW)
	var damage := DungeonManager.fall_damage(2)
	var group = _group(LEDGE, [50, damage])
	group.fall_down(OFF)
	_check(_met == [[group, true]], "whoever survives the fall starts an encounter (%s)" % [_met])
	_check(_dens(group) == [50 - damage], "...without the member the fall devitalised")
	_check(
		group.tile == BELOW and _dm.occupant_at(BELOW) == group and _dm.occupant_at(LEDGE) == null,
		"...on the duo's tile, which it holds"
	)
	await _remove(group)

	group = _group(LEDGE, [damage, damage])
	group.fall_down(OFF)
	_check(_met.is_empty(), "a group entirely devitalised by it starts none")
	await _remove(group)

	_player.set_unpursued(3)
	group = _group(LEDGE, [50])
	group.fall_down(OFF)
	_check(_met.is_empty(), "nor does any group under a torment veil")
	_player.unpursued_moves = 0
	await _remove(group)

	var trap := _trap(BELOW, Trap.Kind.TELEPORT)
	group = _group(LEDGE, [50])
	group.fall_down(OFF)
	_check(
		group.tile != BELOW and _met.is_empty(), "nor one a trap on the tile carries off at once"
	)
	trap.queue_free()
	await _remove(group)

	_player.teleport_to(FAR)
	group = _group(LEDGE, [50])
	group.fall_down(OFF)
	_check(group.tile == BELOW and _met.is_empty(), "nor one that falls where the duo is not")
	await _remove(group)
	await _tear_down()


func _check_duo_falls_on_rival() -> void:
	print("[the duo falls onto a rival group]")
	await _set_up()
	var main := GameSession.PartySlot.MAIN
	var group = _group(BELOW, [50])
	_player.teleport_to(LEDGE)
	GameSession.set_den(main, 60)
	GameSession.set_den(GameSession.PartySlot.TEAMMATE, 60)
	var turns: int = _dm.turn_count
	await _player._step(Vector3i(1, 0, 0), false)
	_check(_met == [[group, false]], "an encounter, which the duo started (%s)" % [_met])
	_check(_player.tile == BELOW and group.tile == BELOW, "...where it landed")
	_check(
		GameSession.get_den(main) == 60 - DungeonManager.fall_damage(2), "...with the fall's damage"
	)
	_check(_dm.turn_count == turns, "...in place of the turn, like any contact")
	_met.clear()

	# A trap the group has not set off: placed under it.
	var trap := _trap(BELOW, Trap.Kind.POISON)
	_player.teleport_to(LEDGE)
	await _player._step(Vector3i(1, 0, 0), false)
	_check(
		_player.affliction.has_poison() and _met.size() == 1, "a trap there springs, then they meet"
	)
	_player.affliction.cure_poison()
	trap.queue_free()
	await get_tree().process_frame
	_met.clear()
	trap = _trap(BELOW, Trap.Kind.TELEPORT)
	group.rest(99)
	_player.teleport_to(LEDGE)
	await _player._step(Vector3i(1, 0, 0), false)
	_check(
		_player.tile != BELOW and _met.is_empty() and _dm.turn_count == turns + 1,
		"a teleport trap takes the duo away first: no encounter, and the turn passes"
	)
	trap.queue_free()
	await get_tree().process_frame

	GameSession.set_den(main, 1)
	GameSession.set_den(GameSession.PartySlot.TEAMMATE, 1)
	_player.teleport_to(LEDGE)
	await _player._step(Vector3i(1, 0, 0), false)
	_check(_met.is_empty(), "a duo devitalised by the fall meets nobody")
	await _tear_down()


## The teleport trap's destination is drawn at random: here the duo's tile is the only one left.
func _check_teleported_onto_the_duo() -> void:
	print("[a teleport trap drops a rival group on the duo]")
	await _set_up()
	for t in _dm.layout.floor_tiles().keys():
		if not t in [LEDGE, BELOW, FAR]:
			_dm.layout.remove_floor(t)
	_player.teleport_to(FAR)
	_dm.tile_search.forbid_teleport_to([LEDGE])
	for veiled in [false, true]:
		var trap := _trap(BELOW, Trap.Kind.TELEPORT)
		_player.unpursued_moves = 3 if veiled else 0
		var group = _group(LEDGE, [50])
		group.fall_down(OFF)
		_check(group.tile == FAR and _dm.occupant_at(FAR) == group, "it lands on the duo's tile")
		if veiled:
			_check(_met.is_empty(), "...under a torment veil, with no encounter")
		else:
			_check(_met == [[group, true]], "...and starts one encounter (%s)" % [_met])
		await get_tree().create_timer(0.5).timeout
		_check(
			group.global_position.is_equal_approx(_dm.tile_to_world(FAR)),
			"...drawn there, the fall that took it to the trap cut short"
		)
		trap.queue_free()
		await _remove(group)
	_player.unpursued_moves = 0
	_trap(BELOW, Trap.Kind.TELEPORT)
	var dead = _group(LEDGE, [DungeonManager.fall_damage(2)])
	dead.fall_down(OFF)
	_check(_met.is_empty(), "a group the fall devitalised springs no trap, and meets nobody")
	await _remove(dead)
	await _tear_down()


## A plank may end against stairs, taken straight from it.
func _check_plank_into_stairs() -> void:
	print("[a plank leading into stairs, a rival group at the top]")
	for waiting in [true, false]:
		await _set_up()
		var plank := Vector3i(30, 1, 20)
		var stairs := plank + Vector3i(0, 0, 1)
		var top := plank + Vector3i(0, 1, 2)
		_dm.layout.add_floor(plank)
		_dm.layout.add_floor(plank - Vector3i(0, 1, 0))
		_dm.layout.add_floor(top)
		Placer.place(_dm, NarrowBridge, plank)
		Placer.place(_dm, Stairs, stairs, {"level_delta": 1, "face_dir": Vector3i(0, 0, 1)})
		var group = _group(top, [50]) if waiting else null
		_player.teleport_to(plank)
		_scene.bridge.from_tile = plank
		_scene.bridge.direction = Vector3i(0, 0, 1)
		var turns: int = _dm.turn_count
		await _scene.bridge._leave_plank(_player, stairs)
		_check(_player.tile == top, "the duo climbs to the top")
		if waiting:
			_check(
				_met == [[group, false]] and _dm.turn_count == turns,
				"...and meets the group there, in place of the turn (%s)" % [_met]
			)
		else:
			_check(_met.is_empty() and _dm.turn_count == turns + 1, "...for a turn, nobody there")
		await _tear_down()


## A collision on a plank keeps its own encounter: one, with the rival of the collision, which
## lands beside a group that is already below.
func _check_plank_collision() -> void:
	print("[a collision on a plank]")
	for crowded in [false, true]:
		await _set_up(false, &"bridge_rival")
		var plank := Vector3i(1, 2, 3)
		var landing: Vector3i = _dm.layout.fall_end(plank)
		var other = _group(landing, [50]) if crowded else null
		if crowded:
			other.rest(99)
		var rival = _group(plank + Vector3i(0, 0, 1), [50])
		rival.rest(99)
		_player.teleport_to(plank)
		_dm.request_bridge_collision(rival, plank)
		await get_tree().create_timer(0.6).timeout
		var label := ", a third group below" if crowded else ""
		_check(_met == [[rival, true]], "one encounter, with that rival%s (%s)" % [label, _met])
		_check(_player.tile == landing, "...the duo lands below%s" % label)
		_check(
			(rival.tile != landing) == crowded and _dm.occupant_at(rival.tile) == rival,
			"...the rival %s (%s)" % ["beside" if crowded else "with it", rival.tile]
		)
		await _tear_down()


# --------------------------------------------------------------------------
# Poison
# --------------------------------------------------------------------------


func _check_poison() -> void:
	print("[poison on the map]")
	await _set_up()
	_player.teleport_to(FAR)
	var group = _group(BELOW, [50, 30, 10])
	group.rest(99)
	var trap := _trap(BELOW, Trap.Kind.POISON)
	trap.on_enter(group)
	var x: int = trap.poison_per_turn
	var y: int = trap.poison_turns
	_dm.advance_turn()
	_check(
		_dens(group) == [50 - x, 30 - x, 10 - x],
		"every member loses %d DEN at the end of a turn (%s)" % [x, _dens(group)]
	)
	for turn in y + 2:
		_dm.advance_turn()
	_check(
		_dens(group) == [50 - x * y, 30 - x * y],
		"for %d turns and no more, and it can dissolve a member (%s)" % [y, _dens(group)]
	)
	group.affliction.add_poison(1, 50)
	_dm.advance_turn()
	await get_tree().process_frame
	_check(
		not is_instance_valid(group) and _dm.occupant_at(BELOW) == null,
		"or the whole group, which leaves the map"
	)
	await _tear_down()


## Poison ticks at the end of the turn, after the contact: once, before the encounter opens.
func _check_poison_on_the_contact_turn() -> void:
	print("[poison on the turn of a contact]")
	for den in [50, 5]:
		await _set_up(true)
		_player.teleport_to(BELOW)
		var group = _group(BELOW + Vector3i(1, 0, 0), [den])
		group.affliction.add_poison(3, 5)
		_dm.advance_turn()
		_check(_met == [[group, true]], "a poisoned group makes contact")
		while _player.is_held_by(&"encounter_approach"):
			await get_tree().process_frame
		var ui = TransitionManager._encounter
		if den == 5:
			_check(ui == null, "dissolved by the poison of that turn, it opens no encounter")
			_check(_scene._pending_rival == null, "...and leaves room for the next one")
		else:
			_check(ui != null, "the encounter opens")
			if ui != null:
				var rival = ui._manager.all_rivals[0]
				_check(
					rival.den == 45 and _dens(group) == [45],
					"...on what one tick left (%d, %s)" % [rival.den, _dens(group)]
				)
				_check(
					rival.affliction == group.affliction and group.affliction.poison_turns == 2,
					"...with the turns that remain (%d)" % group.affliction.poison_turns
				)
		await _tear_down()


# --------------------------------------------------------------------------
# Disarray
# --------------------------------------------------------------------------


## The next move of `group` is deflected for certain.
func _disarray(group) -> void:
	group.affliction._disarray_queue.assign([true])


func _check_deflection_is_another_move() -> void:
	print("[disarray sends a rival another way]")
	await _set_up()
	_player.teleport_to(FAR)
	var start := Vector3i(18, 0, 18)
	var seen := {}
	for i in TRIALS:
		var group = _group(start, [50])
		_disarray(group)
		# In sight, straight ahead: the move it intends is +x.
		await group.take_turn(start + Vector3i(4, 0, 0))
		seen[group.tile - start] = true
		await _remove(group)
	_check(not seen.has(Vector3i(1, 0, 0)), "never the one it intended (%s)" % [seen.keys()])
	_check(seen.size() == 3 and not seen.has(Vector3i.ZERO), "...but any of the three others")
	await _tear_down()


## Plays one turn of a lone group on the ledge, deflected or not. True when it stays there.
func _stays_on_ledge(deflected: bool) -> bool:
	var group = _group(LEDGE, [50])
	if deflected:
		_disarray(group)
	await group.take_turn(FAR)
	var stays: bool = group.tile == LEDGE and not group.is_queued_for_deletion()
	await _remove(group)
	return stays


func _how_many_stay(deflected: bool) -> int:
	var count := 0
	for i in TRIALS:
		if await _stays_on_ledge(deflected):
			count += 1
	return count


func _check_deflected_off_an_edge() -> void:
	print("[disarray at the edge of a drop]")
	await _set_up()
	_player.teleport_to(FAR)
	_check(await _how_many_stay(false) == TRIALS, "a rival's own choice never walks off")
	_check(await _how_many_stay(true) == 0, "a deflected step does, on every side")
	var group = _group(LEDGE, [50])
	_disarray(group)
	await group.take_turn(FAR)
	_check(
		group.tile.y == 0 and _dens(group) == [50 - DungeonManager.fall_damage(2)],
		"...onto the floor below, with the fall's damage (%s, %s)" % [group.tile, _dens(group)]
	)
	await _remove(group)

	var rails: Array = []
	for side in SIDES:
		rails.append(Placer.place(_dm, Guardrail, LEDGE, {"edge_dir": side}))
	_check(await _how_many_stay(true) == TRIALS, "a railing stops it")
	for rail in rails:
		rail.queue_free()
	await get_tree().process_frame

	for side in SIDES:
		_dm.safe_areas.mark([LEDGE + side - Vector3i(0, 2, 0)])
	_check(await _how_many_stay(true) == TRIALS, "it never falls into a safe area")
	await _tear_down()

	# Water level with the ledge, and floor further down: not a way down.
	await _set_up()
	_player.teleport_to(FAR)
	for side in SIDES:
		_dm.layout.mark_water(LEDGE + side)
	_check(await _how_many_stay(true) == TRIALS, "water beside it is a bump")
	await _tear_down()
	await _set_up()
	_player.teleport_to(FAR)
	_dm.layout.set_emerge_tile(BELOW)
	for side in SIDES:
		_dm.layout.mark_water(LEDGE + side - Vector3i(0, 1, 0))
	_check(await _how_many_stay(true) == TRIALS, "...and so is water further down")
	await _tear_down()

	await _set_up()
	_player.teleport_to(FAR)
	for side in SIDES:
		_dm.layout.remove_floor(LEDGE + side - Vector3i(0, 2, 0))
	_check(await _how_many_stay(true) == TRIALS, "with nothing below, it is a wall")
	for side in SIDES:
		_dm.layout.mark_hole(LEDGE + side)
	_check(await _how_many_stay(true) == 0, "a bottomless hole takes it")
	_check(await _how_many_stay(false) == TRIALS, "...but never on purpose")
	await _tear_down()
