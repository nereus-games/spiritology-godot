## The real-time narrow-bridge crossing: the balance test tile after tile, camera roll, leaving
## the plank, falling off, and a rival met on it. Per the design doc the character ADVANCES ON ITS
## OWN, and the player corrects in real time with lateral input to stay upright; the pure balance
## model is [code]narrow_bridge_balance.gd[/code], each plank's own state
## [code]narrow_bridge.gd[/code].
##
## Owned by the exploration scene, which calls [method drive] every frame.
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")

## Maximum camera roll (degrees) at full imbalance — this is what losing your footing looks like.
const ROLL_DEG := 28.0

## The bridge tile in progress, or null.
var active
## The direction of travel, as a tile delta.
var direction: Vector3i
## The tile the current advance started from.
var from_tile: Vector3i

## The crossing's balance model, carried from tile to tile.
var _balance
## Whether a crossing is under way.
var _crossing := false
var _scene: Node
var _dungeon: DungeonManager


func _init(scene: Node, dungeon: DungeonManager) -> void:
	_scene = scene
	_dungeon = dungeon


func drive(delta: float) -> void:
	var player := _scene.get_node_or_null("Player")
	if player == null:
		return
	# Detects an engaged bridge tile, meaning we have stepped onto a plank.
	if active == null:
		for m in _dungeon.get_children():
			if m.has_method("is_engaged") and m.is_engaged():
				_begin_tile(m, player)
				break
		return
	# Lateral input, INVERTED so that it CORRECTS: leaning the right way restores balance.
	var input := -Input.get_axis("move_left", "move_right")
	var state: StringName = active.advance(delta, input)
	var bal = active.balance()
	# Advance along the tile (from -> from+dir); imbalance shows up as camera ROLL.
	var t := clampf(bal.progress, 0.0, 1.0)
	var from_w := _dungeon.tile_to_world(from_tile)
	var to_w := _dungeon.tile_to_world(from_tile + direction)
	player.global_position = from_w.lerp(to_w, t)
	_set_camera_roll(player, bal.imbalance)
	_hud_show_balance(bal.imbalance)
	if state == &"complete":
		advance_tile(player)
	elif state == &"fell":
		fall_off(player)


## Starts an advance onto a bridge tile, along the direction being faced. When a crossing is
## already under way, the tile PICKS UP the current balance test — imbalance and lateral
## velocity both carried over — instead of starting a fresh one.
func _begin_tile(bridge, player) -> void:
	active = bridge
	direction = bridge.direction()
	from_tile = bridge.tile
	if _crossing and _balance != null:
		bridge.adopt_balance(_balance)
	else:
		_crossing = true
		_balance = bridge.balance()
	player.lock_input(&"bridge")
	_hud_show_balance(_balance.imbalance)


## Tile crossed: move to the next one, carrying on if there is more bridge, otherwise finishing.
##
## The design doc: "turns here are not defined by player interaction, but by bridge length" —
## so every bridge tile crossed costs one turn, exactly like an ordinary step.
func advance_tile(player) -> void:
	var dest: Vector3i = from_tile + direction
	_balance = active.balance()  # carried to the next tile
	active = null
	# A bridge tile crossed IS a move, so it counts down disarray like any step. The deflection
	# itself makes no sense here — you get no choice of direction on a plank — and on a bridge
	# disarray shows up as command inertia instead. This holds for EVERY branch below: the tile
	# is crossed whether or not someone is standing on it.
	var aff = player.get("affliction")
	if aff != null:
		aff.consume_move()
	# And like any step it eats into the stealth states: invisibility and not-chased.
	player.tick_hidden_on_move()
	# No ground ahead, or a closed edge or a mechanism barring it: the crossing ends there.
	var barred: bool = (
		_dungeon.is_edge_blocked(from_tile, dest) or _dungeon.is_blocked_by_mechanism(dest)
	)
	if barred or not _dungeon.is_floor(dest):
		await _leave_plank(player, dest)
		return
	# Someone already occupies the destination. The mirror image of a rival coming towards us
	# ([method RivalBehavior.take_turn]): on a plank both fall, on solid floor it is ordinary
	# contact.
	var occupant := _dungeon.occupant_at(dest)
	if occupant != null:
		if _dungeon.is_narrow_bridge(dest):
			on_collision(occupant, dest)
		else:
			finish(player)
			player.teleport_to(dest)
			# Stepping off the bridge IS a move, so it costs a turn like any other step — unlike
			# contact on the spot, where the player does not move. The turn elapses BEFORE the
			# encounter, the same order as a plank collision, where the fall is what advances it.
			_dungeon.advance_turn()
			# The rival may have moved, or been dissolved, during that turn: no encounter with
			# someone who is no longer there.
			if is_instance_valid(occupant) and _dungeon.occupant_at(dest) == occupant:
				_dungeon.request_encounter(occupant, false)
		return
	player.teleport_to(dest)
	player.last_step = direction
	_dungeon.notify_entered(dest, player)  # engages the next tile if it is still bridge
	var still := false
	for m in _dungeon.mechanisms_at(dest):
		if m.has_method("is_engaged") and m.is_engaged():
			still = true
	if not still:
		finish(player)  # landed on solid floor
	_dungeon.advance_turn()


## The tile ahead of the plank is no ground: a plank level design ends against something. Open
## water or open air is stepped into, stairs are taken if met their way, and anything solid stops
## the character on the plank, free to step back.
func _leave_plank(player, dest: Vector3i) -> void:
	var plank := from_tile
	var dir := direction
	finish(player)
	player.teleport_to(plank)
	if _dungeon.is_edge_blocked(plank, dest) or _dungeon.is_blocked_by_mechanism(dest):
		_dungeon.advance_turn()
		return
	for m in _dungeon.mechanisms_at(dest):
		if m.has_method("stairs_destination"):
			var top: Vector3i = m.stairs_destination(plank, dir)
			if dir == m.face_dir and _dungeon.is_floor(top):
				await player.climb_to(top)
			else:
				_dungeon.advance_turn()
			return
	var layout = _dungeon.layout
	if layout.is_open_water(dest):
		await player.fall_to(dest, 0, true)
		return
	var landing: Vector3i = layout.fall_landing(dest)
	if landing == dest:
		_dungeon.advance_turn()
		return
	await player.fall_to(landing, dest.y - landing.y, layout.drops_into_water(dest))


## Falling off the bridge: the character drops to the FLOOR below, as deep as level design made
## it, and takes NORMAL fall damage, exactly like stepping into empty space. Over water the fall
## ends in the water, which hands the character back on the emerge tile.
func fall_off(player) -> void:
	# You fall from whichever tile you are closest to: the one ahead if you are past halfway AND
	# there is genuinely empty space below it — otherwise you are already over solid floor.
	var from_tile := from_tile
	var ahead: Vector3i = from_tile + direction
	if active != null and active.balance().progress >= 0.5 and _dungeon.layout.has_drop(ahead):
		from_tile = ahead
	finish(player)
	# Water counts as a place a fall ends: the plank's own tile when it lies over water (height 0),
	# or water further down.
	var landing := _dungeon.layout.fall_end(from_tile)
	if not _dungeon.layout.has_drop(from_tile):
		# Nothing below: the bridge spans no gap at all, which is incomplete level design. Catch
		# yourself on the plank rather than vanishing.
		# The design doc requires a narrow bridge to ALWAYS span a floor, with a way back up. The
		# dungeon validator checks it on every map file (`BRIDGE_NO_GAP`, `BRIDGE_NO_WAY_BACK`,
		# `WATER_NO_WAY_BACK`); `geometry_check` does for the dev scenario. This stays as the
		# runtime guardrail for a dungeon built by code, which no validator reads.
		push_warning("[Exploration] Fall off the bridge at %s: no floor below." % from_tile)
		player.teleport_to(from_tile)
		return
	player.teleport_to(from_tile)
	# Watching rivals are told by `fall_to`, through `DungeonManager.notify_level_change`.
	await player.fall_to(
		landing, from_tile.y - landing.y, _dungeon.layout.drops_into_water(from_tile)
	)


## A rival steps onto the plank the player is on: both fall, land on the SAME tile, and the
## encounter starts there, per the design doc. The rival may be devitalised by the fall, in
## which case there is no encounter at all.
func on_collision(rival, tile: Vector3i) -> void:
	var player := _scene.get_node_or_null("Player")
	if player == null or not is_instance_valid(rival):
		return
	if not _dungeon.layout.has_drop(tile):
		return  # nothing empty under this plank: nobody falls
	var landing := _dungeon.layout.fall_end(tile)
	var levels := tile.y - landing.y
	var water := _dungeon.layout.drops_into_water(tile)
	finish(player)  # the crossing is cut short
	player.teleport_to(tile)
	# The player occupies no tile, so the rival can land exactly on theirs. Out of the water, both
	# come back up together: the rival on the emerge tile (or the free one nearest), and the player
	# on the rival's tile, for the encounter.
	var rival_alive: bool = rival.drop_to(landing, levels, water)
	# The encounter is with the rival of the collision, whoever else stands down there.
	if water and rival_alive and is_instance_valid(rival):
		await player.fall_to(landing, levels, true, rival.tile, false)
	else:
		await player.fall_to(landing, levels, water, null, not rival_alive)
	if rival_alive and is_instance_valid(rival):
		_dungeon.request_encounter(rival, true)


## The crossing is over, however it ended. A plank still engaged is let go of: a rival that walks
## into the player ends the crossing on a plank just stepped onto, which would otherwise take the
## player back up from the ravine.
func finish(player) -> void:
	for m in _dungeon.get_children():
		if m.has_method("is_engaged") and m.is_engaged():
			m.release()
	active = null
	_crossing = false
	_balance = null
	player.unlock_input(&"bridge")
	_set_camera_roll(player, 0.0)
	_hud_hide_balance()


## The roll of losing your balance, applied to the PLAYER — whose pivot is at the origin, near
## the feet — and not to the camera rig, which would pivot at eye level.
func _set_camera_roll(player, imbalance: float) -> void:
	player.rotation.z = deg_to_rad(imbalance * ROLL_DEG)


func _hud_show_balance(imbalance: float) -> void:
	var hud := _scene.get_node_or_null("HudExploration")
	if hud != null and hud.has_method("show_balance"):
		hud.show_balance(imbalance)


func _hud_hide_balance() -> void:
	var hud := _scene.get_node_or_null("HudExploration")
	if hud != null and hud.has_method("hide_balance"):
		hud.hide_balance()
