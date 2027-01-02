## A rival GROUP on the dungeon grid, drawn as one billboard sprite. Acts on every player turn.
##
## One silhouette stands for several individuals who appear together in the encounter — the
## [member members], each with its own variety, DEN and ETH. On the map the group moves and
## decides as one.
##
## It notices the player while it is in sight and remembers its last known position for a few
## turns. What it does then, and what it does otherwise, is its [member conduct]: chase and wander
## by default, or what level design and its mood make of it. Moving onto the player's tile (or the
## other way round) starts an encounter. Turns arrive through [method take_turn], called by the
## [DungeonManager].
extends Node3D

const _DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")

const AfflictionState := preload("res://scripts/exploration/mechanisms/affliction_state.gd")
const RivalConduct := preload("res://scripts/exploration/rival_conduct.gd")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")

## How long a fall takes to draw, in seconds, whatever its height: the player's own.
const FALL_TIME := 0.35

## The individuals this silhouette stands for, as `rival_member.gd` instances. Set BEFORE the
## rival enters the tree. Left empty, the group is a single individual built from
## [member species_id], [member max_den] and [member max_eth] — the shorthand for placing one
## lone rival by hand.
var members: Array = []

## What the group is up to, `rival_conduct.gd`. Set BEFORE the rival enters the tree, or left as it
## is: it wanders, and chases the player on sight.
var conduct := RivalConduct.new()

## The variety of a lone rival. Once the group exists, the variety of its first member.
@export var species_id := &"ravbak"
@export var vision_range := 5  ## detection range, in tiles (Manhattan)
@export var turns_between_actions := 1  ## 1 = acts every turn, 2 = every other turn
@export var memory_turns := 2  ## turns of memory after losing sight
@export var move_duration := 0.18
## The sprite's maximum footprint in metres: it fits in a square of this side. The design
## doc's "Visuals + Sounds" caps rival sprites at 90 cm x 90 cm. A tile is
## [constant DungeonManager.TILE_SIZE] (1 m), so 0.9 fills most of the tile without ever
## spilling into its neighbours, whatever the shape of the drawing.
@export var world_height := 0.9

## A lone rival's maximum DEN, SET BY LEVEL DESIGN dungeon by dungeon. The design doc's
## ballpark figures are in [constant GameSession.RIVAL_DEN_EARLY] / _MID / _LATE, but nothing
## requires sticking to them exactly — this is a per-dungeon knob. Ignored when
## [member members] is given.
@export var max_den := GameSession.RIVAL_DEN_EARLY

## A lone rival's maximum ETH. 0 means [member BalanceData.base_eth].
@export var max_eth := 0

## Chance of falling PER narrow-bridge tile crossed. The design doc: "a simple probability to
## fall of 1 to 2% — exact percentage is generated along with the rival". 0 means roll one.
@export var bridge_fall_chance := 0.0

## Appetite for chasing through a fall when the fall costs NOTHING — the design doc's "a rival
## may decide to fall to pursue the player". The roll is repeated at every opportunity, but
## weighted by what the fall would cost: see [method fall_pursuit_chance]. Falls only; stairs
## and elevators are free, and taken without hesitation.
@export var pursue_fall_chance := 0.5

## Caution exponent: the higher it is, the more the rival balks as soon as the fall would eat
## a noticeable share of its density. 1 is a linear trade-off, 2 markedly more careful.
@export var fall_prudence := 2.0

## How many turns a rival keeps chasing the player after seeing it change floor. Longer than
## [member memory_turns], because reaching a staircase takes turns, whereas ordinary memory
## only has to avoid losing a fresh trail.
##
## TODO (2026-09-02): this value has NEVER been tried in game, and the expiry itself is absent
## from the design doc — deliberately, until it has been tested. Revisit it in the chase-tuning
## pass, then write it into "Rivals".
@export var level_pursuit_turns := 8

var tile: Vector3i
var _dungeon: _DungeonManager
var _busy := false
## The move being drawn, while [member _busy].
var _move_tween: Tween
## Whether that move is a fall.
var _falling := false

## The DEN of the group's WEAKEST member, never displayed — the figure every decision about
## damage on the map is taken on. Each member keeps its own DEN: falls eat into all of them,
## it carries over into the encounter that follows, and a member down to 0 is dissolved where
## it stands, with no encounter at all.
var den: int:
	get:
		var weakest := 0
		for m in members:
			if weakest == 0 or m.den < weakest:
				weakest = m.den
		return weakest

## Turns left during which the group neither moves nor starts an encounter — it has just come
## out of one. See [method rest].
var _rest := 0

## Turns left during which the group walks AWAY from the player instead of doing anything else:
## no chase, no wandering, and no encounter started by walking into the player. The duo has just
## fled it at low PSY (see [method withdraw]). The player can still walk into it.
var _withdraw := 0

## Cross-floor chase: the tile the player was seen arriving on, and the turns left to reach
## it.
var _level_target: Vector3i
var _level_pursuit := 0

## Lingering effects on the group (poison, disarray), written by the traps and shared by all its
## members, as the player's is by the duo. Poison bites each turn on the map (see
## [method on_turn_elapsed]), and the same object goes into encounters ([method encounter_states]).
var affliction := AfflictionState.new()

var _has_target := false
var _target_tile: Vector3i
var _memory := 0
var _cooldown := 0


func _ready() -> void:
	_fit_sprite()
	if members.is_empty():
		var eth := max_eth if max_eth > 0 else BalanceData.current().base_eth
		members = [RivalMember.new(species_id, max_den, eth)]
	species_id = members[0].species_id
	# "exact percentage is generated along with the rival": each rival gets its own sure-
	# footedness, rolled once and for all inside the design doc's range.
	if bridge_fall_chance <= 0.0:
		bridge_fall_chance = randf_range(0.01, 0.02)
	_dungeon = get_tree().get_first_node_in_group("dungeon") as _DungeonManager
	if _dungeon == null:
		push_error("[RivalBehavior] no DungeonManager in the 'dungeon' group.")
		return
	tile = _dungeon.world_to_tile(global_position)
	global_position = _dungeon.tile_to_world(tile)
	conduct.settle(tile)
	_dungeon.register_rival(self)


## Fits the sprite inside a square of [member world_height], whatever the PNG's resolution AND
## aspect ratio.
##
## Necessary because the sources run from 800x800 to 2341x3500 px. With a `pixel_size` frozen
## in the scene, every species would come out at a different size — at 0.02 ravbak stood 16
## units tall and fliritus would stand 70. So `pixel_size` is derived from the height we want
## rather than inherited from the resolution.
##
## Do NOT switch `rival.tscn` back to FULL billboard (`billboard = 1`): a full billboard aligns
## with ALL of the camera's axes, roll included. During a balance test the camera rolls with
## the player's wobble — and every visible rival leaned along with it. Y-fixed mode
## (`billboard = 2`) only spins them around the vertical.
func _fit_sprite() -> void:
	var sprite := get_node_or_null("Sprite3D") as Sprite3D
	if sprite == null or sprite.texture == null:
		return
	var tex_height := sprite.texture.get_height()
	var tex_width := sprite.texture.get_width()
	if tex_height <= 0 or tex_width <= 0:
		return
	# Fit against the LARGER side: fitting on height alone would let a drawing wider than it is
	# tall (jézal, 2000 x 1898) spill out of the tile sideways.
	sprite.pixel_size = world_height / float(maxi(tex_width, tex_height))
	# The quad is centred on its origin, so raise it by half its REAL height to have it stand on
	# the tile's floor instead of half-buried in it (or floating above).
	sprite.position.y = tex_height * sprite.pixel_size * 0.5


## Spends one turn of the action cooldown, and says whether the rival acts this turn. Above
## rung 4 of the PSY ladder (PSY above 40) the rival is "more reactive": it has no cooldown
## turn and acts every turn, whatever [member turns_between_actions] says.
func _acts_this_turn() -> bool:
	if GameSession.psy_above(4):
		_cooldown = 0
		return true
	if _cooldown > 0:
		_cooldown -= 1
		return false
	_cooldown = turns_between_actions - 1
	return true


## Played by the DungeonManager every turn, with the player's current tile.
func take_turn(player_tile: Vector3i) -> void:
	finish_move()
	if _busy or _dungeon == null or is_queued_for_deletion():
		return
	if await _pauses(player_tile):
		return
	if not _acts_this_turn():
		return

	# Cross-floor chase. No cross-floor vision is needed: the rival SAW the player leave and
	# remembers where it went.
	if conduct.reaction_now(self) != GameEnums.RivalReaction.PURSUIT:
		_level_pursuit = 0  # its mood has changed, or the player has put a veil on
	var pursuing_level := _level_pursuit > 0
	if pursuing_level:
		_level_pursuit -= 1
		if tile.y == _level_target.y:
			pursuing_level = false  # same floor now: the ordinary chase takes over
			_level_pursuit = 0
			_target_tile = _level_target
			_has_target = true
			_memory = memory_turns
		elif await _pursue_level():
			return  # the turn's action is spent (a fall or a staircase)
	if not pursuing_level:
		_update_memory(player_tile)

	var noticed := _has_target
	# On its way to the stairs that lead to the player, it goes straight for them.
	var delta := (
		_chase_dir(_target_tile)
		if pursuing_level and noticed
		else conduct.next_step(self, noticed, _target_tile)
	)
	# Disarray: a share of the rival's moves is deflected into a DIFFERENT one, as the player's.
	var deflected := delta != Vector3i.ZERO and affliction.consume_move()
	if deflected:
		delta = _random_dir_except(delta)
	var next := tile + delta
	if next == tile or (next == player_tile and not conduct.may_touch(self, noticed)):
		return
	await _move_by(delta, player_tile, deflected)


## Tries the step `delta`, whatever stands there: a gate, stairs, a plank, the player. Past an
## unprotected edge, only a step `deflected` by disarray goes over; a chosen one stops there.
func _move_by(delta: Vector3i, player_tile: Vector3i, deflected := false) -> void:
	var next := tile + delta

	# A teleport gate, a closed gateway or a safe area in the way: no step, and no contact.
	if _stopped_before(next):
		return

	# Stairs ahead, approached along their axis: the rival takes them like the player does
	# (carried two tiles further, plus a floor change). From the wrong side they block like a
	# wall.
	var stairs := _dungeon.stairs_at(next)
	if stairs != null:
		if delta == stairs.face_dir:
			await _use_level_link(stairs)
		return

	if deflected and (_is_open_drop(next) or _dungeon.layout.is_bottomless(next)):
		fall_down(next)
		return

	# On a plank, meeting is not settled by contact: both fall, per the design doc.
	if _dungeon.is_narrow_bridge(next):
		if next == player_tile:
			_dungeon.request_bridge_collision(self, next)
			return
		var occupant := _dungeon.occupant_at(next)
		if occupant != null and occupant != self:
			_collide_with_rival(next, occupant)
			return
	elif next == player_tile:
		# Contact: an encounter. The group keeps its tile; `encounter_approach.gd` draws it coming.
		_dungeon.request_encounter(self, true)
		return

	if _dungeon.move_occupant(tile, next, self):
		await _step_to(next)
		if _dungeon == null:
			return  # dissolved in the meantime
		_dungeon.notify_entered(next, self)  # traps on the tile it reached
		# The rival's balance test: one plank crossed, one chance to fall. A simplified version
		# of the player's real-time test — the design doc calls for "a similar test [...] a
		# simple probability to fall".
		if _dungeon.is_narrow_bridge(tile) and randf() < bridge_fall_chance:
			fall_down(tile)


## Whether the move to the neighbouring `next` stops short. A teleport gate spends the turn,
## whether it sends the rival off or not. A closed gateway stops the rival too — and contact
## through it. A safe area keeps rivals out, and with them any encounter started by walking into
## it.
func _stopped_before(next: Vector3i) -> bool:
	if Gateway.teleport_gate_between(_dungeon, tile, next) != null:
		_take_gate(next)
		return true
	return _dungeon.is_edge_blocked(tile, next) or not _dungeon.safe_areas.rival_may_enter(next)


## Walks into the teleport gate towards `next`: an open one sends the rival away like the player,
## a closed one stops it. Never into a safe area, though — that holds however a rival would get
## there.
func _take_gate(next: Vector3i) -> void:
	var gate := Gateway.teleport_gate_between(_dungeon, tile, next)
	if not gate.admits_from(tile) or not _dungeon.safe_areas.rival_may_enter(gate.arrival_tile):
		return
	if not gate.send_through(self):
		_dungeon.notify_entered(tile, self)


func _update_memory(player_tile: Vector3i) -> void:
	if conduct.is_asleep() and not _woken_by(player_tile):
		return
	if _can_see(player_tile):
		_target_tile = player_tile
		_has_target = true
		_memory = memory_turns
	elif _memory > 0:
		_memory -= 1
	else:
		_has_target = false


## Whether the rival sees `player_tile`: within Manhattan range, on the same floor, and with
## nothing opaque in between (see [method _line_clear]). The design doc: "the line of sight is
## blocked by walls".
func _can_see(player_tile: Vector3i) -> bool:
	# The player is hidden (fog mantel): undetectable.
	if _dungeon != null and _dungeon.rivals_ignore_player():
		return false
	if player_tile.y != tile.y:
		return false
	var d: Vector3i = (player_tile - tile).abs()
	if d.x + d.z > vision_range or not _looks_at(player_tile):
		return false
	return _line_clear(player_tile)


## Whether somebody standing at `at` has a clear line to the rival, on the same floor.
func in_view_from(at: Vector3i) -> bool:
	return at.y == tile.y and _line_clear(at)


## Whether the rival is turned towards `at`: a lookout sees the quarter it faces, until it has
## noticed the duo.
func _looks_at(at: Vector3i) -> bool:
	return _has_target or conduct.looks_at(tile, at)


## Whether the player at `player_tile` wakes this sleeper: near enough, and not hidden.
func _woken_by(player_tile: Vector3i) -> bool:
	if flat_distance(tile, player_tile) > BalanceData.current().rival_wake_distance:
		return false
	conduct.awake = _can_see(player_tile)
	return conduct.awake


## A mechanism made a noise at `from`: a sleeper within earshot wakes.
func hear_noise(from: Vector3i) -> void:
	if flat_distance(tile, from) <= BalanceData.current().mechanism_noise_radius:
		conduct.awake = true


## DEV: the tiles this rival can see right now — on its storey, within [member vision_range],
## with a clear line. Whether the player standing there would be noticed also depends on the
## player being hidden ([method DungeonManager.rivals_ignore_player]). Read by the minimap's
## rival-vision debug view.
func seen_tiles() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if _dungeon == null or conduct.is_asleep():
		return out
	for t in _dungeon.layout.floor_tiles():
		if t.y != tile.y or t == tile:
			continue
		var d: Vector3i = (t - tile).abs()
		if d.x + d.z <= vision_range and _looks_at(t) and _line_clear(t):
			out.append(t)
	return out


## DEV: whether the rival is after the player — in sight, or remembered for a few turns.
func is_chasing() -> bool:
	if _level_pursuit > 0:
		return true
	return _has_target and conduct.reaction_now(self) in RivalConduct.TOUCHING


## Whether a torment veil holds the group off.
func is_held_off() -> bool:
	return _dungeon != null and _dungeon.is_player_veiled()


## Whether the duo wears the costume of one of its members' species.
func takes_duo_for_kin() -> bool:
	return members.any(func(m): return m.species_id == GameSession.costume)


## The step on the shortest way to `to`, stairs included, or ZERO when there is none.
func dir_to(to: Vector3i) -> Vector3i:
	var path: Array[Vector3i] = _dungeon.tile_search.shortest_path(tile, to, true)
	if path.size() < 2:
		return Vector3i.ZERO
	var delta := path[1] - tile
	if delta.y == 0 and absi(delta.x) + absi(delta.z) == 1:
		return delta
	# Not a neighbour: a staircase from here leads there, and is stepped into along its axis.
	for d in _dungeon.layout.NEIGHBOURS:
		var stairs := _dungeon.stairs_at(tile + d)
		if stairs != null and stairs.face_dir == d and stairs.level_link_to() == path[1]:
			return d
	return Vector3i.ZERO


## Walks the tiles from the rival to `to_tile`, one axis-aligned step at a time along the straight
## line between them, and stops at the first obstacle: an opaque edge (a closed gateway,
## [method DungeonManager.is_edge_opaque]) or a tile that is not floor (a wall). Without a
## dungeon there is nothing to block the view.
func _line_clear(to_tile: Vector3i) -> bool:
	if _dungeon == null:
		return true
	var dx := to_tile.x - tile.x
	var dz := to_tile.z - tile.z
	var nx := absi(dx)
	var nz := absi(dz)
	var step_x := Vector3i(signi(dx), 0, 0)
	var step_z := Vector3i(0, 0, signi(dz))
	var current := tile
	var ix := 0
	var iz := 0
	while ix < nx or iz < nz:
		var next := current
		# Whichever axis is further behind the ideal line steps next.
		if iz >= nz or (ix < nx and (0.5 + ix) * nz < (0.5 + iz) * nx):
			next += step_x
			ix += 1
		else:
			next += step_z
			iz += 1
		if _dungeon.is_edge_opaque(current, next):
			return false
		if next != to_tile and not _dungeon.is_floor(next):
			return false
		current = next
	return true


func _chase_dir(target: Vector3i) -> Vector3i:
	var diff := target - tile
	if absi(diff.x) > absi(diff.z):
		return Vector3i(signi(diff.x), 0, 0)
	return Vector3i(0, 0, signi(diff.z))


func _random_dir() -> Vector3i:
	match randi() % 4:
		0:
			return Vector3i(1, 0, 0)
		1:
			return Vector3i(-1, 0, 0)
		2:
			return Vector3i(0, 0, 1)
		_:
			return Vector3i(0, 0, -1)


## A random direction other than `dir`: where disarray sends a move.
func _random_dir_except(dir: Vector3i) -> Vector3i:
	var dirs: Array = _dungeon.layout.NEIGHBOURS.duplicate()
	dirs.erase(dir)
	return dirs.pick_random()


func _step_to(next: Vector3i) -> void:
	tile = next
	_busy = true
	_move_tween = create_tween()
	var target: Vector3 = _dungeon.tile_to_world(next)
	_move_tween.tween_property(self, "global_position", target, move_duration)
	await _move_tween.finished
	_busy = false


## Ends at once the move still being drawn, with what arriving sets off: turns may follow one
## another faster than it is drawn (a quarter turn, Meditate), and the rival plays every one.
func finish_move() -> void:
	if _busy and _move_tween != null and _move_tween.is_valid():
		_move_tween.custom_step(10.0)


## How long the fall being drawn still has to go, in seconds; 0 when there is none.
func fall_time_left() -> float:
	if not _falling:
		return 0.0
	return maxf(FALL_TIME - _move_tween.get_total_elapsed_time(), 0.0)


## Instant relocation onto a tile (the teleport trap). Occupancy is handled by
## [method DungeonManager.teleport_actor]. A fall still being drawn is cut short.
func teleport_to(to_tile: Vector3i) -> void:
	if _falling:
		_move_tween.kill()
		_busy = false
		_falling = false
	tile = to_tile
	global_position = _dungeon.tile_to_world(to_tile)


# --------------------------------------------------------------------------
# Narrow bridges: falling, meeting, map DEN
# --------------------------------------------------------------------------


## The player has just changed floor in front of the rival — a fall, stairs, an elevator. The
## rival remembers WHERE it went and chases by its own means (see [method _pursue_level]). No
## cross-floor vision is needed: what is seen is the DEPARTURE.
func witness_player_level_change(from_tile: Vector3i, to_tile: Vector3i) -> void:
	if conduct.reaction_now(self) != GameEnums.RivalReaction.PURSUIT or conduct.is_asleep():
		return  # only a chase goes that far
	if not _can_see(from_tile):
		return
	_level_target = to_tile
	_level_pursuit = level_pursuit_turns


## One turn of chasing towards the player's floor. Returns true when the turn's action is
## spent (the rival jumped or took stairs); false when it still has to move, in which case the
## target tile has been set to the staircase to reach.
##
## Two ways down, only one of them free: stairs are taken without hesitation, while throwing
## yourself off an edge costs DEN — hence the roll on [member pursue_fall_chance], which is
## what the design doc's "may decide" comes down to.
func _pursue_level() -> bool:
	var going_down: bool = _level_target.y < tile.y
	if going_down:
		# You cannot throw yourself off from just anywhere: it takes an open EDGE to step over. A
		# guardrail (or a closed gateway) on that edge holds the rival back exactly as it holds
		# the player back.
		var brink := _open_drop_edge(_level_target)
		if brink != tile:
			var landing: Vector3i = _dungeon.layout.fall_landing(brink)
			# Only jump if it actually gets closer — do not overshoot the target floor.
			if landing.y >= _level_target.y:
				if randf() >= fall_pursuit_chance(tile.y - landing.y):
					return false  # it backs out this turn
				fall_down(brink)
				return true
	var link := _nearest_level_link(-1 if going_down else 1)
	if link == null:
		return false  # no way to reach that floor: it will move at random instead
	var approach: Vector3i = link.level_link_from()
	if tile == approach:
		# Stairs still have to be stepped into. An elevator has already done everything by being
		# stood on, so there is nothing more to do.
		if link.level_link_needs_step_in():
			return await _use_level_link(link)
		return false
	_target_tile = approach
	_has_target = true
	return false


## The most promising open edge to jump towards `toward`: a neighbouring tile over empty space,
## whose edge nothing bars (a GUARDRAIL protects it just as it protects the player), with floor
## somewhere below. Returns the current tile when no edge will do, and the rival stays on its
## floor. A bottomless hole is never picked — nobody jumps into one on purpose.
func _open_drop_edge(toward: Vector3i) -> Vector3i:
	var best := tile
	var best_score := 1 << 30
	for d in _dungeon.layout.NEIGHBOURS:
		var n: Vector3i = tile + d
		if _dungeon.is_edge_blocked(tile, n) or not _is_open_drop(n):
			continue
		var landing: Vector3i = _dungeon.layout.fall_landing(n)
		var score: int = absi(landing.x - toward.x) + absi(landing.z - toward.z)
		if score < best_score:
			best_score = score
			best = n
	return best


## Whether the tile `at` is open air over a floor a rival may land on. Not a wall or a bottomless
## hole, nor anything a mechanism bars; not water, at that level or further down, which no rival
## enters on foot; and not over a safe area.
func _is_open_drop(at: Vector3i) -> bool:
	if _dungeon.is_floor(at) or _dungeon.is_blocked_by_mechanism(at):
		return false
	if _dungeon.layout.is_open_water(at) or _dungeon.layout.drops_into_water(at):
		return false
	var landing: Vector3i = _dungeon.layout.fall_landing(at)
	return landing != at and not _dungeon.safe_areas.has(landing)


## The chance, THIS TURN, of jumping off to give chase, once the cost of the fall is weighed.
## Since the roll is repeated at every opportunity, this weighting is what keeps the chase from
## becoming a near-certainty after a handful of turns.
##
## Three regimes: a painless fall (1 height unit) holds nobody back; a fall that would
## devitalise the rival is ALWAYS refused — a rival does not kill itself over a chase, and it
## would hand the player a free elimination; in between, the appetite drops with the share of
## its remaining density the fall would cost.
##
## A group jumps together and every member takes the whole fall, so all of this is weighed on
## its WEAKEST member ([member den]): a group does not leave one of its own behind.
func fall_pursuit_chance(levels: int) -> float:
	var damage := _DungeonManager.fall_damage(levels)
	if damage <= 0:
		return pursue_fall_chance
	if damage >= den:
		return 0.0
	var risk := float(damage) / float(den)
	return pursue_fall_chance * pow(1.0 - risk, fall_prudence)


## The nearest link (Manhattan distance) to another floor going the right way and reachable
## from the rival's floor. `direction` is +1 to go up, -1 to go down.
##
## Generic: stairs, an elevator, or any future mechanism implementing [DungeonMechanism]'s
## floor-change interface.
func _nearest_level_link(direction: int) -> Node:
	var best: Node = null
	var best_dist := 1 << 30
	for m in _dungeon.get_children():
		if not m.has_method("has_level_link") or not m.has_level_link():
			continue
		var from: Vector3i = m.level_link_from()
		var to: Vector3i = m.level_link_to()
		if from.y != tile.y or signi(to.y - from.y) != direction:
			continue
		if not _dungeon.is_floor(from) or _dungeon.safe_areas.has(to):
			continue
		var d: Vector3i = (from - tile).abs()
		var dist: int = d.x + d.z
		if dist < best_dist:
			best_dist = dist
			best = m
	return best


## Takes the `link` from the current tile — a staircase to climb, and so on. Returns false when
## the destination is not walkable, or is occupied. The player standing there is contact: an
## encounter, the group keeping its tile, and the turn's action is spent.
func _use_level_link(link) -> bool:
	var dest: Vector3i = link.level_link_to()
	if not _dungeon.is_floor(dest) or _dungeon.occupant_at(dest) != null:
		return false
	if dest == _dungeon.player_tile():
		if conduct.may_touch(self, _has_target):
			_dungeon.request_encounter(self, true)
		return true
	_dungeon.release(tile)
	_dungeon.reserve(dest, self)
	await _step_to(dest)
	if _dungeon == null:
		return true  # dissolved in the meantime
	_dungeon.notify_entered(dest, self)
	return true


## A fall from `from_tile`, chosen or not: lands on the floor below and takes the damage. Into
## water, it surfaces on that water's emerge tile, as the player does. Returns false when the
## rival is devitalised by it, and therefore dissolved.
func fall_down(from_tile: Vector3i) -> bool:
	if not _dungeon.layout.has_drop(from_tile):
		# A bottomless hole (a level-design mistake): the rival vanishes into it, the way the duo
		# would be devitalised. Otherwise nothing below means no fall is possible.
		if _dungeon.layout.is_bottomless(from_tile):
			queue_free()
			return false
		return true
	var landing: Vector3i = _dungeon.layout.fall_end(from_tile)
	return drop_to(landing, from_tile.y - landing.y, _dungeon.layout.drops_into_water(from_tile))


## Puts the rival on `target` at the end of a fall of `levels` floors and applies the damage.
## When `target` is occupied it lands on the nearest free tile instead: the one-occupant-per-
## tile invariant holds across the whole grid, and a fall is no reason to bend it. Returns
## false when the fall devitalises it.
##
## Whoever survives a fall that ends on the duo meets it ([method meet_duo]), unless a trap on the
## tile carries the group away first.
##
## `into_water`: `target` is the surface of water, which adds no damage; the rival comes back up
## on that water's emerge tile instead, or the nearest free one to it, under the same rule.
func drop_to(target: Vector3i, levels: int, into_water := false) -> bool:
	var dest: Vector3i
	if into_water:
		dest = _dungeon.emerge_destination(target, tile)
	else:
		dest = _dungeon.tile_search.free_tile_near(target)
	_dungeon.release(tile)
	_dungeon.reserve(dest, self)
	tile = dest
	# The tile changes at once, because the caller needs the result within the current turn, but
	# the descent is ANIMATED: without that the rival vanishes off the plank and reappears below,
	# and you never see that it fell.
	_busy = true
	_falling = true
	_move_tween = create_tween()
	_move_tween.tween_property(self, "global_position", _dungeon.tile_to_world(target), FALL_TIME)
	if dest != target:
		var end: Vector3 = _dungeon.tile_to_world(dest)
		_move_tween.tween_callback(func() -> void: global_position = end)
	_move_tween.finished.connect(
		func() -> void:
			_busy = false
			_falling = false
	)
	if not apply_map_damage(_DungeonManager.fall_damage(levels)):
		return false
	_dungeon.notify_entered(dest, self)
	if tile == dest:
		meet_duo()
	return true


## The group has ended up on `tile` by something else than a step of its own: a fall, a teleport
## trap, a lift. The player occupies no tile, so it may be theirs: that is an encounter (or, on a
## plank, a fall for both), whatever the group's conduct, since it did not choose to. Only a torment
## veil holds it off.
func meet_duo() -> void:
	if _dungeon == null or not _dungeon.is_duo_on(tile) or is_held_off():
		return
	_make_contact(tile)


## Contact with the duo, on the tile `at` where it stands: an encounter or, on a plank, a fall for
## both, per the design doc.
func _make_contact(at: Vector3i) -> void:
	if _dungeon.is_narrow_bridge(at):
		_dungeon.request_bridge_collision(self, at)
	else:
		_dungeon.request_encounter(self, true)


## Applies damage taken ON THE MAP, from a fall or from poison. It is the whole group's, so
## EVERY member takes the full amount. The remaining DEN carries into the encounter that follows; a
## member at 0 is devitalised where it stands and dissolved, with NO encounter, per the design doc,
## and the group is gone once none is left. Returns true when the group survives.
##
## A devitalisation ON THE MAP does NOT count as an encounter devitalisation: it feeds neither
## the FDE counter nor PSY (design decision, 2026-08-12). `GameSession.register_encounter_end`
## is deliberately not called here.
func apply_map_damage(amount: int) -> bool:
	for m in members:
		m.den = maxi(m.den - amount, 0)
	return _drop_dissolved()


## Forgets the members down to 0 DEN, and removes the group from the dungeon once nobody is
## left. Returns true when the group survives.
func _drop_dissolved() -> bool:
	members = members.filter(func(m): return not m.is_dissolved())
	if members.is_empty():
		remove_from_dungeon()
		return false
	species_id = members[0].species_id
	return true


# --------------------------------------------------------------------------
# Encounters: what the group takes in, and what it comes back with
# --------------------------------------------------------------------------


## The varieties the encounter is built from, one per member, in order.
func encounter_species() -> Array:
	return members.map(func(m): return m.species_id)


## The state each member enters the encounter with, parallel to [method encounter_species].
##
## An afflicted group hands its [member affliction] to every member, the object itself: what the
## encounter spends of it (poison turns, disarray moves) is spent on the map as well.
func encounter_states() -> Array:
	var states: Array = members.map(func(m): return m.encounter_state())
	if affliction.is_afflicted():
		for state in states:
			state["affliction"] = affliction
	return states


## Writes back how the encounter left the group. `report` is
## [method EncounterManager.rival_report], parallel to [member members].
##
## A dissolved member is gone. A PACIFIED member is gone too — a provisional reading: the design
## doc does not say yet what a rival talked out of an encounter does on the map. Everyone else —
## still in the encounter at its end, or fled from it — carries on in the group with the DEN and
## ETH it came out with. Returns true when anyone is left.
func take_encounter_report(report: Array) -> bool:
	if report.size() != members.size():
		push_warning(
			"[RivalBehavior] report for %d rivals, group of %d." % [report.size(), members.size()]
		)
		return true
	for i in members.size():
		var entry: Dictionary = report[i]
		var member = members[i]
		member.take_encounter_state(entry)
		conduct.awake = true  # nobody sleeps through an encounter
		if entry.get("outcome", &"") in [&"dissolved", &"pacified"]:
			member.den = 0
	return _drop_dissolved()


## The group has just come out of an encounter and stays put for `turns` turns: it neither
## moves, nor chases, nor starts an encounter by walking into the player. Without it, a group
## still standing next to the duo would open the next encounter on the very next turn. The
## player can still walk into it.
##
## It also loses track of the player — its memory, and any chase to another floor.
func rest(turns: int) -> void:
	_rest = maxi(turns, 0)
	_has_target = false
	_memory = 0
	_level_pursuit = 0


func is_resting() -> bool:
	return _rest > 0


## The group gives up the duo for `turns` turns and walks away from it (design doc, "Rivals": under
## the first PSY rung, a group fled from may go away for a while). Like [method rest], it loses
## track of the player; unlike it, it moves. It ends any rest: the two are alternatives.
func withdraw(turns: int) -> void:
	rest(0)
	_withdraw = maxi(turns, 0)


func is_withdrawing() -> bool:
	return _withdraw > 0


## Spends a turn of rest or of withdrawal, if one is under way, and says whether it did: then the
## group does nothing else this turn.
func _pauses(player_tile: Vector3i) -> bool:
	if _rest > 0:
		_rest -= 1
		return true
	if _withdraw > 0:
		_withdraw -= 1
		if _acts_this_turn():
			await _step_away_from(player_tile)
		return true
	return false


func _step_away_from(player_tile: Vector3i) -> void:
	var dir := dir_away_from(player_tile)
	if dir == Vector3i.ZERO:
		return
	var next := tile + dir
	if _dungeon.move_occupant(tile, next, self):
		await _step_to(next)
		if _dungeon == null:
			return
		_dungeon.notify_entered(next, self)


## The step that takes the group farther from `player_tile` (Manhattan distance on its floor), the
## larger gain first, or ZERO when every way out brings it closer or is barred. Never onto the
## player, a plank, stairs, a teleport gate or into a safe area: walking away should not look like
## anything else.
func dir_away_from(player_tile: Vector3i) -> Vector3i:
	var here := flat_distance(tile, player_tile)
	var best := Vector3i.ZERO
	var best_gain := 0
	for d in _dungeon.layout.NEIGHBOURS:
		var next: Vector3i = tile + d
		var gain := flat_distance(next, player_tile) - here
		if gain <= best_gain or next == player_tile:
			continue
		if _dungeon.is_narrow_bridge(next) or _dungeon.stairs_at(next) != null:
			continue
		if Gateway.teleport_gate_between(_dungeon, tile, next) != null:
			continue
		if not _dungeon.can_step(tile, next) or not _dungeon.safe_areas.rival_may_enter(next):
			continue
		best = d
		best_gain = gain
	return best


static func flat_distance(a: Vector3i, b: Vector3i) -> int:
	if a.y != b.y:
		return 1 << 20
	return absi(a.x - b.x) + absi(a.z - b.z)


## The group leaves the grid for good — devitalised outside an encounter, or gone after the duo
## ran away. Neither counts as an encounter devitalisation.
func remove_from_dungeon() -> void:
	if _dungeon == null:
		return
	_dungeon.release(tile)
	_dungeon.unregister_rival(self)
	_dungeon = null  # keeps _exit_tree from unregistering a second time
	queue_free()


## Two rivals meet on a plank: both fall, per the design doc — the occupant onto the tile
## below, the newcomer onto one adjacent to it.
func _collide_with_rival(tile: Vector3i, other: Node) -> void:
	if not _dungeon.layout.has_drop(tile):
		return  # nothing empty under this plank: nobody falls
	var landing: Vector3i = _dungeon.layout.fall_end(tile)
	var levels: int = tile.y - landing.y
	var water: bool = _dungeon.layout.drops_into_water(tile)
	if other.has_method("drop_to"):
		other.drop_to(landing, levels, water)
	if water:
		drop_to(landing, levels, true)  # the emerge tile is now taken: the nearest free one
	else:
		drop_to(_dungeon.tile_search.free_tile_near(landing), levels)


## End of turn: poison takes its DEN off EVERY member, as it does off both characters of the duo,
## and may dissolve the group. A group that made contact this turn is charged here, before its
## encounter opens on what is left; the encounter then spends the turns that remain.
func on_turn_elapsed() -> void:
	var dmg := affliction.tick_poison()
	if dmg > 0:
		apply_map_damage(dmg)


func _exit_tree() -> void:
	if _dungeon:
		_dungeon.release(tile)
		_dungeon.unregister_rival(self)
