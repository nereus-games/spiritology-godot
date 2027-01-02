## Headless check on the loop between the world map and the dungeons, against the design doc's
## "Exit + Reentry": what leaving by each kind of exit unlocks, what the map shows, and what a
## dungeon keeps between two visits. Nothing is written to the save file: the state is put through
## JSON in memory, as [SaveSystem] would.
##
## Run with: Godot --headless --path . res://scenes/dev/dungeon_loop_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const WORLD_MAP := preload("res://scenes/ui/world_map.tscn")
const DungeonState := preload("res://scripts/exploration/dungeon_state.gd")
const Chest := preload("res://scripts/exploration/mechanisms/chest.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const Decor := preload("res://scripts/exploration/mechanisms/examinable_decor.gd")
const Litter := preload("res://scripts/exploration/mechanisms/litter.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")
const Dieverting := preload("res://scripts/exploration/mechanisms/dieverting.gd")

const FIRST := &"dev_world_first"
const LAKE := &"norgzevod_frozen_lake"
const ENTRANCE := Vector3i(2, 0, 0)
const MAIN_EXIT := Vector3i(2, 0, 10)
const SIDE_EXIT := Vector3i(4, 0, 5)
const DECOR_TILE := Vector3i(0, 0, 6)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_exits()
	await _check_second_visit()
	await _check_group_on_the_entrance()
	await _check_devitalised()
	await _check_kept_mechanisms()
	await _check_test_scenario_keeps_nothing()
	GameSession.reset()
	_finish()


# --------------------------------------------------------------------------
# The test field
# --------------------------------------------------------------------------


func _new_game() -> void:
	GameSession.reset()
	GameSession.main_character = &"ravbak"
	# Not razél: Reveal Traps would show the trap on every entry, and hide whether it was kept.
	GameSession.teammate = &"jezal"
	GameSession.world_run = true


## An exploration scene under the check, entered from the world map when `dungeon` is given.
func _enter(dungeon: StringName) -> Node:
	GameSession.current_dungeon = dungeon
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	return scene


func _close(scene: Node) -> void:
	scene.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


## Leaves by `tile` and closes the scene.
func _leave(scene: Node, tile: Vector3i) -> void:
	var dm = scene.get_node("DungeonManager")
	scene.get_node("Player").teleport_to(tile)
	dm.request_exit(tile)
	await _close(scene)


func _find(dm, script, tile: Vector3i) -> Node:
	for m in dm.mechanisms_at(tile):
		if is_instance_valid(m) and m.get_script() == script:
			return m
	return null


func _decor_tiles(dm) -> Array:
	var out: Array = []
	for child in dm.get_children():
		if child.get_script() == Decor and not child.is_queued_for_deletion():
			out.append(child.tile)
	return out


# --------------------------------------------------------------------------
# Exits and the world map
# --------------------------------------------------------------------------


func _map_shows() -> Dictionary:
	var map = WORLD_MAP.instantiate()
	get_tree().root.add_child(map)
	await get_tree().process_frame
	var shown := {}
	for id in map.buttons:
		shown[id] = not map.buttons[id].disabled
	await _close(map)
	return shown


func _offers_leave(scene: Node, tile: Vector3i) -> bool:
	scene.get_node("Player").teleport_to(tile)
	await get_tree().process_frame
	await get_tree().process_frame
	for action in scene.get_node("HudExploration")._action_menu._actions:
		if action.id == &"leave":
			return true
	return false


func _check_exits() -> void:
	print("— exits and the world map —")
	_new_game()
	var shown: Dictionary = await _map_shows()
	_check(
		shown == {FIRST: true, &"dev_world_next": false, LAKE: true},
		"a new game: two open (the frozen lake is a real dungeon), one locked"
	)

	var scene = await _enter(FIRST)
	_check(not await _offers_leave(scene, Vector3i(2, 0, 1)), "no leaving from a plain tile")
	_check(await _offers_leave(scene, ENTRANCE), "the entrance offers to leave")
	_check(await _offers_leave(scene, MAIN_EXIT), "an exit offers to leave")
	await _leave(scene, ENTRANCE)
	_check(GameSession.unlocked_dungeons.is_empty(), "leaving by the entrance unlocks nothing")
	_check(GameSession.dungeon_states.has(String(FIRST)), "leaving writes the dungeon's state")
	_check(GameSession.current_dungeon == &"", "and ends the visit")

	await _leave(await _enter(FIRST), SIDE_EXIT)
	_check(GameSession.unlocked_dungeons.keys() == ["dev_world_bonus"], "a side exit: the bonus")
	await _leave(await _enter(FIRST), MAIN_EXIT)
	_check(GameSession.unlocked_dungeons.has("dev_world_next"), "the main exit: the next one")
	shown = await _map_shows()
	_check(
		shown == {FIRST: true, &"dev_world_next": true, &"dev_world_bonus": true, LAKE: true},
		"the map then opens both, the bonus one included"
	)


# --------------------------------------------------------------------------
# Coming back
# --------------------------------------------------------------------------


func _check_second_visit() -> void:
	print("— a second visit —")
	_new_game()
	GameSession.add_object(&"spade", 2)
	GameSession.set_den(GameSession.PartySlot.MAIN, 61)
	var scene = await _enter(FIRST)
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	_check(
		GameSession.object_count(&"spade") == 2 and GameSession.get_den(0) == 61,
		"a visit from the map keeps the belongings and the gauges"
	)
	_check(dm.rivals().size() == 1, "the first visit has its initial spawn")
	var group = dm.rivals()[0]
	var left_at := Vector3i(0, 0, 8)
	dm.release(group.tile)
	group.tile = left_at
	dm.reserve(left_at, group)
	group.members[0].den = 7
	var species: StringName = group.members[0].species_id
	_find(dm, Chest, Vector3i(0, 0, 2)).on_enter(player)
	_find(dm, Trap, Vector3i(2, 0, 3)).on_enter(player)
	_find(dm, Decor, DECOR_TILE).examine(player)
	dm.sight.light_tiles([Vector3i(1, 0, 1)])
	var objects: Dictionary = GameSession.inventory.duplicate()
	await _leave(scene, ENTRANCE)
	# As a save would hand it back: numbers as floats, no Vector3i, no StringName.
	GameSession.dungeon_states = JSON.parse_string(JSON.stringify(GameSession.dungeon_states))

	scene = await _enter(FIRST)
	dm = scene.get_node("DungeonManager")
	_check(GameSession.inventory == objects, "coming back gives nothing and takes nothing")
	_check(dm.rivals().size() == 1, "initial spawns do not happen again")
	group = dm.rivals()[0] if dm.rivals().size() == 1 else null
	_check(
		(
			group != null
			and group.tile == left_at
			and dm.occupant_at(left_at) == group
			and group.members[0].den == 7
			and group.members[0].species_id == species
		),
		"the group is where it was left, as it was left"
	)
	var chest = _find(dm, Chest, Vector3i(0, 0, 2))
	_check(chest.is_opened() and chest.shows_on_map(), "an opened chest stays open")
	var trap = _find(dm, Trap, Vector3i(2, 0, 3))
	_check(trap.is_active() and trap.revealed, "a rearming trap is live again, and still in sight")
	var decor := _decor_tiles(dm)
	var spots: Array = GameData.dungeon(FIRST).decor_spots
	_check(
		decor.size() == 1 and decor[0] != DECOR_TILE and decor[0] in spots,
		"examined decor is gone, and another one stands on a decor spot"
	)
	_check(
		decor.size() == 1 and not _find(dm, Decor, decor[0]).has_been_examined(),
		"which can be examined"
	)
	_check(dm.sight.lit_tiles() == [Vector3i(1, 0, 1)], "a lit area stays lit")
	var moved: Array = decor.duplicate()
	scene.get_node("Player").teleport_to(ENTRANCE)
	for turn in range(1, 26):
		scene._on_turn_advanced(turn)
	_check(dm.rivals().size() == 2, "periodic spawns resume")
	for rival in dm.rivals():
		rival.remove_from_dungeon()
	await _leave(scene, ENTRANCE)

	scene = await _enter(FIRST)
	dm = scene.get_node("DungeonManager")
	_check(dm.rivals().is_empty(), "rivals that disappeared do not come back")
	_check(_decor_tiles(dm) == moved, "unexamined decor keeps its place")
	await _close(scene)


## Groups left on the entrance tile and around it: on the way back in, the duo has its tile to
## itself, and every group another one.
func _check_group_on_the_entrance() -> void:
	print("— a group left on the entrance —")
	_new_game()
	var scene = await _enter(FIRST)
	var dm = scene.get_node("DungeonManager")
	var group = dm.rivals()[0]
	dm.release(group.tile)
	group.tile = ENTRANCE
	dm.reserve(ENTRANCE, group)
	await _leave(scene, ENTRANCE)
	var saved: Dictionary = GameSession.dungeon_states[String(FIRST)]
	# Every tile beside the entrance taken twice over: whichever group is moved, the next one's
	# nearest free tile may be the entrance.
	for side in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1)]:
		for i in 2:
			var another: Dictionary = saved.groups[0].duplicate(true)
			var at: Vector3i = ENTRANCE + side
			another.tile = [at.x, at.y, at.z]
			saved.groups.append(another)

	scene = await _enter(FIRST)
	dm = scene.get_node("DungeonManager")
	var held := {}
	for rival in dm.rivals():
		if dm.occupant_at(rival.tile) == rival:
			held[rival.tile] = true
	_check(dm.rivals().size() == 7, "every group is back (%d)" % dm.rivals().size())
	_check(held.size() == 7, "...each on a tile of its own (%s)" % [held.keys()])
	_check(
		not held.has(ENTRANCE) and scene.get_node("Player").tile == ENTRANCE,
		"...and none on the entrance, where the duo stands"
	)
	await _close(scene)


func _check_devitalised() -> void:
	print("— devitalised —")
	_new_game()
	var scene = await _enter(FIRST)
	var dm = scene.get_node("DungeonManager")
	_find(dm, Chest, Vector3i(0, 0, 2)).on_enter(scene.get_node("Player"))
	scene.get_node("Player").teleport_to(MAIN_EXIT)
	GameSession.apply_den_damage(GameSession.PartySlot.MAIN, 999)
	GameSession.apply_den_damage(GameSession.PartySlot.TEAMMATE, 999)
	GameSession.resolve_party_wipe()
	_check(GameSession.dungeon_states.has(String(FIRST)), "the dungeon is left as it stands")
	_check(GameSession.unlocked_dungeons.is_empty(), "and nothing is unlocked, even on an exit")
	await _close(scene)


# --------------------------------------------------------------------------
# What each mechanism keeps
# --------------------------------------------------------------------------


## Builds the test scenario `id`, changes it with `change`, then puts what was captured over a
## fresh build and returns {scene, dm}.
func _revisit(id: StringName, change: Callable) -> Dictionary:
	ScenarioCatalog.selected_id = id
	var scene = await _enter(&"")
	change.call(scene.get_node("DungeonManager"), scene.get_node("Player"))
	var state: Dictionary = JSON.parse_string(
		JSON.stringify(DungeonState.capture(scene.get_node("DungeonManager")))
	)
	await _close(scene)
	scene = await _enter(&"")
	var dm = scene.get_node("DungeonManager")
	DungeonState.restore(dm, state, dm.layout.entrance_tile())
	await get_tree().process_frame
	return {"scene": scene, "dm": dm}


func _all(dm, script) -> Array:
	var out: Array = []
	for child in dm.get_children():
		if child.get_script() == script and not child.is_queued_for_deletion():
			out.append(child)
	return out


func _check_kept_mechanisms() -> void:
	print("— what mechanisms keep —")
	_new_game()
	var field: Dictionary = await _revisit(
		&"gates",
		func(dm, _player) -> void:
			for gate in _all(dm, Gateway):
				if gate.kind == Gateway.Kind.LOCKED:
					GameSession.add_object(gate.cost_currency, gate.locked_cost())
					gate.try_open_locked()
	)
	var locked := _all(field.dm, Gateway).filter(func(g): return g.kind == Gateway.Kind.LOCKED)
	_check(not locked.is_empty() and locked.all(_is_open), "a gate paid open stays open")
	await _close(field.scene)

	field = await _revisit(
		&"grounds",
		func(dm, player) -> void:
			for litter in _all(dm, Litter):
				litter.recycle(player)
	)
	var heaps := _all(field.dm, Litter)
	_check(not heaps.is_empty() and heaps.all(_is_recycled), "recycled litter stays floor")
	await _close(field.scene)

	var die_tile := Vector3i(1, 0, 5)
	field = await _revisit(
		&"chests",
		func(dm, player) -> void:
			GameSession.add_object(&"spade", 1)
			var die = _find(dm, Dieverting, die_tile)
			die.destroy(player)
			die._drop_chest([&"tea_drop"] as Array[StringName])
	)
	var die = _find(field.dm, Dieverting, die_tile)
	_check(die != null and not die.is_active(), "a consumed dieverting does not rearm")
	var dropped = _find(field.dm, Chest, die_tile)
	_check(
		dropped != null and dropped.fixed_loot == ([&"tea_drop"] as Array[StringName]),
		"the chest it dropped is still there, with what it holds"
	)
	await _close(field.scene)


func _is_open(gate) -> bool:
	return gate.is_open()


func _is_recycled(litter) -> bool:
	return litter.is_recycled()


func _check_test_scenario_keeps_nothing() -> void:
	print("— a test scenario —")
	_new_game()
	ScenarioCatalog.selected_id = &"world_first"
	var scene = await _enter(&"")
	_check(not GameSession.world_run, "launching a scenario ends the game under way")
	await _leave(scene, MAIN_EXIT)
	_check(
		GameSession.dungeon_states.is_empty() and GameSession.unlocked_dungeons.is_empty(),
		"leaving a scenario keeps and unlocks nothing"
	)
