## Player movement on the dungeon grid: 3D, first person.
##
## Orthogonal tile-by-tile movement relative to facing, with smoothed transitions and 90-degree
## turns. Asks the [DungeonManager] (the "dungeon" group) about walkability and occupancy, and
## starts an encounter on entering a rival's tile. A successful step advances the turn, through
## [method DungeonManager.advance_turn].
class_name PlayerController
extends Node3D

const AfflictionState := preload("res://scripts/exploration/mechanisms/affliction_state.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")

@export var move_duration := 0.18
## How fast the body catches up to the target angle, in degrees per second. High values keep
## free look glued to the mouse while 90-degree turns stay smooth. Ported from the prototype.
@export var yaw_follow_speed := 720.0

## The facing was set from outside ([method face_tile]), to `deg` degrees. [PlayerInputHandler]
## keeps its own copy of the heading and takes this one over.
signal facing_set(deg: float)

var tile: Vector3i
var _dungeon: DungeonManager
var _busy := false
## The target VISUAL yaw in degrees — the rigid base plus free look. The body catches up to
## it.
var _target_yaw_deg := 0.0
## The MOVEMENT yaw in degrees, always a multiple of 90. Decoupled from the visual one, which
## is what guarantees orthogonal steps: never a diagonal, even while looking at 45 degrees. A
## facing only counts for movement once the 90-degree turn has completed.
var _move_yaw_deg := 0.0

## Movement lock: while any system holds the player still — a bridge crossing, a die roll, an
## elevator ride, a watch, a fall — move and turn input is ignored, and so is the action menu.
## One lock per holder, so that whichever finishes first does not free the player for the others.
var input_locked: bool:
	get:
		return not _input_locks.is_empty()

var _input_locks: Dictionary = {}

## Lingering effects on the player (poison, disarray). Read by the traps through the
## `affliction` property, by duck typing.
var affliction := AfflictionState.new()

## Invisibility (fog mantel): how many more tiles the rivals cannot see the player for. Cleared
## by an encounter OR by springing a trap.
var invisible_moves := 0
## Not-chased (torment veil, a costume): how many more tiles the rivals will not give chase
## for. Cleared by an encounter, but NOT by a trap.
var unpursued_moves := 0
## The species the player looks like, when wearing a costume.
var disguise_species := &""


func _ready() -> void:
	_dungeon = get_tree().get_first_node_in_group("dungeon") as DungeonManager
	if _dungeon == null:
		push_error("[PlayerController] no DungeonManager in the 'dungeon' group.")
		return
	tile = _dungeon.world_to_tile(global_position)
	global_position = _dungeon.tile_to_world(tile)
	_dungeon.register_player(self)
	add_to_group("player")  # how the HUD finds us, for the contextual actions

	# Yaw is driven by PlayerInputHandler — a rigid base plus mouse free look, as in the
	# prototype — and the body continuously catches up to the target angle in _process.
	_target_yaw_deg = rad_to_deg(rotation.y)


## Holds the player still on behalf of `holder` until [method unlock_input] with the same name.
func lock_input(holder: StringName) -> void:
	_input_locks[holder] = true


func unlock_input(holder: StringName) -> void:
	_input_locks.erase(holder)


## Whether no move or turn is under way, and so a new action is allowed.
func is_at_rest() -> bool:
	return not _busy


## The direction currently faced, as a tile delta (x, 0, z), for querying the contextual actions
## of the tile being looked at. Based on the cardinal MOVEMENT facing rather than on free look:
## you interact with the tile squarely in front of you.
func facing_delta() -> Vector3i:
	var world := Basis(Vector3.UP, deg_to_rad(_move_yaw_deg)) * Vector3.FORWARD
	return Vector3i(roundi(world.x), 0, roundi(world.z))


func _process(delta: float) -> void:
	# The body continuously catches up to the target angle — free look plus 90-degree turns — by
	# the shortest way round.
	var target := deg_to_rad(_target_yaw_deg)
	var step := deg_to_rad(yaw_follow_speed) * delta
	rotation.y += clampf(angle_difference(rotation.y, target), -step, step)


## Sets the target VISUAL yaw in degrees. Written by [PlayerInputHandler].
func set_yaw_target(deg: float) -> void:
	_target_yaw_deg = deg


## Sets the MOVEMENT yaw in degrees, a multiple of 90. Written by [PlayerInputHandler] once a
## 90-degree turn has completed.
func set_move_yaw(deg: float) -> void:
	_move_yaw_deg = deg


## The current target yaw in degrees. Read by [PlayerInputHandler] to initialise itself.
func current_yaw_deg() -> float:
	return _target_yaw_deg


## Turns the player at once — body, visual target and movement facing — when placing them.
func set_start_yaw(rad: float) -> void:
	rotation.y = rad
	_target_yaw_deg = rad_to_deg(rad)
	_move_yaw_deg = rad_to_deg(rad)


## Turns the player, at once, to face the neighbouring-or-not tile `target`: the cardinal direction
## of the larger gap, by the shortest way round. Free look is reset and the movement facing
## follows, so that the player starts from a clean heading and can reorient from there. Nothing
## happens when `target` is the player's own tile.
func face_tile(target: Vector3i) -> void:
	var gap := target - tile
	if gap.x == 0 and gap.z == 0:
		return
	var dir := Vector2i(signi(gap.x), 0) if absi(gap.x) > absi(gap.z) else Vector2i(0, signi(gap.z))
	# Facing -Z is yaw 0, and a yaw of `a` points at (-sin a, -cos a).
	var wanted := rad_to_deg(atan2(-float(dir.x), -float(dir.y)))
	var base := roundf(_target_yaw_deg / 90.0) * 90.0
	var deg := base + wrapf(wanted - base + 180.0, 0.0, 360.0) - 180.0
	set_start_yaw(deg_to_rad(deg))
	facing_set.emit(deg)


## A turn has just completed, from the keyboard or from free look drifting past
## [member PlayerInputHandler.commit_angle]. It advances the turn, like a step.
func rotated_90() -> void:
	if _dungeon != null:
		_dungeon.advance_turn()


## Attempts a step in a LOCAL direction (Vector3.FORWARD/BACK/LEFT/RIGHT).
func try_move(local_dir: Vector3) -> void:
	if _busy or _dungeon == null or input_locked:
		return
	# Disarray: a share of moves is deflected into a DIFFERENT translation, per the design doc.
	# A step that comes to nothing (a wall, a closed edge) is no move, and gives it back.
	var spends_disarray := affliction.has_disarray()
	var deflected := affliction.consume_move()
	if deflected:
		local_dir = _random_translation_except(local_dir)
	# Direction taken from the cardinal MOVEMENT facing, which guarantees an orthogonal step and
	# never a diagonal, even while looking at 45 degrees.
	var world := Basis(Vector3.UP, deg_to_rad(_move_yaw_deg)) * local_dir
	var delta := Vector3i(roundi(world.x), 0, roundi(world.z))
	if delta == Vector3i.ZERO:
		return
	var target := tile + delta

	# A teleport gate: going through it while it is open sends the duo to its arrival tile. Open
	# or closed, it never lets you walk across to the other side.
	var gate := Gateway.teleport_gate_between(_dungeon, tile, target)
	if gate != null:
		if gate.admits_from(tile):
			await _go_through_gate(gate, target)
		else:
			_no_move(spends_disarray, deflected)
		return

	# A closed gateway on the edge being crossed: nothing gets through — no stairs, no fall, no
	# encounter.
	if _dungeon.is_edge_blocked(tile, target):
		_no_move(spends_disarray, deflected)
		return

	# Stairs ahead, as in the prototype: you are carried two tiles further plus a floor change.
	# They can ONLY be taken along their own axis (`face_dir`); side-on they block like a wall.
	var stairs := _stairs_at(target)
	if stairs != null:
		if delta == stairs.face_dir:
			var dest: Vector3i = stairs.stairs_destination(tile, delta)
			if _dungeon.is_floor(dest):
				await climb_to(dest)
				return
		_no_move(spends_disarray, deflected)  # wrong direction: blocked
		return

	if _dungeon.is_blocked_by_mechanism(target):
		_no_move(spends_disarray, deflected)  # an impassable mechanism, such as a closed gateway
		return
	if _dungeon.layout.is_open_water(target):
		# Water on this very level: nobody walks into it on purpose, so a chosen step is blocked
		# like a wall, whatever lies further down. Only a DEFLECTED step — disarray — goes in, and
		# it is a fall of height 0.
		if deflected:
			await fall_to(target, 0, true)
		else:
			_no_move(spends_disarray, deflected)
		return
	if not _dungeon.is_floor(target):
		# No floor here: a fall if there is floor further down (the lip of a drop), a wall if
		# not.
		var landing := _dungeon.layout.fall_landing(target)
		if landing == target:
			# Nothing below means a wall — unless level design left an outright hole, in which
			# case the fall is bottomless, and fatal.
			if _dungeon.layout.is_bottomless(target):
				await fall_forever(target)
			else:
				_no_move(spends_disarray, deflected)
			return
		await fall_to(landing, target.y - landing.y, _dungeon.layout.drops_into_water(target))
		return
	var occ := _dungeon.occupant_at(target)
	if occ != null:
		_dungeon.request_encounter(occ, false)  # an encounter, with no move
		return

	tile = target
	_busy = true
	var tween := create_tween()
	tween.tween_property(self, "global_position", _dungeon.tile_to_world(target), move_duration)
	await tween.finished
	_busy = false
	# A step eats into the stealth states: invisibility and not-chased.
	tick_hidden_on_move()
	# The reached tile's mechanisms first, such as traps, then the turn advances.
	_dungeon.notify_entered(tile, self)
	_dungeon.advance_turn()


## Goes through an open teleport gate: a step INTO it, towards `toward`, then the arrival —
## the tile's mechanisms and the turn, as after any step, unless the duo lands on a rival, which
## starts an encounter instead.
func _go_through_gate(gate: Node, toward: Vector3i) -> void:
	_busy = true
	var tween := create_tween()
	var into := _dungeon.tile_to_world(tile).lerp(_dungeon.tile_to_world(toward), 0.5)
	tween.tween_property(self, "global_position", into, move_duration)
	await tween.finished
	_busy = false
	var met: bool = gate.send_through(self)
	# Back onto a tile centre: the arrival's, or the start's when the gate leads nowhere.
	global_position = _dungeon.tile_to_world(tile)
	if met:
		return
	tick_hidden_on_move()
	_dungeon.notify_entered(tile, self)
	_dungeon.advance_turn()


## A fall to `landing`, the floor tile below: an animated descent, damage scaling with the
## number of levels, then the usual resolution — the tile's mechanisms, then the turn.
##
## `into_water`: `landing` is the surface of water. The descent and the damage are the same, and
## water adds nothing; the duo then comes back up on the dungeon's emerge tile (the nearest free
## one when it is occupied), where the tile's mechanisms and the turn resolve instead.
## `come_up_on` overrides that tile, for a player who surfaces on a rival's.
##
## Public because the narrow-bridge driver ([code]exploration.gd[/code]) uses it to make a fall
## off a bridge exactly an ordinary fall: same depth, same damage, same turn.
func fall_to(landing: Vector3i, levels: int, into_water := false, come_up_on = null) -> void:
	var dest := landing
	if into_water:
		dest = _dungeon.emerge_destination(tile) if come_up_on == null else come_up_on
	_dungeon.notify_level_change(self, tile, dest)  # watching rivals can follow
	tile = landing
	_busy = true
	var tween := create_tween()
	tween.tween_property(self, "global_position", _dungeon.tile_to_world(landing), 0.35)
	await tween.finished
	_busy = false
	var dmg := DungeonManager.fall_damage(levels)
	GameSession.apply_den_damage(GameSession.PartySlot.MAIN, dmg)
	GameSession.apply_den_damage(GameSession.PartySlot.TEAMMATE, dmg)
	GameSession.resolve_party_wipe()
	if dest != landing:
		teleport_to(dest)  # back up out of the water
	tick_hidden_on_move()
	_dungeon.notify_entered(tile, self)
	_dungeon.advance_turn()


## A BOTTOMLESS fall, into an outright hole left by level design: the duo falls out of the
## dungeon and is devitalised — a floor you never reach is a floor too far down to survive. The
## step is not silently blocked: the dungeon is at fault, and that should be visible in play.
##
## ## TODO(dungeon checker): a bottomless hole is always an authoring mistake. It should be
## caught when the dungeon loads rather than by falling into it, once a dungeon validator
## exists.
func fall_forever(into: Vector3i) -> void:
	lock_input(&"fall")
	_busy = true
	push_warning(
		"[PlayerController] bottomless fall at %s: level design left a hole with no floor." % into
	)
	var tween := create_tween()
	tween.set_ease(Tween.EASE_IN)
	tween.tween_property(
		self, "global_position", _dungeon.tile_to_world(into) - Vector3(0.0, 6.0, 0.0), 0.8
	)
	await tween.finished
	_busy = false
	GameSession.set_den(GameSession.PartySlot.MAIN, 0)
	GameSession.set_den(GameSession.PartySlot.TEAMMATE, 0)
	GameSession.resolve_party_wipe()  # devitalised, so out of the dungeon
	unlock_input(&"fall")


## A step that came to nothing hands back the disarray move it drew, if it drew one.
func _no_move(spent_disarray: bool, deflected: bool) -> void:
	if spent_disarray:
		affliction.give_back_move(deflected)


## A random local translation direction other than `dir` — the disarray deflection.
func _random_translation_except(dir: Vector3) -> Vector3:
	var dirs := [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
	dirs.erase(dir)
	return dirs[randi() % dirs.size()]


## Instant relocation onto a tile (the teleport trap). Occupancy is handled by
## [method DungeonManager.teleport_actor] — and the player occupies no tile anyway.
func teleport_to(to_tile: Vector3i) -> void:
	tile = to_tile
	global_position = _dungeon.tile_to_world(to_tile)


## The staircase on tile `c`, recognised by exposing `stairs_destination`, or null.
func _stairs_at(c: Vector3i) -> Node:
	for m in _dungeon.mechanisms_at(c):
		if m.has_method("stairs_destination"):
			return m
	return null


## Takes a staircase: a SMOOTH climb or descent to `dest`, another floor two tiles away, then
## the usual resolution — the tile's mechanisms, then the turn.
func climb_to(dest: Vector3i) -> void:
	if dest.y != tile.y:
		_dungeon.notify_level_change(self, tile, dest)  # watching rivals can follow
	tile = dest
	_busy = true
	var tween := create_tween()
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "global_position", _dungeon.tile_to_world(dest), 0.4)
	await tween.finished
	_busy = false
	tick_hidden_on_move()
	_dungeon.notify_entered(tile, self)
	_dungeon.advance_turn()


# --------------------------------------------------------------------------
# Stealth (invisibility, not-chased) — exploration abilities and objects
# --------------------------------------------------------------------------


## Hides the player from the rivals for `tiles` moves (fog mantel). Takes the larger value.
func set_invisible(tiles: int) -> void:
	invisible_moves = maxi(invisible_moves, tiles)


## Stops the rivals giving chase for `moves` moves (torment veil, a costume).
func set_unpursued(moves: int, species: StringName = &"") -> void:
	unpursued_moves = maxi(unpursued_moves, moves)
	if species != &"":
		disguise_species = species


func is_hidden_from_rivals() -> bool:
	return invisible_moves > 0 or unpursued_moves > 0


## Clears invisibility only — the fog mantel rule, where a trap or an encounter breaks it.
func clear_invisibility() -> void:
	invisible_moves = 0


## Clears all stealth, on entering an encounter.
func clear_hidden() -> void:
	invisible_moves = 0
	unpursued_moves = 0
	disguise_species = &""


## Counts the stealth states down by one move.
func tick_hidden_on_move() -> void:
	if invisible_moves > 0:
		invisible_moves -= 1
	if unpursued_moves > 0:
		unpursued_moves -= 1
		if unpursued_moves == 0:
			disguise_species = &""


## End of turn: applies the lingering afflictions. Poison takes DEN off BOTH characters, since
## the player on the map is the whole duo, and triggers leaving the dungeon if the duo is
## entirely devitalised.
func on_turn_elapsed() -> void:
	var dmg := affliction.tick_poison()
	if dmg > 0:
		GameSession.apply_den_damage(GameSession.PartySlot.MAIN, dmg)
		GameSession.apply_den_damage(GameSession.PartySlot.TEAMMATE, dmg)
		GameSession.resolve_party_wipe()
