## One narrow-bridge tile — a log over a drop — and its balance test.
##
## Per the design doc the character ADVANCES ON ITS OWN, and the player corrects in real time
## with lateral moves to stay upright. Every tile of the bridge carries this mechanism: stepping
## onto one engages a balance test that advances ONE tile the way the step went, so a bridge
## works in both directions — along its own axis only. It is never boarded, nor left, from the
## side ([method DungeonManager.is_edge_blocked]). The pure balance logic lives in
## [NarrowBridgeBalance]; the real-time driver — lateral input, camera roll, chaining tile to tile,
## falling — is in `exploration.gd`.
##
## No `class_name`: `extends` by path. References the GameSession autoload, for the PSY score.
extends "res://scripts/exploration/mechanisms/dungeon_mechanism.gd"

const NarrowBridgeBalance := preload("res://scripts/exploration/narrow_bridge_balance.gd")

## The way the plank runs: east-west when true, north-south otherwise. Level design says which
## (`axis=` in a map file); the dev scenarios' bridges all run north-south.
@export var along_x := false

var _balance
var _engaged := false
var _dir := Vector3i(0, 0, 1)


## A bridge is not an obstacle: you can step onto it, which engages the test.
func blocks_walk() -> bool:
	return false


## A plank is a place to fall from: never inside a safe area.
func is_hazard() -> bool:
	return true


func on_enter(who: Node) -> void:
	if _engaged:
		return
	if _dungeon != null and not _dungeon.is_player(who):
		return  # the balance test only concerns the player
	var disarrayed := false
	var aff = who.get("affliction")
	if aff != null:
		disarrayed = aff.has_disarray()
	engage(_way_in(who), disarrayed)


## Whether a step along `delta` may board or leave this plank: only along its axis.
func admits_step(delta: Vector3i) -> bool:
	return delta.z == 0 if along_x else delta.x == 0


## The way the crossing goes: the step that brought `who` here, which may be a sidestep along the
## plank while looking elsewhere; failing that, the way they face; failing that, the axis.
func _way_in(who: Node) -> Vector3i:
	for dir in [who.get("last_step"), who.facing_delta()]:
		if dir is Vector3i and dir != Vector3i.ZERO and admits_step(dir):
			return Vector3i(dir.x, 0, dir.z)
	return Vector3i(1, 0, 0) if along_x else Vector3i(0, 0, 1)


## Engages the balance test to advance ONE tile along `dir`.
func engage(dir: Vector3i, disarrayed: bool) -> void:
	_dir = dir if dir != Vector3i.ZERO else Vector3i(0, 0, 1)
	_balance = NarrowBridgeBalance.new()
	_balance.configure(GameSession.psy_score, 1, disarrayed)  # one tile
	_engaged = true


## Picks up the balance test ALREADY UNDER WAY, from a crossing started on the previous tile,
## rather than starting a fresh one: imbalance and lateral velocity carry across the tile
## boundary. Otherwise the momentum would be wiped every couple of seconds — the opposite of
## inertia.
func adopt_balance(running) -> void:
	if running == null:
		return
	_balance = running
	_balance.restart_tile()


## Advances the test one time step with the lateral input, in [-1, 1]. Returns &"balancing",
## &"fell" or &"complete".
func advance(delta: float, lateral_input: float) -> StringName:
	if not _engaged or _balance == null:
		return &"complete"
	_balance.tick(delta, lateral_input)
	if _balance.is_fallen():
		_engaged = false
		return &"fell"
	if _balance.is_complete():
		_engaged = false
		return &"complete"
	return &"balancing"


func is_engaged() -> bool:
	return _engaged


## Drops the test under way: the crossing ended before this plank was done.
func release() -> void:
	_engaged = false


func direction() -> Vector3i:
	return _dir


## The balance model itself; the driver reads and writes imbalance through it to chain tiles.
func balance():
	return _balance

# No generic marker: the planks are placed by the scenario, or by level design.
