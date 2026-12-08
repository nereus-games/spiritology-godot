## Headless check on what a dungeon does as it is entered, in the Norgzévod frozen lake reached from
## the world map: the encyclopaedia as a key item of the session and of old saves, the visit count,
## `[spawn_at_entry]` and its `[conditions]` (traps drawn at once, decor from the second visit, no
## rival while the encyclopaedia is missing), the event area that gives it, and what the Coal Vetch
## remembers between visits. Nothing is written to the player's save file.
##
## Run with: Godot --headless --path . res://scenes/dev/dungeon_entry_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Parser := preload("res://scripts/dungeon/dungeon_map_parser.gd")
const DungeonState := preload("res://scripts/exploration/dungeon_state.gd")
const DungeonEvents := preload("res://scripts/exploration/dungeon_events.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const Decor := preload("res://scripts/exploration/mechanisms/examinable_decor.gd")

const LAKE := &"norgzevod_frozen_lake"
const ENCYCLOPAEDIA := &"encyclopaedia"
const EVENT := &"shadako_gives_encyclopaedia"
const SAVE := "user://dungeon_entry_check_save.json"

var _plan
var _messages: Array[String] = []


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_plan = Parser.load_slug(LAKE)
	_check_session_flag()
	await _check_lake_config()
	await _check_visits()
	await _check_event_steps()
	await _check_vetch_memory()
	GameSession.reset()
	_finish()


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------


func _new_game() -> void:
	GameSession.reset()
	GameSession.main_character = &"ravbak"
	GameSession.teammate = &"jezal"  # not razél: Reveal Traps would reveal the drawn traps
	GameSession.world_run = true


func _enter() -> Node:
	GameSession.current_dungeon = LAKE
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	_messages.clear()
	scene.get_node("DungeonManager").message_posted.connect(_on_message)
	return scene


func _on_message(text: String) -> void:
	_messages.append(text)


## Leaves by the entrance, and hands the state back as a save would: through JSON.
func _leave(scene: Node) -> void:
	var dm = scene.get_node("DungeonManager")
	scene.get_node("Player").teleport_to(_plan.entrance)
	dm.request_exit(_plan.entrance)
	scene.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	GameSession.dungeon_states = JSON.parse_string(JSON.stringify(GameSession.dungeon_states))


## Decor hangs on walls (Néd: on the lake it replaced a wall, or stood on the tile beside one).
## The gooey marks the mapper draws on G15's north face are listed on G14, the floor in front.
func _check_wall_decor(dm) -> void:
	var front := Vector3i(6, 0, 13)  # G14
	var wall := Vector3i(6, 0, 14)  # G15
	var piece = null
	for m in dm.mechanisms_at(front):
		if m is Decor:
			piece = m
	_check(piece != null and piece.wall_dir == Vector3i(0, 0, 1), "G14's decor hangs on its S wall")
	_check(dm.layout.is_wall(wall), "...and G15 is drawn as a wall")
	_check(dm.mechanisms_at(wall).is_empty(), "...carrying nothing that would replace it")
	var ids := func(facing):
		var out: Array = []
		for a in dm.actions_for(front, facing, null):
			out.append(a.id)
		return out
	_check(ids.call(Vector3i(0, 0, 1)).has(&"examine"), "examined from G14, facing the wall")
	_check(not ids.call(Vector3i(0, 0, -1)).has(&"examine"), "...and not with one's back to it")
	_check(
		(
			not ids.call(Vector3i(1, 0, 0)).has(&"examine")
			and not dm.actions_for(front + Vector3i(0, 0, -1), Vector3i(0, 0, 1), null).any(
				func(a): return a.id == &"examine"
			)
		),
		"...nor from the side, nor from the tile behind"
	)
	_check(_unhung(dm).is_empty(), "every piece the map lists hangs on a wall (%s)" % [_unhung(dm)])


## The decor pieces with no wall behind them, by tile.
func _unhung(dm) -> Array:
	var out: Array = []
	for child in dm.get_children():
		if child is Decor and not child.is_queued_for_deletion():
			var behind: Vector3i = child.tile + child.wall_dir
			if child.wall_dir == Vector3i.ZERO or not dm.layout.is_wall(behind):
				out.append(child.tile)
	return out


## Each piece's wall side, by tile.
func _walls(dm) -> Dictionary:
	var out := {}
	for child in dm.get_children():
		if child is Decor and not child.is_queued_for_deletion():
			out[child.tile] = child.wall_dir
	return out


func _count(dm, script) -> int:
	return _tiles(dm, script).size()


func _tiles(dm, script) -> Array:
	var out: Array = []
	for child in dm.get_children():
		if child.get_script() == script and not child.is_queued_for_deletion():
			out.append(child.tile)
	out.sort()
	return out


func _map_count(kind: StringName) -> int:
	var n := 0
	for p in _plan.placements:
		if p["kind"] == kind:
			n += 1
	return n


func _rule(section: String, key: String) -> int:
	return int(_plan.rule(section, key, 0))


## The event area's tiles, and a floor tile of it with a floor neighbour outside it.
func _area() -> Dictionary:
	var areas := DungeonEvents.areas_of(_plan)
	return areas[0].tiles if not areas.is_empty() else {}


## `count` steps that end on tiles outside the area: back and forth between two floor tiles.
func _walk_outside(scene: Node, count: int, from_turn: int) -> int:
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	var area := _area()
	var a := Vector3i(13, 0, 28)  # N29 and O29, on the ice south-east of the area
	var b := Vector3i(14, 0, 28)
	var turn := from_turn
	for i in count:
		player.teleport_to(b if player.tile == a else a)
		turn += 1
		scene._on_turn_advanced(turn)
	_check(
		dm.is_floor(a) and dm.is_floor(b) and not area.has(a) and not area.has(b),
		"(the walk is on floor outside the area)"
	)
	return turn


# --------------------------------------------------------------------------
# The encyclopaedia as a key item
# --------------------------------------------------------------------------


func _check_session_flag() -> void:
	print("— the encyclopaedia in the session —")
	_new_game()
	_check(not GameSession.has_key_item(ENCYCLOPAEDIA), "a new game starts without it")
	_check(GameSession.dungeon_visits(LAKE) == 0, "and with no visit anywhere")
	var saved_path: String = SaveSystem.save_path
	SaveSystem.save_path = SAVE
	GameSession.give_key_item(ENCYCLOPAEDIA)
	GameSession.fired_events[String(EVENT)] = true
	GameSession.dungeon_states = {String(LAKE): {"visits": 3}}
	SaveSystem.save_game()
	GameSession.reset()
	SaveSystem.load_game()
	_check(GameSession.has_key_item(ENCYCLOPAEDIA), "a save keeps it")
	_check(GameSession.fired_events.has(String(EVENT)), "...and the events that happened")
	_check(GameSession.dungeon_visits(LAKE) == 3, "...and the visit count, in the dungeon state")
	# A save from before key items: no such key at all.
	var old := FileAccess.open(SAVE, FileAccess.WRITE)
	old.store_string(
		JSON.stringify(
			{"version": 1, "main_character": "ravbak", "dungeon_states": {"x": {"lit": []}}}
		)
	)
	old.close()
	GameSession.reset()
	SaveSystem.load_game()
	_check(GameSession.has_key_item(ENCYCLOPAEDIA), "an older save loads as holding it")
	_check(not GameSession.fired_events.has(String(EVENT)), "...with no event fired")
	_check(GameSession.dungeon_visits(&"x") == 1, "an older dungeon state counts one visit")
	SaveSystem.delete_save()
	SaveSystem.save_path = saved_path


# --------------------------------------------------------------------------
# The lake's config, read from data and the map
# --------------------------------------------------------------------------


func _check_lake_config() -> void:
	print("— the lake's config —")
	_new_game()
	var scene = await _enter()
	var dm = scene.get_node("DungeonManager")
	var config: DungeonConfig = dm.config
	_check(config != null and config.on_world_map, "the lake has a config, on the world map")
	_check(config.spawn_points.size() == _map_count(&"rival_spawn"), "spawn points from the map")
	_check(config.initial_spawns == _rule("spawn_at_entry", "rivals"), "groups at entry: rules.cfg")
	var turns: Array = _plan.rule("coal_vetch", "arrival_turns", [])
	var arrivals: Array = config.coal_vetch_arrivals
	_check(arrivals.size() == 5 and turns.size() == 5, "5 Coal Vetch arrivals from the map")
	var in_order := arrivals.size() == 5
	for i in arrivals.size():
		in_order = in_order and arrivals[i].turn == int(turns[i])
	_check(in_order, "...each with its turn from rules.cfg, in reading order")
	_check(
		arrivals.size() == 5 and arrivals[0].tile == Vector3i(21, 0, 11),
		"...the first being V12 on floor 0"
	)
	_check(not config.decor_spots.is_empty(), "decor spots: the free tiles of the map")
	var bad := 0
	var safe: Dictionary = _plan.tiles_with_tag("safe")
	for tile in config.decor_spots:
		if (
			not _plan.is_floor(tile)
			or not _plan.placements_at(tile).is_empty()
			or tile == _plan.entrance
			or _plan.exits.has(tile)
			or safe.has(tile)
			or _plan.has_tag(tile, "unreachable_ok")
		):
			bad += 1
	_check(bad == 0, "...none on a placement, an exit, the entrance or a tile left out")
	_check(
		not config.decor_spots.has(Vector3i(5, 0, 24)), "...nor on the tile out of the water (F25)"
	)
	await _leave(scene)


# --------------------------------------------------------------------------
# Visits: what is drawn, and when rivals come
# --------------------------------------------------------------------------


func _check_visits() -> void:
	print("— visits of the lake —")
	_new_game()
	var map_traps := _map_count(&"trap")
	var map_decor := _map_count(&"decor")
	var drawn_traps := _rule("spawn_at_entry", "traps")
	var drawn_decor := _rule("spawn_at_entry", "examinable_decor")

	var scene = await _enter()
	var dm = scene.get_node("DungeonManager")
	_check(int(dm.visit["number"]) == 1, "visit 1")
	_check(_count(dm, Trap) == map_traps + drawn_traps, "the traps are drawn at the first entry")
	_check(_count(dm, Decor) == map_decor, "no decor drawn on the first visit")
	_check(dm.rivals().is_empty(), "no rival without the encyclopaedia")
	var start: Vector3i = scene.get_node("Player").tile
	_check_wall_decor(dm)
	var traps_1 := _tiles(dm, Trap)
	_check(not traps_1.has(start), "...and no trap on the start tile")
	for turn in range(1, 61):
		scene._on_turn_advanced(turn)
	_check(dm.rivals().is_empty(), "no wave either, 60 turns on")
	await _leave(scene)
	var state: Dictionary = GameSession.dungeon_states[String(LAKE)]
	_check(int(state.visits) == 1 and not state.populated, "the state: one visit, nobody spawned")
	_check(state.drawn_traps.size() == drawn_traps, "...and the drawn traps")

	scene = await _enter()
	dm = scene.get_node("DungeonManager")
	_check(int(dm.visit["number"]) == 2, "visit 2")
	_check(_tiles(dm, Trap) == traps_1, "the same traps, on the same tiles")
	_check(dm.rivals().is_empty(), "still no rival without the encyclopaedia")
	_check(_count(dm, Decor) == map_decor + drawn_decor, "the decor is drawn from the second visit")
	_check(_unhung(dm).is_empty(), "...every piece on a wall (%s)" % [_unhung(dm)])
	var decor_2 := _tiles(dm, Decor)
	var walls_2 := _walls(dm)
	await _leave(scene)

	GameSession.give_key_item(ENCYCLOPAEDIA)
	scene = await _enter()
	dm = scene.get_node("DungeonManager")
	_check(_tiles(dm, Decor) == decor_2, "visit 3: the decor stays where it was drawn")
	_check(_walls(dm) == walls_2, "...on the same walls")
	_check(_tiles(dm, Trap) == traps_1, "...and so do the traps")
	_check(
		dm.rivals().size() == _rule("spawn_at_entry", "rivals"),
		"the first entry with the encyclopaedia has the initial spawns"
	)
	for rival in dm.rivals():
		rival.remove_from_dungeon()
	await _leave(scene)

	scene = await _enter()
	dm = scene.get_node("DungeonManager")
	_check(int(dm.visit["number"]) == 4, "visit 4")
	_check(dm.rivals().is_empty(), "initial spawns do not happen again")
	await _leave(scene)


# --------------------------------------------------------------------------
# The event area
# --------------------------------------------------------------------------


func _check_event_steps() -> void:
	print("— the event area —")
	_new_game()
	var area := _area()
	var steps := int(DungeonEvents.areas_of(_plan)[0].steps) if not area.is_empty() else -1
	_check(steps == 4, "the lake's event waits 4 steps")
	var scene = await _enter()
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	var turn := _walk_outside(scene, 3, 0)
	_check(not GameSession.has_key_item(ENCYCLOPAEDIA), "steps outside the area count for nothing")
	player.teleport_to(Vector3i(8, 0, 24))  # I25, in the area
	turn += 1
	scene._on_turn_advanced(turn)
	_check(not GameSession.has_key_item(ENCYCLOPAEDIA), "entering the area is step 0")
	# Turning on the spot is a turn of the map, not a step.
	for i in 5:
		turn += 1
		scene._on_turn_advanced(turn)
	_check(not GameSession.has_key_item(ENCYCLOPAEDIA), "turning on the spot is no step")
	turn = _walk_outside(scene, steps - 1, turn)
	_check(not GameSession.has_key_item(ENCYCLOPAEDIA), "%d steps on, not yet" % (steps - 1))
	turn = _walk_outside(scene, 1, turn)
	_check(GameSession.has_key_item(ENCYCLOPAEDIA), "the %dth step out: Shadako gives it" % steps)
	_check(GameSession.fired_events.has(String(EVENT)), "...the event is marked as having happened")
	var said := TranslationServer.translate("EVENT_SHADAKO_GIVES_ENCYCLOPAEDIA")
	_check(
		_messages.has(said) and said != "EVENT_SHADAKO_GIVES_ENCYCLOPAEDIA",
		"...and the banner says so"
	)
	# Waves start the moment it is given: the next multiple of the interval brings a group.
	var interval: int = dm.config.spawn_interval_turns
	var next := (turn / interval + 1) * interval
	for t in range(turn + 1, next + 1):
		scene._on_turn_advanced(t)
	_check(dm.rivals().size() == 1, "rivals' waves start once it is owned")
	_messages.clear()
	player.teleport_to(Vector3i(8, 0, 24))
	scene._on_turn_advanced(next + 1)
	_walk_outside(scene, steps + 1, next + 1)
	_check(not _messages.has(said), "the event happens once")
	await _leave(scene)

	# Holding it already, there is nothing to give, and no event.
	_new_game()
	GameSession.give_key_item(ENCYCLOPAEDIA)
	scene = await _enter()
	player = scene.get_node("Player")
	player.teleport_to(Vector3i(8, 0, 24))
	scene._on_turn_advanced(1)
	_walk_outside(scene, steps, 1)
	_check(
		not GameSession.fired_events.has(String(EVENT)), "with the encyclopaedia in hand, no event"
	)
	await _leave(scene)


# --------------------------------------------------------------------------
# The Coal Vetch between visits
# --------------------------------------------------------------------------


func _check_vetch_memory() -> void:
	print("— the Coal Vetch between visits —")
	_new_game()
	var scene = await _enter()
	var vetch = scene.get_node("DungeonManager").coal_vetch
	_check(vetch != null and vetch.pending_count() == 5, "the lake's five agents are due")
	var first_price: int = vetch.price()
	vetch.bribes = 2  # as if paid twice
	for turn in range(1, 200):
		vetch.on_turn(turn)
	_check(vetch.pending_count() < 5, "(some have come)")
	await _leave(scene)
	_check(int(GameSession.dungeon_states[String(LAKE)].vetch_bribes) == 2, "the bribes are saved")
	scene = await _enter()
	vetch = scene.get_node("DungeonManager").coal_vetch
	_check(vetch.bribes == 2 and vetch.price() > first_price, "the price goes on rising")
	_check(vetch.pending_count() == 5, "the arrivals start over with the visit")
	await _leave(scene)
