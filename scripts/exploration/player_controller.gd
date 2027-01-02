## Player movement on the dungeon grid: 3D, first person.
##
## Orthogonal tile-by-tile movement relative to facing, with smoothed transitions and 90-degree
## turns. Asks the [DungeonManager] (the "dungeon" group) about walkability and occupancy, and
## starts an encounter on entering a rival's tile. A successful step advances the turn, through
## [method DungeonManager.advance_turn].
extends Node3D

const DuoLook := preload("res://scripts/moods/duo_look.gd")
const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")

const AfflictionState := preload("res://scripts/exploration/mechanisms/affliction_state.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")

@export var move_duration := 0.18
## How fast the body catches up to the target angle, in degrees per second. High values keep
## free look glued to the mouse while 90-degree turns stay smooth. Ported from the prototype.
@export var yaw_follow_speed := 720.0
## How far, in degrees, the view may stray from the facing for the tile ahead to stay
## interactive. Free look commits a quarter turn only at [member PlayerInputHandler.commit_angle],
## about 50 degrees: without this, a wall half seen out of the corner of the eye would already offer
## Examine. Néd found even that too generous, as soon as one starts to turn.
@export var interact_tolerance_deg := 30.0

## The shortest a camera move may last, in seconds: a purely vertical one has no yaw to time it by.
const MIN_VIEW_TURN := 0.08

## The facing was set from outside ([method face_tile]), to `deg` degrees. [PlayerInputHandler]
## keeps its own copy of the heading and takes this one over.
signal facing_set(deg: float)

var tile: Vector3i
## The way the last step on the level went, whichever way the duo looked: a narrow bridge
## boarded with a sidestep is crossed that way.
var last_step := Vector3i.ZERO
var _dungeon: DungeonManager
var _busy := false
## [method center_view] is moving the view: the body does not chase the target meanwhile.
var _gliding := false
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
## Torment veil: how many more moves the rivals neither pursue the player nor start an encounter
## for. They still see it. Only the moves end it: the player may start an encounter meanwhile.
var unpursued_moves := 0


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


## Whether `holder` is holding the player still.
func is_held_by(holder: StringName) -> bool:
	return _input_locks.has(holder)


## What the player is told while keeping their balance on a narrow bridge, as a translation key, or
## "" off one. Above the second PSY rung ([method GameSession.psy_above]), or disarrayed, where
## balancing is harder too, the same sentence comes out muddled.
func balancing_notice() -> String:
	if not is_held_by(&"bridge"):
		return ""
	var muddled := GameSession.psy_above(2) or affliction.has_disarray()
	return "UI_BUSY_BALANCING_MUDDLED" if muddled else "UI_BUSY_BALANCING"


## Whether no move or turn is under way, and so a new action is allowed.
func is_at_rest() -> bool:
	return not _busy


## The direction currently faced, as a tile delta (x, 0, z), for querying the contextual actions
## of the tile being looked at. Based on the cardinal MOVEMENT facing rather than on free look:
## you interact with the tile squarely in front of you.
func facing_delta() -> Vector3i:
	var world := Basis(Vector3.UP, deg_to_rad(_move_yaw_deg)) * Vector3.FORWARD
	return Vector3i(roundi(world.x), 0, roundi(world.z))


## Whether the view looks squarely enough ahead for the tile in front to be interactive — see
## [member interact_tolerance_deg]. Read from the body's actual yaw, which lags behind a turn, so
## that nothing is offered before the player sees it.
func looks_ahead() -> bool:
	var gap := angle_difference(rotation.y, deg_to_rad(_move_yaw_deg))
	return absf(rad_to_deg(gap)) <= interact_tolerance_deg


## Turns the view back onto the facing, free look and vertical look reset: what an Examine does,
## so that the player looks at what they are examining. A camera move rather than a jump — Néd
## found the jump too abrupt — taking as long as a quarter turn does at [member yaw_follow_speed],
## eased, with move, turn and look input held for its length. Returns once the view is there;
## at once when it already was.
func center_view() -> void:
	await _turn_view(_move_yaw_deg, 0.0, center_view_duration())


## Turns the view sharply onto `target`, a tile in line with the player's, by the shortest way
## round, and up or down to `pitch` degrees: what a rival coming at the duo does. As fast as the
## body ever turns ([member yaw_follow_speed]). The movement facing follows, at no cost in turns,
## with every input held for its length. Nothing happens when `target` is the player's own tile.
func snap_view_to(target: Vector3i, pitch := 0.0) -> void:
	var wanted = _yaw_towards(target)
	if wanted == null:
		return
	var gap := absf(rad_to_deg(angle_difference(rotation.y, deg_to_rad(wanted))))
	await _turn_view(wanted, pitch, gap / yaw_follow_speed)


## Moves the view to the facing `to` (degrees, a multiple of 90) and the vertical look `pitch`, in
## `duration` seconds. Returns once it is there; at once when it already was.
func _turn_view(to: float, pitch: float, duration: float) -> void:
	var deg := _target_yaw_deg + wrapf(to - _target_yaw_deg + 180.0, 0.0, 360.0) - 180.0
	var rig := get_node_or_null("CameraRig")
	var from_pitch: float = rig.pitch_deg() if rig != null else 0.0
	var from := rad_to_deg(rotation.y)
	from = deg + wrapf(from - deg + 180.0, 0.0, 360.0) - 180.0
	_target_yaw_deg = deg
	_move_yaw_deg = deg
	facing_set.emit(deg)
	if absf(from - deg) < 0.5 and absf(from_pitch - pitch) < 0.5:
		return
	lock_input(&"center_view")
	_gliding = true
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var glide := Callable(self, "_glide_view").bind(from, deg, from_pitch, pitch, rig)
	tween.tween_method(glide, 0.0, 1.0, maxf(duration, MIN_VIEW_TURN))
	await tween.finished
	_gliding = false
	unlock_input(&"center_view")


## One frame of [method _turn_view]: `t` of the way from (`from`, `from_pitch`) to (`to`, `pitch`).
func _glide_view(
	t: float, from: float, to: float, from_pitch: float, pitch: float, rig: Node
) -> void:
	rotation.y = deg_to_rad(lerpf(from, to, t))
	if rig != null:
		rig.set_pitch(lerpf(from_pitch, pitch, t))


## How long [method center_view] takes: a quarter turn's time.
func center_view_duration() -> float:
	return 90.0 / yaw_follow_speed


func _process(delta: float) -> void:
	# The body continuously catches up to the target angle — free look plus 90-degree turns — by
	# the shortest way round.
	if _gliding:
		return  # [method center_view] moves the view itself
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
	var wanted = _yaw_towards(target)
	if wanted == null:
		return
	var base := roundf(_target_yaw_deg / 90.0) * 90.0
	var deg := base + wrapf(wanted - base + 180.0, 0.0, 360.0) - 180.0
	set_start_yaw(deg_to_rad(deg))
	facing_set.emit(deg)


## The cardinal yaw, in degrees, that faces `target`, along the larger gap; null when `target` is
## the player's own tile, or straight above or below it.
func _yaw_towards(target: Vector3i) -> Variant:
	var gap := target - tile
	if gap.x == 0 and gap.z == 0:
		return null
	var dir := Vector2i(signi(gap.x), 0) if absi(gap.x) > absi(gap.z) else Vector2i(0, signi(gap.z))
	# Facing -Z is yaw 0, and a yaw of `a` points at (-sin a, -cos a).
	return rad_to_deg(atan2(-float(dir.x), -float(dir.y)))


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
	# A step that comes to nothing (a wall, a closed edge) is no move, and gives the disarray
	# move it drew back.
	if not await _step(delta, deflected) and spends_disarray:
		affliction.give_back_move(deflected)


## Carries out a step along `delta`, whatever it turns out to be: a walk, a climb, a fall, a gate,
## an encounter. False when it comes to nothing.
func _step(delta: Vector3i, deflected: bool) -> bool:
	var target := tile + delta

	# A teleport gate: going through it while it is open sends the duo to its arrival tile. Open
	# or closed, it never lets you walk across to the other side.
	var gate := Gateway.teleport_gate_between(_dungeon, tile, target)
	if gate != null:
		if not gate.admits_from(tile):
			return false
		await _go_through_gate(gate, target)
		return true

	# A closed gateway on the edge being crossed: nothing gets through — no stairs, no fall, no
	# encounter. Nor through an impassable mechanism, such as a closed gateway.
	if _dungeon.is_edge_blocked(tile, target) or _dungeon.is_blocked_by_mechanism(target):
		return false

	# Stairs ahead, as in the prototype: you are carried two tiles further plus a floor change.
	# They can ONLY be taken along their own axis (`face_dir`); side-on they block like a wall.
	var stairs := _dungeon.stairs_at(target)
	if stairs != null:
		return await _take_stairs(stairs, delta)

	if _dungeon.layout.is_open_water(target):
		# Water on this very level: nobody walks into it on purpose, so a chosen step is blocked
		# like a wall, whatever lies further down. Only a DEFLECTED step — disarray — goes in, and
		# it is a fall of height 0.
		if not deflected:
			return false
		await fall_to(target, 0, true)
		return true
	if not _dungeon.is_floor(target):
		return await _step_off_edge(target)
	var occ := _dungeon.occupant_at(target)
	if occ != null:
		_dungeon.request_encounter(occ, false)  # an encounter, with no move
		return true

	tile = target
	last_step = delta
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
	return true


## Steps into `stairs` along `delta`. False when that is not their axis, or nothing is at the
## other end.
func _take_stairs(stairs: Node, delta: Vector3i) -> bool:
	var dest: Vector3i = stairs.stairs_destination(tile, delta)
	if delta != stairs.face_dir or not _dungeon.is_floor(dest):
		return false
	await climb_to(dest)
	return true


## No floor at `target`: a fall if there is floor further down (the lip of a drop), a wall if not
## — unless level design left an outright hole, in which case the fall is bottomless, and fatal.
func _step_off_edge(target: Vector3i) -> bool:
	var landing := _dungeon.layout.fall_landing(target)
	if landing != target:
		await fall_to(landing, target.y - landing.y, _dungeon.layout.drops_into_water(target))
		return true
	if not _dungeon.layout.is_bottomless(target):
		return false
	await fall_forever(target)
	return true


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
## water adds nothing; the duo then comes back up on that water's emerge tile (the nearest free
## one when it is occupied), where the tile's mechanisms and the turn resolve instead.
## `come_up_on` overrides that tile, for a player who surfaces on a rival's.
##
## Landing on a rival is contact ([method _meet_occupant]): the encounter takes the place of the
## turn, as it does at the top of a staircase. Not for a duo the fall devitalises, nor for one a
## trap on the tile has just carried off. `meets` false leaves it to the caller, who has an
## encounter of its own to open.
##
## Public because the narrow-bridge driver ([code]exploration.gd[/code]) uses it to make a fall
## off a bridge exactly an ordinary fall: same depth, same damage, same turn.
func fall_to(
	landing: Vector3i, levels: int, into_water := false, come_up_on = null, meets := true
) -> void:
	var dest := landing
	if into_water:
		dest = _dungeon.emerge_destination(landing, tile) if come_up_on == null else come_up_on
	_dungeon.notify_level_change(self, tile, dest)  # watching rivals can follow
	tile = landing
	_busy = true
	var tween := create_tween()
	tween.tween_property(self, "global_position", _dungeon.tile_to_world(landing), 0.35)
	await tween.finished
	_busy = false
	var devitalised := false
	if not GameSession.party_has_talent(&"reconnaissance_glide"):  # no fall hurts either of them
		devitalised = GameSession.hurt_duo(DungeonManager.fall_damage(levels))
	if dest != landing:
		teleport_to(dest)  # back up out of the water
	tick_hidden_on_move()
	_dungeon.notify_entered(tile, self)
	if meets and not devitalised and tile == dest and _meet_occupant():
		return
	_dungeon.advance_turn()


## Contact with whoever stands on the tile the duo has just come down on: an encounter, or, on a
## plank, a fall for both. False when nobody does.
func _meet_occupant() -> bool:
	var occupant := _dungeon.occupant_at(tile)
	if occupant == null:
		return false
	if _dungeon.is_narrow_bridge(tile):
		_dungeon.request_bridge_collision(occupant, tile)
	else:
		_dungeon.request_encounter(occupant, false)
	return true


## A BOTTOMLESS fall, into an outright hole left by level design: the duo falls out of the
## dungeon and is devitalised — a floor you never reach is a floor too far down to survive. The
## step is not silently blocked: the dungeon is at fault, and that should be visible in play.
##
## A bottomless hole is always an authoring mistake: the dungeon validator reports it as
## `BOTTOMLESS_HOLE` on every map file, and the loader prints the validator's errors as the dungeon
## is built. This stays as the runtime guardrail for a dungeon built by code (a test scenario).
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


## Takes a staircase: a SMOOTH climb or descent to `dest`, another floor two tiles away, then
## the usual resolution — the tile's mechanisms, then the turn.
##
## Someone waiting at the other end: the duo still climbs all the way up to them, and the
## encounter starts there — staying at the foot of the stairs looked as if the rival had
## been met from two tiles away. Contact costs no turn, so none passes: the rival stays put
## for the encounter rather than taking a turn on a tile it now shares.
func climb_to(dest: Vector3i) -> void:
	var waiting := _dungeon.occupant_at(dest)
	if waiting != null:
		await _climb(dest)
		_dungeon.request_encounter(waiting, false)
		return
	if dest.y != tile.y:
		_dungeon.notify_level_change(self, tile, dest)  # watching rivals can follow
	await _climb(dest)
	tick_hidden_on_move()
	_dungeon.notify_entered(tile, self)
	_dungeon.advance_turn()


## The climb itself, from foot to top or back: the duo is carried there, and nothing else.
func _climb(dest: Vector3i) -> void:
	tile = dest
	_busy = true
	var tween := create_tween()
	tween.set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "global_position", _dungeon.tile_to_world(dest), 0.4)
	await tween.finished
	_busy = false


# --------------------------------------------------------------------------
# Stealth (invisibility, not-chased) — exploration abilities and objects
# --------------------------------------------------------------------------


## Hides the player from the rivals for `tiles` moves (fog mantel). Takes the larger value.
func set_invisible(tiles: int) -> void:
	invisible_moves = maxi(invisible_moves, tiles)


## Keeps the rivals from pursuing or starting an encounter for `moves` moves (torment veil).
func set_unpursued(moves: int) -> void:
	unpursued_moves = maxi(unpursued_moves, moves)


func is_hidden_from_rivals() -> bool:
	return invisible_moves > 0


func is_veiled() -> bool:
	return unpursued_moves > 0


## The fog mantel rule, where a trap or an encounter breaks invisibility.
func clear_invisibility() -> void:
	invisible_moves = 0


## Counts the stealth states and the costume down by one move.
func tick_hidden_on_move() -> void:
	invisible_moves = maxi(invisible_moves - 1, 0)
	if unpursued_moves > 0:
		unpursued_moves -= 1
		if unpursued_moves == 0 and _dungeon != null:
			_dungeon.post_message(tr("UI_VEIL_WORN_OUT"))
	var worn_out := DuoLook.wear_out(_dungeon)
	if worn_out != &"" and _dungeon != null:
		var species: SpeciesData = GameData.species(worn_out)
		_dungeon.post_message(tr("UI_COSTUME_WORN_OUT") % tr(species.name_key()))


## End of turn: applies the lingering afflictions. Poison takes DEN off BOTH characters, since
## the player on the map is the whole duo, and triggers leaving the dungeon if the duo is
## entirely devitalised.
func on_turn_elapsed() -> void:
	var dmg := affliction.tick_poison()
	if dmg > 0:
		GameSession.hurt_duo(dmg)
