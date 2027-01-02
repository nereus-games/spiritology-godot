## Headless check of the talents that act on the map, outside encounters:
##  - Reconnaissance Glide: no fall hurts the duo, whoever of the two has it;
##  - Restore: a refresh crystal gives the duo all its ETH back;
##  - Serene Waves: entering a dungeon marks the rival groups of the entry floor on the map, each
##    mark staying put until its group is seen; and Meditating reveals the traps nearby.
## Reveal Traps has its own, `reveal_phase_check.gd`.
##
## Run with: Godot --headless --path . res://scenes/dev/exploration_talents_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const ExplorationAction := preload("res://scripts/exploration/exploration_action.gd")
const ExplorationContext := preload("res://scripts/exploration/abilities/exploration_context.gd")
const ExtraActions := preload("res://scripts/exploration/exploration_extra_actions.gd")
const Minimap := preload("res://scripts/ui/exploration_minimap.gd")
const Placer := preload("res://scripts/exploration/mechanism_placer.gd")
const RefreshCrystal := preload("res://scripts/exploration/mechanisms/refresh_crystal.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const StartingDuo := preload("res://scripts/exploration/starting_duo.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")

const NORTH := Vector3i(0, 0, -1)
const SOUTH := Vector3i(0, 0, 1)

## A variety whose talent does nothing on the map.
const PLAIN := &"erzelak"


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_falls()
	await _check_crystal()
	await _check_marks()
	await _check_marks_in_the_dark()
	await _check_marks_on_coming_back()
	await _check_meditate()
	GameSession.reset()
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## Builds a scenario with the given duo and returns {scene, dm, player, map}.
func _setup(id: StringName, main: StringName, teammate: StringName) -> Dictionary:
	ScenarioCatalog.selected_id = id
	StartingDuo.main_species = main
	StartingDuo.teammate_species = teammate
	return await _enter()


func _enter() -> Dictionary:
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var map := Minimap.new()
	scene.add_child(map)
	await get_tree().process_frame
	return {
		"scene": scene,
		"dm": scene.get_node("DungeonManager"),
		"player": scene.get_node("Player"),
		"map": map
	}


func _teardown(ctx: Dictionary) -> void:
	ctx.scene.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _den() -> Array:
	return [
		GameSession.get_den(GameSession.PartySlot.MAIN),
		GameSession.get_den(GameSession.PartySlot.TEAMMATE)
	]


## Puts a rival group somewhere else, as its own move would.
func _move(dm, rival, to: Vector3i) -> void:
	dm.release(rival.tile)
	rival.teleport_to(to)
	dm.reserve(to, rival)


# --------------------------------------------------------------------------
# Reconnaissance Glide
# --------------------------------------------------------------------------


func _check_falls() -> void:
	print("[Reconnaissance Glide: falls]")
	var full := [GameSession.MAX_DEN, GameSession.MAX_DEN]
	var hurt := [GameSession.MAX_DEN - 10, GameSession.MAX_DEN - 10]
	for duo in [[PLAIN, PLAIN], [&"ravbak", PLAIN], [PLAIN, &"ravbak"]]:
		var spared: bool = duo.has(&"ravbak")
		var expected: Array = full if spared else hurt
		# The "water" scenario's platform, two storeys up: its north edge overhangs the pond west of
		# x = 6, and the ground east of it.
		for from in [Vector3i(7, 2, 6), Vector3i(4, 2, 6)]:
			var ctx := await _setup(&"water", duo[0], duo[1])
			ctx.player.teleport_to(from)
			var fell: bool = await ctx.player._step_off_edge(from + NORTH)
			_check(
				fell and ctx.player.tile.y == 0 and _den() == expected,
				"%s, off an edge at %s: DEN %s" % [duo, from, _den()]
			)
			await _teardown(ctx)
		var ctx := await _setup(&"bridge", duo[0], duo[1])
		var plank := Vector3i.ZERO
		for tile in ctx.dm.layout.floor_tiles():
			if ctx.dm.is_narrow_bridge(tile):
				plank = tile
		ctx.scene.bridge.from_tile = plank
		await ctx.scene.bridge.fall_off(ctx.player)
		_check(
			ctx.player.tile.y < plank.y and _den() == expected,
			"%s, off a narrow bridge: DEN %s" % [duo, _den()]
		)
		await _teardown(ctx)


# --------------------------------------------------------------------------
# Restore
# --------------------------------------------------------------------------


func _check_crystal() -> void:
	print("[Restore: refresh crystals]")
	for teammate in [PLAIN, &"akturlin"]:
		var ctx := await _setup(&"movement", PLAIN, teammate)
		Placer.place(ctx.dm, RefreshCrystal, ctx.player.tile + SOUTH)
		GameSession.set_eth(GameSession.PartySlot.MAIN, 3)
		GameSession.set_eth(GameSession.PartySlot.TEAMMATE, 7)
		GameSession.mark_exploration_ability_used(&"fog_mantel")
		for action in ctx.dm.actions_for(ctx.player.tile, SOUTH, ctx.player):
			if action.id == &"refresh_crystal":
				action.callable.call()
		_check(
			not GameSession.is_exploration_ability_used(&"fog_mantel"),
			"with %s, the crystal refreshes the exploration abilities" % teammate
		)
		var eth := [
			GameSession.get_eth(GameSession.PartySlot.MAIN),
			GameSession.get_eth(GameSession.PartySlot.TEAMMATE)
		]
		var expected := [3, 7] if teammate == PLAIN else [GameSession.MAX_ETH, GameSession.MAX_ETH]
		_check(eth == expected, "...and leaves the duo at %s ETH" % [eth])
		await _teardown(ctx)


# --------------------------------------------------------------------------
# Serene Waves: the marks
# --------------------------------------------------------------------------


func _check_marks() -> void:
	print("[Serene Waves: the positions on the map]")
	# "behaviours" has six groups, each in a room of its own.
	var ctx := await _setup(&"behaviours", PLAIN, PLAIN)
	_check(ctx.dm.rivals().size() == 6, "six groups in the dungeon")
	_check(ctx.map.mapped_rivals(0).is_empty(), "without the talent the map shows none")
	await _teardown(ctx)

	ctx = await _setup(&"behaviours", PLAIN, &"spodra")
	var dm = ctx.dm
	var player = ctx.player
	var initial := {}
	for rival in dm.rivals():
		initial[rival.tile] = true
		rival.rest(9999)
	_check(
		_same(ctx.map.mapped_rivals(0), initial.keys()),
		"with it the map shows all six where they stand (%s)" % [ctx.map.mapped_rivals(0)]
	)

	# One of them walks within its room, out of the player's sight.
	var mover = _in_room(dm, 2)
	var first: Vector3i = mover.tile
	var second := Vector3i(3, 0, 5) if first != Vector3i(3, 0, 5) else Vector3i(3, 0, 4)
	_move(dm, mover, second)
	dm.advance_turn()
	_check(first in ctx.map.mapped_rivals(0), "a mark does not follow a rival nobody sees")
	_check(not (second in ctx.map.mapped_rivals(0)), "...whose new place is not shown")

	# In the same corridor as the player, but behind them; then they turn round.
	_move(dm, mover, Vector3i(5, 0, 2))
	player.teleport_to(Vector3i(5, 0, 6))
	player.set_start_yaw(PI)
	dm.advance_turn()
	_check(first in ctx.map.mapped_rivals(0), "nor one behind the player's back")
	player.set_start_yaw(0.0)
	dm.advance_turn()
	_check(Vector3i(5, 0, 2) in ctx.map.mapped_rivals(0), "a rival in view moves its mark")
	_check(not (first in ctx.map.mapped_rivals(0)), "...off the initial position")
	_move(dm, mover, second)
	dm.advance_turn()
	_check(
		Vector3i(5, 0, 2) in ctx.map.mapped_rivals(0), "out of view again, it stays where last seen"
	)

	# Contact counts as being seen, and a group that is gone leaves no mark.
	dm.sight.note_seen(mover)
	_check(second in ctx.map.mapped_rivals(0), "meeting the rival moves its mark too")
	mover.remove_from_dungeon()
	_check(not (second in ctx.map.mapped_rivals(0)), "a group gone from the dungeon has none")

	# A group that appears later was not there on entering.
	var late = RIVAL_SCENE.instantiate()
	late.position = dm.tile_to_world(Vector3i(5, 0, 19))
	dm.add_child(late)
	_check(ctx.map.mapped_rivals(0).size() == 5, "one that appears later is not shown")
	await _teardown(ctx)

	# Another floor.
	ctx = await _setup(&"movement", &"spodra", PLAIN)
	dm = ctx.dm
	for rival in dm.rivals():
		rival.remove_from_dungeon()
	dm.layout.add_floor(Vector3i(3, 2, 3))
	var above = RIVAL_SCENE.instantiate()
	above.position = dm.tile_to_world(Vector3i(3, 2, 3))
	dm.add_child(above)
	dm.sight.mark_rivals(ctx.player.tile.y)
	_check(dm.sight.marked_tiles().is_empty(), "a rival on another floor is not revealed")
	await _teardown(ctx)


## Whether both hold the same tiles, in any order.
func _same(a: Array, b: Array) -> bool:
	return a.size() == b.size() and a.all(func(tile): return tile in b)


## The group of the "behaviours" scenario in the west room that starts at `z`.
func _in_room(dm, z: int) -> Node:
	for rival in dm.rivals():
		if rival.tile.x < 4 and rival.tile.z >= z and rival.tile.z < z + 4:
			return rival
	return null


func _check_marks_in_the_dark() -> void:
	print("[Serene Waves, in the dark]")
	var ctx := await _setup(&"dark", PLAIN, &"spodra")
	var dm = ctx.dm
	_check(dm.sight.is_dark(), "the scenario is dark")
	var known: Array = dm.sight.marked_tiles()
	_check(not known.is_empty(), "the positions are known all the same (%s)" % [known])
	var hidden := known.filter(func(t): return not dm.sight.tile_visible(t))
	_check(
		not hidden.is_empty() and not ctx.map.mapped_rivals(0).any(func(t): return t in hidden),
		"the map shows none that is out of sight"
	)
	dm.sight.light_tiles(hidden)
	_check(_same(ctx.map.mapped_rivals(0), known), "a lit area shows those standing in it")
	await _teardown(ctx)


func _check_marks_on_coming_back() -> void:
	print("[Serene Waves, on a second visit]")
	GameSession.reset()
	GameSession.main_character = PLAIN
	GameSession.teammate = &"spodra"
	GameSession.world_run = true
	GameSession.current_dungeon = &"dev_world_first"
	var ctx := await _enter()
	var group = ctx.dm.rivals()[0]
	_check(ctx.map.mapped_rivals(0) == [group.tile], "the first visit marks its initial spawn")
	_move(ctx.dm, group, Vector3i(0, 0, 8))
	ctx.player.teleport_to(Vector3i(2, 0, 0))
	ctx.dm.request_exit(Vector3i(2, 0, 0))
	await _teardown(ctx)
	GameSession.dungeon_states = JSON.parse_string(JSON.stringify(GameSession.dungeon_states))
	GameSession.current_dungeon = &"dev_world_first"
	ctx = await _enter()
	_check(
		ctx.map.mapped_rivals(0) == [Vector3i(0, 0, 8)],
		"the second marks the group where it was left (%s)" % [ctx.map.mapped_rivals(0)]
	)
	await _teardown(ctx)
	GameSession.reset()


# --------------------------------------------------------------------------
# Serene Waves: Meditate
# --------------------------------------------------------------------------


func _check_meditate() -> void:
	print("[Serene Waves: Meditate reveals the traps nearby]")
	var reach := BalanceData.current().serene_waves_trap_range
	for teammate in [PLAIN, &"spodra"]:
		var ctx := await _setup(&"movement", PLAIN, teammate)
		for rival in ctx.dm.rivals():
			rival.remove_from_dungeon()
		var here := Vector3i(0, 0, 0)
		ctx.player.teleport_to(here)
		var traps: Array = []
		for tile in [
			Vector3i(0, 0, reach),
			Vector3i(1, 0, reach - 1),
			Vector3i(0, 0, reach + 1),
			Vector3i(1, 0, reach),
			Vector3i(0, 2, 1)
		]:
			ctx.dm.layout.add_floor(tile)
			traps.append(Placer.place(ctx.dm, Trap, tile, {"kind": Trap.Kind.POISON}))
		var context := ExplorationContext.new(ctx.dm, ctx.player)
		var extra := ExtraActions.new(context)  # kept: its actions point at it
		for action in extra.build():
			if action.id == &"meditate":
				ExplorationAction.perform(action, context)
		var seen := traps.map(func(t): return t.revealed)
		if teammate == PLAIN:
			_check(not (true in seen), "without the talent Meditate reveals none")
		else:
			_check(
				seen == [true, true, false, false, false],
				"with it, those within %d tiles on this floor and no other (%s)" % [reach, seen]
			)
			_check(traps[0].is_active(), "a revealed trap is still armed")
		await _teardown(ctx)
