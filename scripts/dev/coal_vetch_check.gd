## Headless check of the Coal Vetch, through both of its entrances.
##
## In an encounter: repeated Examines of one rival call an agent at the configured threshold and
## chance, at most once; so does a player character's Use Ability; Steal runs the risk too, and
## fails while an agent is there; the agent joins the rivals, takes turns from the next round,
## is an ordinary rival of a variety present (or of the configured ones), with the maximums of a
## rival present, talks half as much, yields IFP like any other, and goes back to no group; the
## dice are the agent's own.
##
## In a dungeon: the arrivals happen on their turns, on their tiles; an agent walks the shortest
## path to the player, across floors by staircase; meeting it opens an encounter, which it is there
## for from the start as the Coal Vetch's agent, and what is left of it hunts on; the corruptible
## agent delays the agents still to come, for a price that rises each time; the data round-trips.
##
## Runs the "stairs" scenario for its two floors; the dungeon config is built here, so no data file
## has to carry level content for it.
##
## Run with: Godot --headless --path . res://scenes/dev/coal_vetch_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const CoalVetch := preload("res://scripts/exploration/coal_vetch.gd")
const EncounterVetch := preload("res://scripts/encounter/encounter_coal_vetch.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const NarrowBridge := preload("res://scripts/exploration/mechanisms/narrow_bridge.gd")
const Placer := preload("res://scripts/exploration/mechanism_placer.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")

var _balance: BalanceData
var _saved := {}

const BALANCE_FIELDS := [
	"coal_vetch_examine_threshold",
	"coal_vetch_chance",
	"coal_vetch_steal_appear_chance",
	"coal_vetch_steal_fail_chance",
	"coal_vetch_talk_factor",
	"coal_vetch_delay_turns",
	"coal_vetch_bribe_base",
	"coal_vetch_bribe_step",
	"coal_vetch_agent_species",
]
## A variety absent from the test encounter, listed as working for the Coal Vetch.
const AGENT_VARIETY := &"basipik"


## Plays queued actions, then passes.
class Player:
	extends "res://scripts/encounter/agents/encounter_agent.gd"
	var queued: Array = []

	func decide(individual: EncounterIndividual, _manager: EncounterManager) -> EncounterAction:
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_balance = BalanceData.current()
	for f in BALANCE_FIELDS:
		_saved[f] = _balance.get(f)
	await _check_examines()
	await _check_ability()
	await _check_agent_is_a_rival()
	await _check_steal()
	await _check_dice_are_its_own()
	await _check_dungeon()
	for f in BALANCE_FIELDS:
		_balance.set(f, _saved[f])
	_finish()


# --------------------------------------------------------------------------
# In an encounter
# --------------------------------------------------------------------------


func _examine(target: EncounterIndividual) -> EncounterAction:
	return EncounterAction.of_kind(EncounterAction.Kind.EXAMINE, [target])


func _steal(target: EncounterIndividual) -> EncounterAction:
	return EncounterAction.of_kind(EncounterAction.Kind.STEAL, [target])


## Two players and two rivals in the order [p0, p1, r0, r1].
func _encounter(seed := 20261029) -> EncounterManager:
	var all: Array = []
	for id in [&"kalilk", &"fliritus"]:
		all.append(EncounterManager.make_individual(id, true))
	for id in [&"skorpis", &"skorpis"]:
		all.append(EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup([all[0], all[1]], [all[2], all[3]], seed)
	m.timeline.order = all.duplicate()
	for f in all:
		m.set_agent(f, Player.new())
		f.eth = 20
	return m


func _play(m: EncounterManager, who: EncounterIndividual, actions: Array) -> void:
	(m.agent_for(who) as Player).queued = actions


## The causes of every agent announced.
func _appearances(m: EncounterManager) -> Array:
	var seen: Array = []
	m.agent_appeared.connect(func(cause): seen.append(cause))
	return seen


func _check_examines() -> void:
	print("[repeated Examines]")
	_balance.coal_vetch_examine_threshold = 2
	_balance.coal_vetch_chance = 1.0
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	var seen := _appearances(m)
	_play(m, p0, [_examine(m.rivals[0]), _examine(m.rivals[1])])
	await m.run(2)
	_check(seen.is_empty(), "one Examine of each of two rivals calls nobody")
	_check(not m.coal_vetch_present, "...and no agent is present")
	m.free()

	m = _encounter()
	p0 = m.players[0]
	seen = _appearances(m)
	_play(m, p0, [_examine(m.rivals[0]), _examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(3)
	_check(
		seen == [&"examines"], "the second Examine of one rival calls an agent, once (%s)" % [seen]
	)
	_check(m.coal_vetch_present, "...which is then present")
	m.free()

	# A rival's Examine does not count, and neither does one on a teammate.
	m = _encounter()
	var r0: EncounterIndividual = m.rivals[0]
	var r1: EncounterIndividual = m.rivals[1]
	seen = _appearances(m)
	_play(m, r0, [_examine(m.players[0]), _examine(m.players[0]), _examine(m.players[0])])
	await m.run(3)
	_check(seen.is_empty(), "a rival's Examines call nobody")
	m.free()

	# The chance is what decides it.
	_balance.coal_vetch_chance = 0.0
	m = _encounter()
	p0 = m.players[0]
	seen = _appearances(m)
	_play(m, p0, [_examine(m.rivals[0]), _examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(3)
	_check(seen.is_empty(), "at a chance of 0, repeated Examines call nobody")
	m.free()

	# One roll per rival, at the threshold: a miss there is not tried again on the next Examine.
	_balance.coal_vetch_chance = 0.0
	m = _encounter()
	p0 = m.players[0]
	seen = _appearances(m)
	_play(m, p0, [_examine(m.rivals[0]), _examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(2)
	_balance.coal_vetch_chance = 1.0
	await m.run(1)
	_check(seen.is_empty(), "a third Examine of the same rival does not roll again")
	m.free()

	# The threshold too.
	_balance.coal_vetch_chance = 1.0
	_balance.coal_vetch_examine_threshold = 3
	m = _encounter()
	p0 = m.players[0]
	seen = _appearances(m)
	_play(m, p0, [_examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(2)
	_check(seen.is_empty(), "at a threshold of 3, two Examines call nobody")
	m.free()

	_balance.coal_vetch_examine_threshold = 2


func _ability(slug: StringName, targets: Array) -> EncounterAction:
	return EncounterAction.use_ability(load("res://data/abilities/%s.tres" % slug), targets)


func _check_ability() -> void:
	print("[Use Ability]")
	_balance.coal_vetch_chance = 1.0
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var seen := _appearances(m)
	_play(m, p0, [_ability(&"one_s_ethos", [m.rivals[0]]), _ability(&"one_s_ethos", [m.rivals[0]])])
	await m.run(2)
	_check(
		seen == [&"ability"], "a player character's Use Ability calls an agent, once (%s)" % [seen]
	)
	m.free()

	# Only the first Use Ability rolls: one that missed is not tried again.
	_balance.coal_vetch_chance = 0.0
	m = _encounter()
	p0 = m.players[0]
	seen = _appearances(m)
	_play(m, p0, [_ability(&"one_s_ethos", [m.rivals[0]]), _ability(&"one_s_ethos", [m.rivals[0]])])
	await m.run(1)
	_balance.coal_vetch_chance = 1.0
	await m.run(1)
	_check(seen.is_empty(), "only the first Use Ability of the encounter rolls")
	m.free()

	m = _encounter()
	seen = _appearances(m)
	_play(m, m.rivals[0], [_ability(&"one_s_ethos", [m.players[0]])])
	await m.run(1)
	_check(seen.is_empty(), "a rival's Use Ability calls nobody")
	m.free()

	_balance.coal_vetch_chance = 0.0
	m = _encounter()
	p0 = m.players[0]
	seen = _appearances(m)
	_play(m, p0, [_ability(&"one_s_ethos", [m.rivals[0]])])
	await m.run(1)
	_check(seen.is_empty(), "at a chance of 0, Use Ability calls nobody")
	m.free()


func _check_agent_is_a_rival() -> void:
	print("[the agent, a rival]")
	_balance.coal_vetch_chance = 1.0
	_balance.coal_vetch_examine_threshold = 2
	_balance.coal_vetch_talk_factor = 0.5
	# As shipped, the list is the doc's; emptied, an agent is of a variety present.
	_check(
		_saved["coal_vetch_agent_species"].size() == 11,
		"11 varieties work for the Coal Vetch (%s)" % [_saved["coal_vetch_agent_species"]]
	)
	_balance.coal_vetch_agent_species = [] as Array[StringName]
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	m.rivals[0].max_den = 80
	m.rivals[1].max_den = 60
	m.rivals[0].max_eth = 40
	m.rivals[1].max_eth = 70
	var gained: Array = []
	m.ifp_earned.connect(func(sid, _a, _f, _e, _y): gained.append(sid))
	var acted: Array = []
	m.turn_taken.connect(func(who, _action, _l): acted.append(who))
	_play(m, p0, [_examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(2)
	var agent: EncounterIndividual = null
	for r in m.rivals:
		if r.is_coal_vetch_agent:
			agent = r
	_check(agent != null, "the agent joins the rivals")
	if agent == null:
		m.free()
		return
	_check(m.timeline.order.back() == agent, "...at the end of the turn order")
	_check(not acted.has(agent), "...and does not play in the round it came")
	var kinds: Array = []
	for r in m.rivals:
		if r != agent:
			kinds.append(r.species_id())
	_check(
		kinds.has(agent.species_id()) and not agent.is_forlorn,
		"...an ordinary rival of a variety present (%s)" % agent.species_id()
	)
	_check(
		(
			(agent.max_den == 80 and agent.max_eth == 40)
			or (agent.max_den == 60 and agent.max_eth == 70)
		),
		"...with the maximums of a rival present (%d / %d)" % [agent.max_den, agent.max_eth]
	)
	_check(agent.den == agent.max_den and agent.eth == agent.max_eth, "...at full")
	_check(
		is_equal_approx(m.talker_chance(agent), agent.species.talker_chance * 0.5),
		"it talks half as much (%.3f)" % m.talker_chance(agent)
	)
	_check(m.living_opponents(p0).has(agent), "the duo has it to face")
	_play(m, p0, [_examine(agent)])
	gained.clear()
	await m.run(1)
	_check(gained.has(agent.species_id()), "an Examine of it yields IFP, as of any rival")
	var unknown := true
	for aid in agent.ability_ids:
		unknown = unknown and load("res://data/abilities/%s.tres" % aid) != null
	_check(not agent.ability_ids.is_empty() and unknown, "its abilities all exist")
	_check(acted.has(agent), "it plays from the next round")
	var report := m.rival_report()
	_check(report.size() == 2, "it is left out of the report to the map (%d)" % report.size())
	_check(agent.called_in, "...being called in")
	m.free()
	# The varieties that work for the Coal Vetch, once listed, are the only ones drawn.
	_balance.coal_vetch_agent_species = [AGENT_VARIETY]
	m = _encounter()
	_play(m, m.players[0], [_examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(2)
	agent = null
	for r in m.rivals:
		if r.is_coal_vetch_agent:
			agent = r
	_check(
		agent != null and agent.species_id() == AGENT_VARIETY,
		"with the Coal Vetch's varieties listed, the agent is one of them"
	)
	m.free()


func _check_steal() -> void:
	print("[Steal]")
	_balance.coal_vetch_steal_appear_chance = 1.0
	_balance.coal_vetch_steal_fail_chance = 1.0
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var seen := _appearances(m)
	var lines: Array = []
	m.turn_taken.connect(func(_who, _action, l): lines.append_array(l))
	_play(m, p0, [_steal(m.rivals[0])])
	await m.run(1)
	var target: String = m.rivals[0].display_name()
	_check(seen == [&"steal"], "Steal can call an agent (%s)" % [seen])
	_check(
		lines.has(m.tr("LOG_STEAL_FAILS_VETCH") % target),
		"...and fails while the agent is there, at a failure chance of 1"
	)
	m.free()

	_balance.coal_vetch_steal_fail_chance = 0.0
	m = _encounter()
	p0 = m.players[0]
	lines = []
	m.turn_taken.connect(func(_who, _action, l): lines.append_array(l))
	_play(m, p0, [_steal(m.rivals[0])])
	await m.run(1)
	_check(
		lines.has(m.tr("LOG_STEAL_NOTHING") % m.rivals[0].display_name()),
		"at a failure chance of 0, it goes through (%s)" % [lines]
	)
	m.free()

	_balance.coal_vetch_steal_appear_chance = 0.0
	_balance.coal_vetch_steal_fail_chance = 1.0
	m = _encounter()
	p0 = m.players[0]
	seen = _appearances(m)
	lines = []
	m.turn_taken.connect(func(_who, _action, l): lines.append_array(l))
	_play(m, p0, [_steal(m.rivals[0])])
	await m.run(1)
	_check(
		seen.is_empty() and not lines.has(m.tr("LOG_STEAL_FAILS_VETCH") % target),
		"with no risk of an agent, there is none to make it fail"
	)
	m.free()


## The same seed gives the same encounter whether the agent's dice are rolled or not: they are its
## own. (Once an agent HAS come, it plays, and draws from the encounter's dice like any rival.)
func _check_dice_are_its_own() -> void:
	print("[the agent's own dice]")
	_balance.coal_vetch_chance = 0.0
	var first: int = await _roll_after_examines(99)
	var second: int = await _roll_after_examines(2)
	_check(first == second, "the encounter's own random draws do not depend on the agent's")


func _roll_after_examines(threshold: int) -> int:
	_balance.coal_vetch_examine_threshold = threshold
	var m := _encounter(777)
	_play(m, m.players[0], [_examine(m.rivals[0]), _examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(3)
	var draw := m.rng.randi()
	m.free()
	return draw


# --------------------------------------------------------------------------
# In a dungeon
# --------------------------------------------------------------------------


func _arrival(tile: Vector3i, turn: int) -> CoalVetchArrival:
	var a := CoalVetchArrival.new()
	a.tile = tile
	a.turn = turn
	return a


func _config(arrivals: Array, corruptible := false) -> DungeonConfig:
	var cfg := DungeonConfig.new()
	cfg.id = &"vetch_check"
	for a in arrivals:
		cfg.coal_vetch_arrivals.append(a)
	cfg.has_corruptible_agent = corruptible
	cfg.corruptible_agent_tile = Vector3i(3, 0, 2)
	return cfg


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _check_dungeon() -> void:
	ScenarioCatalog.selected_id = &"stairs"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var dm: DungeonManager = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	_balance.coal_vetch_delay_turns = 20
	_balance.coal_vetch_bribe_base = 1
	_balance.coal_vetch_bribe_step = 1

	await _check_config_roundtrip()
	_check_arrivals(dm)
	_check_shortest_path(dm)
	await _check_pursuit(dm, player)
	await _check_contact(dm, player)
	_check_who_arrives(dm)
	_check_bribes(dm)
	scene.queue_free()
	await get_tree().process_frame
	await _check_encounter_with_an_agent()


func _check_config_roundtrip() -> void:
	print("[the data side]")
	var cfg := _config([_arrival(Vector3i(0, 0, 0), 5), _arrival(Vector3i(7, 0, 12), 9)], true)
	var path := "user://vetch_check_config.tres"
	_check(ResourceSaver.save(cfg, path) == OK, "a dungeon config with arrivals saves")
	var back = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	_check(
		back != null and back.coal_vetch_arrivals.size() == 2, "...and loads back with its arrivals"
	)
	if back != null:
		_check(
			(
				back.coal_vetch_arrivals[1].tile == Vector3i(7, 0, 12)
				and back.coal_vetch_arrivals[1].turn == 9
				and back.has_corruptible_agent
				and back.corruptible_agent_tile == Vector3i(3, 0, 2)
			),
			"...tiles, turns and the corruptible agent intact"
		)
	DirAccess.remove_absolute(path)


func _check_arrivals(dm: DungeonManager) -> void:
	print("[arrivals]")
	var v := CoalVetch.new(
		_config([_arrival(Vector3i(0, 0, 0), 3), _arrival(Vector3i(7, 0, 12), 5)]), dm
	)
	_check(
		v.pending_count() == 2 and v.next_due() == 3,
		"two arrivals are pending, the first on turn 3"
	)
	_check(v.on_turn(1).is_empty() and v.on_turn(2).is_empty(), "nobody comes before the turn")
	var came := v.on_turn(3)
	_check(came.size() == 1, "one agent on turn 3")
	_check(came[0].tile == Vector3i(0, 0, 0), "...on its arrival tile")
	_check(dm.agents().size() == 1 and dm.rivals().is_empty(), "...an agent, not a rival group")
	_check(v.on_turn(4).is_empty(), "nobody on turn 4")
	came += v.on_turn(5)
	_check(
		came.size() == 2 and came[1].tile == Vector3i(7, 0, 12), "the second, on its own tile, on 5"
	)
	_check(v.pending_count() == 0 and v.arrived == 2, "nothing left to come")
	for a in dm.agents():
		a.remove_from_dungeon()


func _check_shortest_path(dm: DungeonManager) -> void:
	print("[shortest path]")
	var flat := dm.tile_search.shortest_path(Vector3i(0, 0, 0), Vector3i(3, 0, 5))
	var steps: Dictionary = dm.tile_search.walking_distances(Vector3i(0, 0, 0), 20)
	_check(
		flat.size() - 1 == steps[Vector3i(3, 0, 5)], "on one floor, as long as the shortest walk"
	)
	var up := dm.tile_search.shortest_path(Vector3i(0, 0, 0), Vector3i(1, 1, 6))
	_check(up.size() == 7, "to the floor above: 7 tiles (%d)" % up.size())
	var at := up.find(Vector3i(1, 0, 3))
	_check(
		at >= 0 and at + 1 < up.size() and up[at + 1] == Vector3i(1, 1, 5),
		"...by the staircase, which is one step"
	)
	_check(
		dm.tile_search.shortest_path(Vector3i(0, 0, 0), Vector3i(50, 0, 50)).is_empty(),
		"no path to nowhere"
	)


func _check_pursuit(dm: DungeonManager, player) -> void:
	print("[pursuit]")
	var goal := Vector3i(1, 1, 6)
	player.teleport_to(goal)
	var route := dm.tile_search.shortest_path(Vector3i(0, 0, 0), goal, true)
	var v := CoalVetch.new(_config([_arrival(Vector3i(0, 0, 0), 2)]), dm)
	dm.advance_turn()
	v.on_turn(dm.turn_count)
	dm.advance_turn()
	v.on_turn(dm.turn_count)
	var agent: Node = dm.agents()[0] if not dm.agents().is_empty() else null
	_check(agent != null, "the agent is there on turn 2")
	if agent == null:
		return
	var encounters := _record_encounters(dm)
	var followed := true
	var guard := 0
	while encounters.is_empty() and guard < 20:
		guard += 1
		var before: Vector3i = agent.tile
		dm.advance_turn()
		await _wait(0.3)
		if agent.tile != before and route.find(agent.tile) != route.find(before) + 1:
			followed = false
	_check(encounters == [[agent, true]], "it reaches the player: an encounter (%d turns)" % guard)
	_check(followed, "...every step along the shortest path, the staircase included")
	_check(agent.tile != goal, "...from the tile it was on")
	_check(
		guard == route.size() - 1 + 1 or guard == route.size(),
		(
			"...in as many turns as the path has steps, after its arrival turn (%d for %d)"
			% [guard, route.size() - 1]
		)
	)

	agent.remove_from_dungeon()
	player.teleport_to(Vector3i(3, 0, 0))


## Takes the scene's own handler off `dm`, and returns the list its encounters go to from now on, as
## [rival, initiated_by_rival].
func _record_encounters(dm: DungeonManager) -> Array:
	for c in dm.encounter_requested.get_connections():
		dm.encounter_requested.disconnect(c.callable)
	var met: Array = []
	dm.encounter_requested.connect(func(r, by) -> void: met.append([r, by]))
	return met


func _check_contact(dm: DungeonManager, player) -> void:
	print("[contact with an agent]")
	var at := Vector3i(3, 0, 5)
	var v := CoalVetch.new(_config([_arrival(at, 1), _arrival(at, 1)]), dm)
	var came := v.on_turn(1)
	var agent: Node = came[0]
	came[1].remove_from_dungeon()
	var met := _record_encounters(dm)
	player.teleport_to(at + Vector3i(0, 0, -1))
	await player._step(Vector3i(0, 0, 1), false)
	_check(met == [[agent, false]], "the player's step into it opens the encounter (%s)" % [met])
	met.clear()

	# It sees through a torment veil, on its own move as when it ends up on the duo's tile.
	player.set_unpursued(3)
	agent._fresh = false
	agent.take_turn(player.tile)
	_check(met == [[agent, true]], "a torment veil does not stop it")
	met.clear()
	player.teleport_to(at)
	agent.meet_duo()
	_check(met == [[agent, true]], "...nor when it ends up on the duo's tile")
	met.clear()
	player.unpursued_moves = 0

	# After an encounter it pauses like a rival group, then hunts again.
	player.teleport_to(at + Vector3i(0, 0, -3))
	agent.rest(1)
	agent.take_turn(player.tile)
	_check(agent.tile == at, "it rests after an encounter")
	agent.take_turn(player.tile)
	_check(agent.tile == at + Vector3i(0, 0, -1), "...then hunts again (%s)" % agent.tile)
	agent.remove_from_dungeon()

	# On a plank, both fall, as with a rival.
	var plank := Vector3i(40, 2, 40)
	dm.layout.add_floor(plank)
	dm.layout.add_floor(plank + Vector3i(0, 0, 1))
	Placer.place(dm, NarrowBridge, plank)
	var collisions: Array = []
	for c in dm.bridge_collision.get_connections():
		dm.bridge_collision.disconnect(c.callable)
	dm.bridge_collision.connect(func(r, t) -> void: collisions.append([r, t]))
	agent = CoalVetch.new(_config([_arrival(plank + Vector3i(0, 0, 1), 1)]), dm).on_turn(1)[0]
	agent._fresh = false
	player.teleport_to(plank)
	agent.take_turn(plank)
	_check(
		collisions == [[agent, plank]] and met.is_empty(), "on a plank, it has both of them fall"
	)
	agent.remove_from_dungeon()
	player.teleport_to(Vector3i(3, 0, 0))


## An agent on the map is drawn as one called into an encounter is.
func _check_who_arrives(dm: DungeonManager) -> void:
	print("[who arrives]")
	_balance.coal_vetch_agent_species = [AGENT_VARIETY]
	var v := CoalVetch.new(_config([_arrival(Vector3i(0, 0, 0), 1)]), dm)
	var agent: Node = v.on_turn(1)[0]
	var member = agent.members[0]
	_check(
		agent.members.size() == 1 and agent.encounter_species() == [AGENT_VARIETY],
		"one individual, of a variety that works for the Coal Vetch"
	)
	_check(
		member.max_den == _balance.base_den and member.max_eth == _balance.base_eth,
		"with no rival on the map, the base maximums (%d / %d)" % [member.max_den, member.max_eth]
	)
	var usual := Mood.starting(GameData.species(AGENT_VARIETY))
	_check(member.mood.pack() == usual.pack(), "...and the mood an agent has in an encounter")
	agent.remove_from_dungeon()

	var group = RIVAL_SCENE.instantiate()
	group.members = [RivalMember.new(&"ravbak", 73, 31)]
	group.position = dm.tile_to_world(Vector3i(0, 0, 0))
	dm.add_child(group)
	v = CoalVetch.new(_config([_arrival(Vector3i(0, 0, 2), 1)]), dm)
	agent = v.on_turn(1)[0]
	member = agent.members[0]
	_check(
		member.den == 73 and member.max_den == 73 and member.eth == 31 and member.max_eth == 31,
		"otherwise those of a rival there, at full (%d / %d)" % [member.den, member.eth]
	)
	agent.remove_from_dungeon()
	group.remove_from_dungeon()
	_balance.coal_vetch_agent_species = _saved["coal_vetch_agent_species"]


## The whole way, in the scenario itself: an agent reaches the duo, the encounter opens, and its
## outcome comes back to the map.
func _check_encounter_with_an_agent() -> void:
	print("[the encounter an agent opens]")
	_balance.coal_vetch_examine_threshold = 2
	_balance.coal_vetch_chance = 1.0
	ScenarioCatalog.selected_id = &"coal_vetch"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var dm: DungeonManager = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	var arrivals := [_arrival(Vector3i(1, 0, 1), 1), _arrival(Vector3i(1, 0, 2), 1)]
	var came := CoalVetch.new(_config(arrivals), dm).on_turn(1)
	var agent: Node = came[0]
	var second: Node = came[1]
	var den: int = agent.den
	GameSession.set_den(GameSession.PartySlot.MAIN, 100)
	GameSession.set_den(GameSession.PartySlot.TEAMMATE, 100)
	dm.advance_turn()
	_check(not player.is_held_by(&"encounter_approach"), "nothing on the turn it arrives")
	dm.advance_turn()
	_check(player.is_held_by(&"encounter_approach"), "then it comes at the duo, as a rival does")
	while player.is_held_by(&"encounter_approach"):
		await get_tree().process_frame
	_check(GameSession.get_den(GameSession.PartySlot.MAIN) == 100, "it takes no toll")
	var ui = TransitionManager._encounter
	_check(ui != null, "the encounter opens")
	if ui == null:
		scene.queue_free()
		return
	var m: EncounterManager = ui._manager
	var rival: EncounterIndividual = m.all_rivals[0]
	_check(
		m.all_rivals.size() == 1 and rival.is_coal_vetch_agent and m.coal_vetch_present,
		"...with the agent as the one rival, the Coal Vetch's"
	)
	_check(
		rival.species_id() == agent.species_id and rival.max_den == den,
		"...the variety and the DEN it had on the map"
	)
	_check(
		is_equal_approx(
			m.talker_chance(rival) / _balance.coal_vetch_talk_factor, rival.species.talker_chance
		),
		"...talking half as much"
	)
	_check(
		not EncounterVetch.may_appear_on_ability(m, m.all_players[0]),
		"...and no other can be called"
	)
	var report := m.rival_report()
	_check(report.size() == 1, "it is in the report to the map (%d)" % report.size())
	report[0].den = 17
	ui.finished.emit(&"fled", report)
	await get_tree().process_frame
	_check(
		(
			is_instance_valid(agent)
			and agent.den == 17
			and (agent.is_resting() or agent.is_withdrawing())
		),
		"the duo fled: it stays, with what it was left, and pauses like a rival group"
	)

	# The second one, devitalised.
	_check(is_instance_valid(second), "the other agent was not part of it")
	dm.request_encounter(second, false)
	while player.is_held_by(&"encounter_approach"):
		await get_tree().process_frame
	ui = TransitionManager._encounter
	report = ui._manager.rival_report()
	report[0].outcome = &"dissolved"
	report[0].den = 0
	ui.finished.emit(&"victory", report)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(dm.agents() == [agent], "a devitalised agent is gone from the map")
	scene.queue_free()
	await get_tree().process_frame


func _check_bribes(dm: DungeonManager) -> void:
	print("[the corruptible agent]")
	var v := CoalVetch.new(
		_config([_arrival(Vector3i(0, 0, 0), 10), _arrival(Vector3i(7, 0, 12), 20)], true), dm
	)
	var mech = v.populate()
	_check(mech != null and dm.mechanisms_at(Vector3i(3, 0, 2)).has(mech), "it stands on its tile")
	_check(mech.blocks_walk(), "...an obstacle")
	_check(
		CoalVetch.new(_config([_arrival(Vector3i(0, 0, 0), 10)]), dm).populate() == null,
		"a dungeon without one places none"
	)
	var messages: Array = []
	dm.message_posted.connect(func(t): messages.append(t))

	GameSession.inventory.clear()
	_check(v.price() == 1, "the first price is the base")
	_check(
		not mech.bribe() and v.bribes == 0 and v.next_due() == 10,
		"with nothing to pay with, nothing happens"
	)
	_check(messages.back() == mech.tr("UI_VETCH_BRIBE_POOR") % 1, "...and it says what it wants")
	_check(mech.on_adjacent_actions(null, Vector3i.ZERO).size() == 1, "the bribe is on offer")

	GameSession.add_object(&"notice", 3)
	GameSession.add_object(&"rune_stone", 2)
	_check(not v.pay({&"notice": 5}), "an explicit payment of the wrong size is refused")
	_check(not v.pay({&"smoke_bomb": 1}), "...and so is one of objects not held")
	_check(v.bribes == 0 and GameSession.object_count(&"notice") == 3, "...changing nothing")
	_check(mech.bribe(), "paid")
	_check(GameSession.object_count(&"notice") == 2, "...from the biggest stack")
	_check(v.next_due() == 30, "...every pending arrival is delayed by 20 turns")
	_check(v.price() == 2, "the price rises")
	_check(mech.bribe(), "paid again")
	_check(v.next_due() == 50 and v.price() == 3, "...delayed again (50), dearer again (3)")
	_check(v.objects_held() == 2 and not v.can_bribe(), "two objects left cannot pay 3")
	GameSession.add_object(&"notice", 1)
	_check(v.can_bribe(), "a third object can")
	var came := v.on_turn(30)
	_check(came.is_empty(), "turn 30 brings nobody: the first arrival was delayed twice")
	came = v.on_turn(50)
	_check(came.size() == 1, "...and turn 50 brings the first")
	came = v.on_turn(60)
	_check(came.size() == 1, "...turn 60 the second, delayed the same")
	_check(
		mech.on_adjacent_actions(null, Vector3i.ZERO).is_empty(),
		"nobody left to delay: no bribe on offer"
	)
	_check(not v.pay(), "...and no payment taken")
	for a in dm.agents():
		a.remove_from_dungeon()
	mech.queue_free()
	GameSession.inventory.clear()
