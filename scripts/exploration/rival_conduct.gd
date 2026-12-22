## What a rival group is up to on the map (design doc, "Exploration Behaviour"): its ACTIVITY, until
## it notices the duo, and its REACTION, once it has. Level design sets both; the group's mood can
## override the reaction (`scripts/moods/reactions.gd`).
##
## It only decides: [method next_step] says which way to go, and [method may_touch] whether walking
## into the player would open an encounter. `rival_behavior.gd` holds it and does the walking.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const Reactions := preload("res://scripts/moods/reactions.gd")
const Self := preload("res://scripts/exploration/rival_conduct.gd")

## The reactions that end in contact when they catch up with the duo.
const TOUCHING := [
	GameEnums.RivalReaction.PURSUIT, GameEnums.RivalReaction.GUARD, GameEnums.RivalReaction.APPROACH
]
## Those that never do, noticed or not: the group will not stumble on the duo either.
const SHUNNING := [GameEnums.RivalReaction.FLIGHT, GameEnums.RivalReaction.SHADOWING]
## A quarter turn at a time, for a lookout.
const TURNS := [Vector3i(0, 0, 1), Vector3i(1, 0, 0), Vector3i(0, 0, -1), Vector3i(-1, 0, 0)]

var activity := GameEnums.RivalActivity.WANDERING
## As level design set it. What the group really does is [method reaction_now].
var reaction := GameEnums.RivalReaction.PURSUIT
## The tiles a patrol walks between, in order, as a loop or back and forth.
var patrol: Array[Vector3i] = []
var patrol_loops := true
## Its area: this many tiles around [member home], its starting tile.
var radius := 0
var home := Vector3i.ZERO
## Whether [member home] is known: the group takes its first tile for it.
var settled := false
## A sleeper that has been woken stays awake, and keeps to its area from then on.
var awake := false

var _facing := 0
var _leg := 0
var _leg_step := 1
## Turns the duo has stayed within reach of a group that approached it.
var _lingering := 0


## The settings of `source`, a [DungeonConfig] (its default) or a [RivalGroupData].
static func of(source: Resource) -> Self:
	var out := Self.new()
	if source == null:
		return out
	out.activity = source.activity
	out.reaction = source.reaction
	if source is RivalGroupData:
		out.patrol.assign(source.patrol)
		out.patrol_loops = source.patrol_loops
		out.radius = source.area_radius
	return out


func settle(tile: Vector3i) -> void:
	if not settled:
		home = tile
		settled = true


func is_asleep() -> bool:
	return activity == GameEnums.RivalActivity.SLEEPER and not awake


## What the group does about the duo, given its members' moods. Under a torment veil it neither
## pursues nor comes up to it: it carries on, or follows it at a distance when the duo wears the
## costume of its own species, which would have it come.
func reaction_now(rival) -> GameEnums.RivalReaction:
	var now := Reactions.reaction_of(rival.members.map(func(m): return m.mood), reaction)
	if not (now in TOUCHING and rival.is_held_off()):
		return now
	if rival.takes_duo_for_kin():
		return GameEnums.RivalReaction.SHADOWING
	return GameEnums.RivalReaction.DISREGARD


## Whether walking into the player opens an encounter, `noticed` or not.
func may_touch(rival, noticed: bool) -> bool:
	var now := reaction_now(rival)
	if now in SHUNNING or rival.is_held_off():
		return false
	if noticed and now == GameEnums.RivalReaction.APPROACH:
		return _lingering >= BalanceData.current().rival_approach_rounds
	return true


## Whether a lookout has `tile` in the quarter it is facing. Everyone else looks all around.
func looks_at(from: Vector3i, tile: Vector3i) -> bool:
	if activity != GameEnums.RivalActivity.LOOKOUT or tile == from:
		return true
	var ahead: Vector3i = TURNS[_facing]
	var d := tile - from
	var along := d.x * ahead.x + d.z * ahead.z
	var across := absi(d.x * ahead.z) + absi(d.z * ahead.x)
	return along > 0 and across <= along


## Which way to step this turn, or ZERO to stay. `target` is where the duo is, or was last seen,
## and only counts when `noticed`.
func next_step(rival, noticed: bool, target: Vector3i) -> Vector3i:
	var now := reaction_now(rival)
	if not noticed or now != GameEnums.RivalReaction.APPROACH:
		_lingering = 0
	if not noticed:
		if now == GameEnums.RivalReaction.GUARD and not in_area(rival.tile):
			return rival.dir_to(home)
		return _carry_on(rival)
	match now:
		GameEnums.RivalReaction.PURSUIT:
			return rival._chase_dir(target)
		GameEnums.RivalReaction.APPROACH:
			return _approach(rival, target)
		GameEnums.RivalReaction.GUARD:
			var dir: Vector3i = rival._chase_dir(target)
			var held := in_area(target) and in_area(rival.tile + dir)
			return dir if held else rival.dir_to(home)
		GameEnums.RivalReaction.FLIGHT:
			return _keep_away(rival, target, BalanceData.current().rival_flight_distance)
		GameEnums.RivalReaction.SHADOWING:
			var behind := BalanceData.current().rival_shadow_distance
			if rival.flat_distance(rival.tile, target) > behind:
				return rival.dir_to(target)
			return _keep_away(rival, target, behind)
	return _carry_on(rival)


## Comes near, waits there, then goes up to a duo that has stayed.
func _approach(rival, target: Vector3i) -> Vector3i:
	if rival.flat_distance(rival.tile, target) > BalanceData.current().rival_approach_distance:
		_lingering = 0
		return rival.dir_to(target)
	_lingering += 1
	return rival.dir_to(target) if may_touch(rival, true) else Vector3i.ZERO


func _keep_away(rival, target: Vector3i, distance: int) -> Vector3i:
	if rival.flat_distance(rival.tile, target) < distance:
		return rival.dir_away_from(target)
	return Vector3i.ZERO


func in_area(tile: Vector3i) -> bool:
	var reach := radius if radius > 0 else BalanceData.current().rival_area_radius
	return tile.y == home.y and absi(tile.x - home.x) + absi(tile.z - home.z) <= reach


## One turn of its activity.
func _carry_on(rival) -> Vector3i:
	match activity:
		GameEnums.RivalActivity.SEDENTARY:
			return _stay_around(rival)
		GameEnums.RivalActivity.PATROL:
			if not patrol.is_empty():
				return _walk_the_path(rival)
		GameEnums.RivalActivity.LOOKOUT:
			if rival.tile != home:
				return rival.dir_to(home)
			_facing = (_facing + 1) % TURNS.size()
			return Vector3i.ZERO
		GameEnums.RivalActivity.SLEEPER:
			return _stay_around(rival) if awake else Vector3i.ZERO
	return rival._random_dir()


func _stay_around(rival) -> Vector3i:
	if not in_area(rival.tile):
		return rival.dir_to(home)
	var dir: Vector3i = rival._random_dir()
	return dir if in_area(rival.tile + dir) else Vector3i.ZERO


## Towards the next tile of the path; a tile that cannot be reached is passed over.
func _walk_the_path(rival) -> Vector3i:
	for i in patrol.size():
		var goal := patrol[_leg]
		if rival.tile != goal:
			var dir: Vector3i = rival.dir_to(goal)
			if dir != Vector3i.ZERO:
				return dir
		_next_leg()
	return Vector3i.ZERO


func _next_leg() -> void:
	if patrol.size() < 2:
		return
	if patrol_loops:
		_leg = (_leg + 1) % patrol.size()
		return
	if _leg + _leg_step < 0 or _leg + _leg_step >= patrol.size():
		_leg_step = -_leg_step
	_leg += _leg_step


# --- Kept between visits ---


func pack() -> Dictionary:
	return {
		"activity": activity,
		"reaction": reaction,
		"patrol": patrol.map(func(t): return [t.x, t.y, t.z]),
		"patrol_loops": patrol_loops,
		"radius": radius,
		"home": [home.x, home.y, home.z],
		"awake": awake,
		"leg": _leg,
		"leg_step": _leg_step,
	}


static func unpack(saved: Dictionary) -> Self:
	var out := Self.new()
	out.activity = int(saved.activity) as GameEnums.RivalActivity
	out.reaction = int(saved.reaction) as GameEnums.RivalReaction
	for t in saved.patrol:
		out.patrol.append(Vector3i(int(t[0]), int(t[1]), int(t[2])))
	out.patrol_loops = bool(saved.patrol_loops)
	out.radius = int(saved.radius)
	out.home = Vector3i(int(saved.home[0]), int(saved.home[1]), int(saved.home[2]))
	out.settled = true
	out.awake = bool(saved.awake)
	out._leg = int(saved.leg)
	out._leg_step = int(saved.leg_step)
	return out
