## Headless check of fleeing, by PSY. Above the first rung the group stays, never gives the duo
## up, and the duo lands only 2 to 3 walkable steps off, turned to face the group. At or under it
## the duo lands 3 to 5 steps off, and the group gives it up half the time: it walks away for a
## while, then goes back to its ways. Whatever the PSY, never on a trap nor on a rival. Above the
## first rung, every rival's Talker chance is 10 % lower.
##
## Run with: Godot --headless --path . res://scenes/dev/psy_flee_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const Chest := preload("res://scripts/exploration/mechanisms/chest.gd")
const Placer := preload("res://scripts/exploration/mechanism_placer.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const Mood := preload("res://scripts/moods/mood.gd")

## The "movement" scenario: an open 7 x 9 room with pillars, entered at (3, 0, 0).
const START := Vector3i(3, 0, 0)
const NEXT_TO_START := Vector3i(3, 0, 1)

## Runs of a flight: the landing tile is drawn at random, so one run proves little.
const FLIGHTS := 20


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
	await _check_flight()
	await _check_landing_tile()
	await _check_withdrawal()
	await _check_talk_malus()
	_finish()


## A group that would chase the duo if it were not for what is checked: neutral, since a species'
## own default mood may rule a pursuit out.
func _spawn_group(dm, tile: Vector3i) -> Node:
	var group = RIVAL_SCENE.instantiate()
	group.members.append(RivalMember.new(&"ravbak", 60, 40))
	group.members[0].mood = Mood.new()
	group.position = dm.tile_to_world(tile)
	dm.add_child(group)
	await get_tree().process_frame
	return group


## One flight at the given PSY score; returns the group that was fled from.
func _flee(scene, player, dm, psy: int) -> Node:
	GameSession.psy_score = psy
	player.teleport_to(START)
	var g = await _spawn_group(dm, NEXT_TO_START)
	scene._pending_rival = g
	scene._on_encounter_finished(&"fled", [{"den": 33, "eth": 20, "outcome": &"stayed"}])
	await get_tree().process_frame
	return g


func _has_trap(dm, tile: Vector3i) -> bool:
	for m in dm.mechanisms_at(tile):
		if m is Trap:
			return true
	return false


func _check_flight() -> void:
	print("[fleeing, by PSY]")
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	var balance := BalanceData.current()
	var off_range: Array = []
	var not_free: Array = []
	var not_facing: Array = []
	var group_issues: Array = []
	for i in FLIGHTS:
		var g = await _flee(scene, player, dm, balance.psy_rung_1 + 1)
		var reach := balance.psy_flee_distance_max
		var steps: Dictionary = dm.tile_search.walking_distances(START, reach)
		var walked: int = steps.get(player.tile, -1)
		if walked < balance.psy_flee_distance_min or walked > reach:
			off_range.append("%s (%d steps)" % [player.tile, walked])
		if dm.occupant_at(player.tile) != null or _has_trap(dm, player.tile):
			not_free.append(str(player.tile))
		# The heading must point along the larger gap to the group.
		var gap: Vector3i = g.tile - player.tile
		var want := Vector3i(0, 0, signi(gap.z))
		if absi(gap.x) > absi(gap.z):
			want = Vector3i(signi(gap.x), 0, 0)
		if player.facing_delta() != want:
			not_facing.append(
				"%s facing %s, wanted %s" % [player.tile, player.facing_delta(), want]
			)
		if not is_instance_valid(g) or g.tile != NEXT_TO_START:
			group_issues.append("the group moved or is gone")
		elif g.is_withdrawing() or not g.is_resting():
			group_issues.append("the group gave the duo up")
		if is_instance_valid(g):
			g.remove_from_dungeon()
		await get_tree().process_frame
	_check(off_range.is_empty(), "above rung 1 the duo lands 2 to 3 steps off %s" % [off_range])
	_check(not_free.is_empty(), "...on a tile with no trap and nobody on it %s" % [not_free])
	_check(not_facing.is_empty(), "...facing the group %s" % [not_facing.slice(0, 3)])
	_check(
		group_issues.is_empty(), "...the group stays put and rests %s" % [group_issues.slice(0, 3)]
	)

	# At the rung itself (strictly above is needed) nothing of this applies.
	var near: Array = []
	var gone := 0
	for i in FLIGHTS:
		var g = await _flee(scene, player, dm, balance.psy_rung_1)
		var steps: Dictionary = dm.tile_search.walking_distances(START, balance.flee_distance_max)
		var walked: int = steps.get(player.tile, -1)
		if walked < balance.flee_distance_min:
			near.append("%s (%d)" % [player.tile, walked])
		if g.is_withdrawing():
			gone += 1
		g.remove_from_dungeon()
		await get_tree().process_frame
	_check(
		near.is_empty(), "at PSY %d the flight is the usual 3 to 5 %s" % [balance.psy_rung_1, near]
	)
	_check(
		gone > 0 and gone < FLIGHTS,
		"...and the group gives the duo up some of the time (%d/%d)" % [gone, FLIGHTS]
	)
	GameSession.psy_score = 0
	scene.queue_free()
	await get_tree().process_frame


## Traps on every tile in range but one, which has a chest on it: that one is not as quiet as could
## be wished, and is the only one to land on. Then on that one too: the duo stops short of them.
func _check_landing_tile() -> void:
	print("[never onto a trap, nor onto a rival]")
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	var balance := BalanceData.current()
	var steps: Dictionary = dm.tile_search.walking_distances(START, balance.flee_distance_max)
	var reach: Array = steps.keys().filter(func(t): return steps[t] >= balance.flee_distance_min)
	var with_chest: Vector3i = reach[0]
	for tile in reach:
		if tile != with_chest:
			Placer.place(dm, Trap, tile)
	Placer.place(dm, Chest, with_chest)
	_check(reach.size() > 5, "%d tiles in range, all trapped but one" % reach.size())
	var landed := {}
	for i in FLIGHTS:
		landed[scene.flight_destination(START)] = true
	_check(landed.keys() == [with_chest], "the duo lands on that one (%s)" % [landed.keys()])
	GameSession.psy_score = balance.psy_rung_1
	player.teleport_to(START)
	scene._run_away(null)
	_check(player.tile == with_chest, "...when it flees at low PSY (%s)" % player.tile)
	GameSession.psy_score = 0
	var rival = await _spawn_group(dm, with_chest)
	landed.clear()
	for i in FLIGHTS:
		landed[scene.flight_destination(START)] = true
	_check(
		landed.keys().all(func(t): return steps[t] == balance.flee_distance_min - 1),
		"with a rival on it, as far as it can short of the traps (%s)" % [landed.keys()]
	)
	rival.remove_from_dungeon()
	scene.queue_free()
	await get_tree().process_frame


## A withdrawing group walks away from the player, starts no encounter, then goes back to its ways.
func _check_withdrawal() -> void:
	print("[a group that gives the duo up]")
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	player.teleport_to(START)
	var g = await _spawn_group(dm, NEXT_TO_START + Vector3i(0, 0, 1))
	var requested := []
	dm.encounter_requested.connect(func(_r, _by): requested.append(true))
	var turns := 3
	g.withdraw(turns)
	var gap := func() -> int: return absi(g.tile.x - START.x) + absi(g.tile.z - START.z)
	var before: int = gap.call()
	var closer := false
	for t in turns:
		var was: int = gap.call()
		await g.take_turn(START)
		await get_tree().process_frame
		if gap.call() < was:
			closer = true
	_check(gap.call() > before, "it walks away from the player (%d -> %d)" % [before, gap.call()])
	_check(not closer, "...never closer")
	_check(requested.is_empty(), "...and starts no encounter")
	_check(not g.is_withdrawing(), "after %d turns it is done" % turns)
	g.remove_from_dungeon()
	scene.queue_free()
	await get_tree().process_frame


## One Talk from a player at a rival with the given Talker chance.
func _talk(chance: float, seed: int) -> bool:
	var p := EncounterManager.make_individual(&"kalilk", true)
	var r := EncounterManager.make_individual(&"ravbak", false)
	r.species = r.species.duplicate()
	r.species.talker_chance = chance
	var m := EncounterManager.new()
	m.setup([p], [r], seed)
	m.psy_score = GameSession.psy_score  # as the encounter screen hands it over
	m.timeline.order = [p, r]
	for f in [p, r]:
		m.set_agent(f, Player.new())
	(m.agent_for(p) as Player).queued = [EncounterAction.of_kind(EncounterAction.Kind.TALK, [r])]
	await m.run(1)
	var effective := m.last_talk_effective
	m.free()
	return effective


func _check_talk_malus() -> void:
	print("[the Talker chance]")
	var balance := BalanceData.current()
	var own := balance.psy_talker_malus
	balance.psy_talker_malus = 1.0
	GameSession.psy_score = balance.psy_rung_1
	var calm: bool = await _talk(1.0, 20261022)
	GameSession.psy_score = balance.psy_rung_1 + 1
	var shaken: bool = await _talk(1.0, 20261022)
	_check(calm, "at the rung, a sure Talk works")
	_check(not shaken, "...above it, with the whole chance taken off any rival, it fails")
	balance.psy_talker_malus = own

	# 10 % less is relative: from a 50 % chance, 45 %.
	var seen := 0
	var trials := 400
	for i in trials:
		var ok: bool = await _talk(0.5, 1000 + i)
		if ok:
			seen += 1
	var rate := float(seen) / float(trials)
	GameSession.psy_score = 0
	_check(
		rate > 0.37 and rate < 0.53,
		"a 50 %% Talk with a 10 %% malus works about 45 %% (%.2f)" % rate
	)
