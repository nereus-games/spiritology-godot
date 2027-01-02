## Headless check of what rival groups do on the map (`scripts/exploration/rival_conduct.gd`,
## `scripts/moods/reactions.gd`): the doc's table of moods and reactions, a group's mood, each
## activity, each reaction, what overrides it, what the save keeps, and what the validator refuses.
##
## Run with: Godot --headless --path . res://scenes/dev/behaviours_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const DungeonState := preload("res://scripts/exploration/dungeon_state.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Mood := preload("res://scripts/moods/mood.gd")
const Reactions := preload("res://scripts/moods/reactions.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const RivalConduct := preload("res://scripts/exploration/rival_conduct.gd")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")

## The doc's table, a row per mood: the default, then what it does not go with.
const TABLE := {
	"SHY": ["SHADOWING", "PURSUIT", "GUARD"],
	"SERENE": ["DISREGARD", "PURSUIT"],
	"CURIOUS": ["APPROACH", "FLIGHT"],
	"CAUTIOUS": ["SHADOWING", "PURSUIT"],
	"INDIFFERENT": ["DISREGARD"],
	"CONCERNED": ["APPROACH", "FLIGHT"],
	"FEARFUL": ["FLIGHT", "PURSUIT", "APPROACH", "GUARD", "SHADOWING"],
	"WARY": ["GUARD", "APPROACH"],
	"HOSTILE": ["PURSUIT", "APPROACH", "FLIGHT"],
}

## Out of everyone's sight in the open field below.
const FAR := Vector3i(40, 0, 0)

var _field: Node
var _dm
var _encounters := 0


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_check_table()
	_check_group_mood()
	_check_faults()
	await _set_up_field()
	await _check_activities()
	await _check_lookout()
	await _check_sleeper()
	await _check_shadowing()
	await _check_approach()
	await _check_flight()
	await _check_guard()
	await _check_disregard()
	await _check_overrides()
	await _check_saved()
	await _check_scenario()
	_finish()


func _check_table() -> void:
	print("[the doc's table]")
	for mood in TABLE:
		var row: Array = TABLE[mood]
		var adjective: int = Mood.Adjective[mood]
		_check(
			Reactions.DEFAULTS[adjective] == GameEnums.RivalReaction[row[0]],
			"%s: %s" % [mood, row[0]]
		)
		for name in GameEnums.RivalReaction:
			var ok := Reactions.compatible(adjective, GameEnums.RivalReaction[name])
			if ok == row.slice(1).has(name):
				_check(false, "%s with %s" % [mood, name])


func _check_group_mood() -> void:
	print("[a group's mood]")
	var m := Reactions.group_mood([Mood.new(4, -3), Mood.new(1, 0)])
	_check([m.listening, m.drive] == [2, -1], "the average of its members, rounded toward 0")
	m = Reactions.group_mood([Mood.new(4, -4), Mood.aggressive(), Mood.new(4, -4)])
	_check(m.adjective() == Mood.Adjective.HOSTILE, "an aggressive member carries it along")
	var afraid := Mood.new(1, -3)
	afraid.afraid = true
	_check(
		(
			Reactions.reaction_of([Mood.aggressive(), afraid], GameEnums.RivalReaction.PURSUIT)
			== GameEnums.RivalReaction.FLIGHT
		),
		"one member that shuns the duo's looks makes the whole group flee"
	)
	_check(
		(
			Reactions.reaction_of([Mood.new(0, 0)], GameEnums.RivalReaction.GUARD)
			== GameEnums.RivalReaction.GUARD
		),
		"a mood that goes with its reaction keeps it"
	)
	_check(
		(
			Reactions.reaction_of([Mood.new(2, 0)], GameEnums.RivalReaction.PURSUIT)
			== GameEnums.RivalReaction.DISREGARD
		),
		"...one that does not falls back on the mood's own"
	)


func _check_faults() -> void:
	print("[what the validator refuses]")
	var member := RivalMemberData.new()
	member.species_id = &"razel"
	var group := RivalGroupData.new()
	group.members = [member]
	group.imposes_mood = true
	group.mood_listening = 3
	group.reaction = GameEnums.RivalReaction.PURSUIT
	var config := DungeonConfig.new()
	config.fixed_groups = [group]
	_check(Reactions.faults(config).is_empty(), "a group with no behaviour of its own is fine")
	group.sets_behaviour = true
	var faults := Reactions.faults(config)
	_check(faults == [["MOOD_REACTION", Vector3i.ZERO, ["serene", "pursuit"]]], "serene, pursuit")
	group.reaction = GameEnums.RivalReaction.APPROACH
	_check(Reactions.faults(config).is_empty(), "serene, approach: fine")
	member.aggressive = true
	_check(Reactions.faults(config)[0][2] == ["hostile", "approach"], "aggressive, approach")
	group.reaction = GameEnums.RivalReaction.PURSUIT
	group.activity = GameEnums.RivalActivity.PATROL
	_check(Reactions.faults(config)[0][0] == "PATROL_NO_PATH", "a patrol with no path")
	group.patrol = [Vector3i(0, 0, 0), Vector3i(1, 0, 0)]
	_check(Reactions.faults(config).is_empty(), "...and with one")
	config.activity = GameEnums.RivalActivity.PATROL
	_check(Reactions.faults(config)[0][0] == "PATROL_NO_PATH", "a generated group cannot patrol")


# --------------------------------------------------------------------------
# The field: an open floor of 21 x 21, x and z from 0 to 20
# --------------------------------------------------------------------------


func _set_up_field() -> void:
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	_field = scene
	_dm = scene.get_node("DungeonManager")
	for x in 21:
		for z in 21:
			_dm.layout.add_floor(Vector3i(x, 0, z))
	for link in _dm.encounter_requested.get_connections():
		_dm.encounter_requested.disconnect(link.callable)
	_dm.encounter_requested.connect(func(_r, _by) -> void: _encounters += 1)


func _group(at: Vector3i, activity: int, reaction: int, mood := Mood.new()) -> Node:
	for r in _dm.rivals():
		r.remove_from_dungeon()
	await get_tree().process_frame
	_encounters = 0
	var group = RIVAL_SCENE.instantiate()
	var member := RivalMember.new(&"razel", 50, 40)
	member.mood = mood
	group.members = [member]
	group.conduct.activity = activity
	group.conduct.reaction = reaction
	group.move_duration = 0.001
	group.position = _dm.tile_to_world(at)
	_dm.add_child(group)
	return group


func _turns(group, player: Vector3i, count: int) -> Array:
	var tiles: Array = []
	for i in count:
		await group.take_turn(player)
		tiles.append(group.tile)
	return tiles


func _away(a: Vector3i, b: Vector3i) -> int:
	return absi(a.x - b.x) + absi(a.z - b.z)


func _check_activities() -> void:
	print("[activities]")
	var home := Vector3i(10, 0, 10)
	var g = await _group(home, GameEnums.RivalActivity.SEDENTARY, GameEnums.RivalReaction.DISREGARD)
	var tiles := await _turns(g, FAR, 120)
	var reach := 0
	for t in tiles:
		reach = maxi(reach, _away(t, home))
	_check(reach > 0 and reach <= 3, "sedentary: it keeps within its area (%d)" % reach)
	_dm.move_occupant(g.tile, Vector3i(17, 0, 10), g)
	g.teleport_to(Vector3i(17, 0, 10))
	await _turns(g, FAR, 6)
	_check(_away(g.tile, home) <= 3, "...and comes back to it")

	var path: Array[Vector3i] = [Vector3i(10, 0, 10), Vector3i(12, 0, 10), Vector3i(12, 0, 12)]
	g = await _group(home, GameEnums.RivalActivity.PATROL, GameEnums.RivalReaction.DISREGARD)
	g.conduct.patrol = path
	tiles = await _turns(g, FAR, 16)
	_check(tiles[3] == path[2] and tiles[7] == path[0], "patrol: a loop of 8 steps")
	_check(tiles.slice(0, 8) == tiles.slice(8), "...the same every time")
	g = await _group(home, GameEnums.RivalActivity.PATROL, GameEnums.RivalReaction.DISREGARD)
	g.conduct.patrol = path
	g.conduct.patrol_loops = false
	tiles = await _turns(g, FAR, 8)
	_check(tiles[3] == path[2] and tiles[5] == path[1], "...or back the way it came")
	_dm.layout.remove_floor(Vector3i(12, 0, 10))
	g = await _group(home, GameEnums.RivalActivity.PATROL, GameEnums.RivalReaction.DISREGARD)
	g.conduct.patrol = path
	tiles = await _turns(g, FAR, 5)
	_check(tiles[3] == path[2], "a tile it cannot reach is passed over")
	_dm.layout.add_floor(Vector3i(12, 0, 10))


func _check_lookout() -> void:
	print("[a lookout]")
	var at := Vector3i(10, 0, 10)
	var g = await _group(at, GameEnums.RivalActivity.LOOKOUT, GameEnums.RivalReaction.PURSUIT)
	_check(g._can_see(at + Vector3i(0, 0, 3)), "it sees ahead")
	_check(not g._can_see(at + Vector3i(0, 0, -3)), "...not behind")
	var tiles := await _turns(g, FAR, 2)
	_check(tiles == [at, at], "it stands still")
	_check(g._can_see(at + Vector3i(0, 0, -3)), "...and turns")
	await _turns(g, at + Vector3i(0, 0, -3), 1)
	_check(g.tile == at + Vector3i(0, 0, -1), "once it has seen the duo it reacts")
	_check(g._can_see(g.tile + Vector3i(0, 0, 3)), "...and no longer loses it by turning")
	await _turns(g, FAR, 10)
	_check(g.tile == at, "then goes back to its post")


func _check_sleeper() -> void:
	print("[a sleeper]")
	var at := Vector3i(10, 0, 10)
	var g = await _group(at, GameEnums.RivalActivity.SLEEPER, GameEnums.RivalReaction.PURSUIT)
	var tiles := await _turns(g, at + Vector3i(3, 0, 0), 4)
	_check(tiles.count(at) == 4, "it sleeps with the duo three tiles off")
	await _turns(g, at + Vector3i(2, 0, 0), 1)
	_check(g.tile == at + Vector3i(1, 0, 0), "two tiles off, it wakes and gives chase")
	g = await _group(at, GameEnums.RivalActivity.SLEEPER, GameEnums.RivalReaction.PURSUIT)
	_dm.make_noise(at + Vector3i(7, 0, 0))
	_check(g.conduct.is_asleep(), "a noise seven tiles off does not wake it")
	_dm.make_noise(at + Vector3i(6, 0, 0))
	_check(not g.conduct.is_asleep(), "...six tiles off, it does")


func _check_shadowing() -> void:
	print("[shadowing]")
	var g = await _group(
		Vector3i(5, 0, 10), GameEnums.RivalActivity.LOOKOUT, GameEnums.RivalReaction.SHADOWING
	)
	g.conduct._facing = 1
	await _turns(g, Vector3i(10, 0, 10), 4)
	_check(g.tile == Vector3i(7, 0, 10), "it comes within three tiles, no nearer (%s)" % g.tile)
	await _turns(g, Vector3i(8, 0, 10), 3)
	_check(_away(g.tile, Vector3i(8, 0, 10)) == 3, "...and draws back when the duo comes to it")
	# Disarray throws it about at random, the duo right beside it at every turn. The pursuer does
	# not see the duo: it would mean to walk into it, and a deflected move is never the one meant.
	for reaction in [GameEnums.RivalReaction.SHADOWING, GameEnums.RivalReaction.PURSUIT]:
		g = await _group(Vector3i(10, 0, 10), GameEnums.RivalActivity.WANDERING, reaction)
		g.affliction.add_disarray(200)
		if reaction == GameEnums.RivalReaction.PURSUIT:
			g.vision_range = 0
		for i in 60:
			await g.take_turn(g.tile + Vector3i(1, 0, 0))
		var none: bool = reaction == GameEnums.RivalReaction.SHADOWING
		_check(
			(_encounters == 0) == none, "thrown about beside the duo: %d encounters" % _encounters
		)


func _check_approach() -> void:
	print("[approach]")
	var duo := Vector3i(10, 0, 10)
	var g = await _group(
		Vector3i(5, 0, 10), GameEnums.RivalActivity.SEDENTARY, GameEnums.RivalReaction.APPROACH
	)
	var tiles := await _turns(g, duo, 4)
	_check(tiles[2] == Vector3i(8, 0, 10), "it comes within two tiles")
	_check(tiles[3] == tiles[2] and _encounters == 0, "...and waits there")
	tiles = await _turns(g, duo, 1)
	_check(tiles[0] == Vector3i(9, 0, 10), "the duo stayed two rounds: it comes up to it")
	await _turns(g, duo, 1)
	_check(_encounters == 1, "...into contact")
	g = await _group(
		Vector3i(8, 0, 10), GameEnums.RivalActivity.SEDENTARY, GameEnums.RivalReaction.APPROACH
	)
	await _turns(g, duo, 1)
	await _turns(g, duo + Vector3i(1, 0, 0), 1)
	tiles = await _turns(g, duo + Vector3i(1, 0, 0), 1)
	_check(tiles[0] == Vector3i(9, 0, 10), "a duo that moves off makes it wait again")


func _check_flight() -> void:
	print("[flight]")
	var g = await _group(
		Vector3i(10, 0, 10), GameEnums.RivalActivity.SEDENTARY, GameEnums.RivalReaction.FLIGHT
	)
	var tiles := await _turns(g, Vector3i(9, 0, 10), 6)
	_check(_away(tiles[-1], Vector3i(9, 0, 10)) == 5, "it keeps five tiles away (%s)" % [tiles])


func _check_guard() -> void:
	print("[guard]")
	var home := Vector3i(10, 0, 10)
	var g = await _group(home, GameEnums.RivalActivity.LOOKOUT, GameEnums.RivalReaction.GUARD)
	var tiles := await _turns(g, home + Vector3i(0, 0, 3), 3)
	_check(_encounters == 1 and tiles[1] == home + Vector3i(0, 0, 2), "it pursues in its area")
	tiles = await _turns(g, home + Vector3i(0, 0, 4), 3)
	_check(tiles[-1] == home, "...and goes back once the duo has left it (%s)" % [tiles])


func _check_disregard() -> void:
	print("[disregard]")
	var g = await _group(
		Vector3i(10, 0, 10), GameEnums.RivalActivity.PATROL, GameEnums.RivalReaction.DISREGARD
	)
	g.conduct.patrol = [Vector3i(10, 0, 10), Vector3i(14, 0, 10)] as Array[Vector3i]
	var tiles := await _turns(g, Vector3i(10, 0, 11), 4)
	_check(tiles[-1] == Vector3i(14, 0, 10), "it walks its patrol under the duo's nose")
	_check(not g.is_chasing(), "...which is no chase")


func _check_overrides() -> void:
	print("[what the mood overrides]")
	var g = await _group(
		Vector3i(10, 0, 10), GameEnums.RivalActivity.SEDENTARY, GameEnums.RivalReaction.PURSUIT
	)
	_check(
		g.conduct.reaction_now(g) == GameEnums.RivalReaction.PURSUIT,
		"indifferent: as level design set it"
	)
	g.members[0].mood.shift(Vector2i(-3, -3))
	_check(
		g.conduct.reaction_now(g) == GameEnums.RivalReaction.FLIGHT,
		"turned fearful: it flees instead"
	)
	g.members[0].mood.shift(Vector2i(0, 4))
	_check(
		g.conduct.reaction_now(g) == GameEnums.RivalReaction.PURSUIT,
		"its mood back, so is its reaction"
	)


func _check_saved() -> void:
	print("[kept between visits]")
	var g = await _group(
		Vector3i(10, 0, 10),
		GameEnums.RivalActivity.PATROL,
		GameEnums.RivalReaction.GUARD,
		Mood.new(-2, 1)
	)
	g.conduct.patrol = [Vector3i(10, 0, 10), Vector3i(12, 0, 10)] as Array[Vector3i]
	g.conduct.radius = 6
	await _turns(g, FAR, 3)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(DungeonState._pack_group(g)))
	var before: Dictionary = g.conduct.pack()
	g.remove_from_dungeon()
	await get_tree().process_frame
	DungeonState._restore_group(_dm, saved, FAR)
	await get_tree().process_frame
	var back = _dm.rivals()[0]
	_check(back.conduct.pack() == before, "its behaviour, its path and its home come back")
	_check(back.members[0].mood.listening == -2, "...and its mood")


func _check_scenario() -> void:
	print("[the test scenario]")
	_field.free()  # its rivals would register with the first dungeon in the tree
	ScenarioCatalog.selected_id = &"behaviours"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var seen := {}
	for g in scene.get_node("DungeonManager").rivals():
		seen[g.conduct.reaction_now(g)] = true
	_check(seen.size() == 6, "one group for each of the six reactions (%d)" % seen.size())
