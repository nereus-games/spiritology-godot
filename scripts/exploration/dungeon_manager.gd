## A dungeon's logical grid: walkable tiles, occupancy, turns, rivals.
##
## The source of truth for navigation — not physics raycasts scattered around, the way the
## Unity prototype did it. The player and the rivals ASK this manager instead of probing the
## scene. A tile is a [Vector3i] (x, level y, z); world position is tile * TILE_SIZE.
##
## Exploration is turn-based: a player step calls [method advance_turn], which makes the
## rivals play. (Whether turning in place costs a turn would be wired in here — the design
## doc does not settle it, and the prototype counted it as a turn.)
##
## Found by the player and the rivals through the "dungeon" group.
##
## SCALE: 1 Godot unit = 1 metre. A tile — and so a wall block — is 1 m³, and the characters
## are small (eyes at [constant EYE_HEIGHT]), so a one-tile wall hides the view completely. A
## tile (x, y, z) spans from its FLOOR, at y * TILE_SIZE, up to one TILE_SIZE above it.
## [method tile_to_world] returns that floor: the point an actor stands on, and the origin
## mechanisms place their visuals against.
extends Node3D

const DungeonRenderer := preload("res://scripts/exploration/dungeon_renderer.gd")
const SafeAreas := preload("res://scripts/exploration/safe_areas.gd")
const Scouting := preload("res://scripts/exploration/scouting.gd")
const DungeonLayout := preload("res://scripts/exploration/dungeon_layout.gd")
const TileSearch := preload("res://scripts/exploration/tile_search.gd")
const DungeonSight := preload("res://scripts/exploration/dungeon_sight.gd")

## Tile size in world units (metres). A wall block is 1 m x 1 m x 1 m.
const TILE_SIZE := 1.0

## Eye height of a character, in metres. Below the height of a wall, so you never see over
## one. Applied by the player's camera rig (see `player.tscn`).
const EYE_HEIGHT := 0.6

## Thickness of a floor slab (which is also the ceiling of the tile below). Non-zero but
## thin: under an upper storey there is still TILE_SIZE - FLOOR_THICKNESS of headroom, plenty
## for a character about [constant EYE_HEIGHT] tall. A storey's floor is therefore NOT a solid
## block — you can walk under it wherever that level has a floor of its own.
##
## A slab is only laid where the floor overhangs EMPTY space or a walkable storey: above a
## wall block, the top face of the wall serves as the floor ("Walls + Decors" in the design
## doc: a wall can be stacked or serve as ground on the floor above it). That avoids doubling
## up the geometry and keeps level design lighter.
const FLOOR_THICKNESS := 0.1

## Thickness of anything sitting ON the edge between two tiles rather than on a tile — a
## [Gateway] or a guardrail. It occupies no tile, and stays thin enough for an actor to stand
## on either side.
const EDGE_THICKNESS := 0.1


## Damage taken from falling `levels` height units.
##
## From the design doc ("Mechanisms + Heights"): when jumping down 2+ height units, both
## player characters get 10 damage, plus 5 damage per additional height unit. A fall of a
## SINGLE unit therefore costs nothing. It is a shared dungeon rule — rivals take it too.
static func fall_damage(levels: int) -> int:
	if levels < 2:
		return 0
	return 10 + 5 * (levels - 2)


signal turn_advanced(turn: int)
## Emitted when a move lands on a tile held by an opposing individual.
signal encounter_requested(rival: Node, initiated_by_rival: bool)

## An agent of the Coal Vetch has reached the player, or the player walked into it. What follows
## is the exploration scene's to say ([method Exploration._on_agent_caught_player]).
signal agent_caught_player(agent: Node)

## The player chooses to leave the dungeon from the exit on `tile`.
signal exit_requested(tile: Vector3i)

## A rival steps onto the narrow-bridge tile the player is on: both fall.
signal bridge_collision(rival: Node, tile: Vector3i)

## A one-off message for the player (the outcome of a dieverting; later on a sprung trap, an
## object found). Mechanisms post it through [method post_message] and the HUD shows it — a
## mechanism has no business knowing about the UI.
signal message_posted(text: String)

var turn_count := 0

## An action's turn waiting for the step under way to end, see [method pass_turn].
var _turn_owed := false

## What level design lays down and the game does not change — floor, holes, pits, the walls
## the grid implies, entrance and exits. A member for the same reason.
var layout = DungeonLayout.new(self)

## The safe areas level design declared, and what keeps rivals out of them. A member rather than
## methods of this manager, which is big enough already.
var safe_areas = SafeAreas.new(self)

## The watch of Static Camouflage: rival groups shown one at a time, and the choice to take one on.
var scouting = Scouting.new(self)

## Looking for tiles — a free one nearby, the ones within walking reach, a random one.
var tile_search = TileSearch.new(self)

## What the player can see: the dark, the light, the rivals heard but not seen.
var sight = DungeonSight.new(self)

## The dungeon's level-design configuration — which rival groups appear, where and when. Null
## for a room built by hand with no such rules, as most test scenarios are.
var config: DungeonConfig

## The plan of the map files the dungeon was built from (`dungeon_plan.gd`): its zones and its
## `rules.cfg`, which the entry rules and the events read. Null for a dungeon built by code.
var plan = null

## What this visit is and what has been drawn so far, kept between visits by `dungeon_state.gd`:
## `number` (1 for the first visit), `traps` (the traps drawn at entry, `{tile, type}`),
## `traps_drawn`, `decor_drawn` and `populated` (whether the initial rival spawns have happened).
var visit: Dictionary = {"number": 1}

## The Coal Vetch's director for this visit (`coal_vetch.gd`), or null. Its bribe count is kept
## between visits.
var coal_vetch = null

# Occupancy: tile:Vector3i -> Node (a rival). The player does NOT occupy a tile — stepping
# onto an occupied one starts an encounter instead.
var _occupants: Dictionary = {}

# Mechanisms per tile: tile:Vector3i -> Array of mechanisms. Several can share one tile.
# Registered by the mechanism nodes themselves at boot.
var _mechanisms: Dictionary = {}

# EDGE mechanisms (gateways): on no tile at all, but on the boundary between two neighbouring
# tiles. Canonical [method edge_key] -> Array of mechanisms.
var _edge_mechanisms: Dictionary = {}

## How far (metres) a pit slab sits below the normal floor level.
const PIT_DEPTH := 1.2

## How far (metres) a water surface lies below the floor around it: enough to read as a shore, and
## to keep a plank laid over it from sharing a plane with it, not enough to look like a pit.
const WATER_SURFACE_DROP := 0.04

var _player: Node3D
var _rivals: Array[Node] = []

# Trap reveals waiting for the next reveal phase: {count, from} each.
var _reveal_requests: Array[Dictionary] = []


func _ready() -> void:
	add_to_group("dungeon")


# --------------------------------------------------------------------------
# World <-> grid conversions
# --------------------------------------------------------------------------


func world_to_tile(pos: Vector3) -> Vector3i:
	return Vector3i(roundi(pos.x / TILE_SIZE), roundi(pos.y / TILE_SIZE), roundi(pos.z / TILE_SIZE))


## World point at the tile's FLOOR, centred: where an actor's feet go. The tile's volume runs
## from there up to [constant TILE_SIZE] above.
func tile_to_world(tile: Vector3i) -> Vector3:
	return Vector3(tile.x, tile.y, tile.z) * TILE_SIZE


# --------------------------------------------------------------------------
# Walkability & occupancy
# --------------------------------------------------------------------------


func is_floor(tile: Vector3i) -> bool:
	return layout.is_floor(tile)


## Says NOTHING about gateways, which block an edge rather than a tile — for an actual step,
## go through [method can_step].
func is_walkable(tile: Vector3i) -> bool:
	return layout.is_floor(tile) and not _occupants.has(tile) and not is_blocked_by_mechanism(tile)


## Whether a step from `from_tile` to a neighbouring `to_tile` is possible: the destination is
## walkable AND the edge between them is not blocked by a closed gateway.
func can_step(from_tile: Vector3i, to_tile: Vector3i) -> bool:
	return is_walkable(to_tile) and not is_edge_blocked(from_tile, to_tile)


## The staircase on `tile`, recognised by exposing `stairs_destination`, or null.
func stairs_at(tile: Vector3i) -> Node:
	for m in mechanisms_at(tile):
		if m.has_method("stairs_destination"):
			return m
	return null


## Whether a mechanism on the tile forbids passage. Independent of occupancy.
func is_blocked_by_mechanism(tile: Vector3i) -> bool:
	for m in mechanisms_at(tile):
		if m.blocks_walk():
			return true
	return false


func occupant_at(tile: Vector3i) -> Node:
	return _occupants.get(tile)


func reserve(tile: Vector3i, who: Node) -> bool:
	if not layout.is_floor(tile) or _occupants.has(tile):
		return false
	_occupants[tile] = who
	return true


func release(tile: Vector3i) -> void:
	_occupants.erase(tile)


func move_occupant(from_tile: Vector3i, to_tile: Vector3i, who: Node) -> bool:
	if not can_step(from_tile, to_tile):
		return false
	_occupants.erase(from_tile)
	_occupants[to_tile] = who
	return true


# --------------------------------------------------------------------------
# Water
# --------------------------------------------------------------------------


## Where an actor that has fallen into the water of the tile `water` comes back up: the emerge tile
## of that body of water, or the nearest free tile to it when somebody stands there. `fallback`
## — the tile the actor fell from — when level design declared no usable emerge tile, which the
## validator reports as an error (`WATER_NO_EMERGE`): the actor then stays put rather than
## vanishing.
func emerge_destination(water: Vector3i, fallback: Vector3i) -> Vector3i:
	if not layout.has_emerge_tile_of(water) or not is_floor(layout.emerge_tile_of(water)):
		push_warning(
			"[DungeonManager] fell into water, but there is no emerge tile to come back up on."
		)
		return fallback
	return tile_search.free_tile_near(layout.emerge_tile_of(water))


# --------------------------------------------------------------------------
# Actors & turns
# --------------------------------------------------------------------------


func register_player(player: Node3D) -> void:
	_player = player


func player_tile() -> Vector3i:
	return world_to_tile(_player.global_position) if _player else Vector3i.ZERO


## Whether the duo stands on `tile`, or is a step away from it on its way there. Not while a lift
## carries it: its arrival settles who it meets (see `elevator.gd`).
func is_duo_on(tile: Vector3i) -> bool:
	return (
		is_instance_valid(_player) and _player.tile == tile and not _player.is_held_by(&"elevator")
	)


## The way the player faces, as a tile delta; ZERO without a player that faces any.
func player_facing() -> Vector3i:
	if _player == null or not _player.has_method("facing_delta"):
		return Vector3i.ZERO
	return _player.facing_delta()


## For mechanisms that only apply to the player — chest loot, dieverting.
func is_player(who: Node) -> bool:
	return who != null and who == _player


## Whether the rivals cannot see the player (fog mantel). Consulted by rival detection.
func rivals_ignore_player() -> bool:
	return (
		is_instance_valid(_player)
		and _player.has_method("is_hidden_from_rivals")
		and _player.is_hidden_from_rivals()
	)


## Whether a torment veil keeps the rivals from pursuing the player or starting an encounter.
func is_player_veiled() -> bool:
	return _player != null and _player.has_method("is_veiled") and _player.is_veiled()


func register_rival(rival: Node) -> void:
	if rival in _rivals:
		return
	_rivals.append(rival)
	reserve(world_to_tile(rival.global_position), rival)
	refresh_sight()


func unregister_rival(rival: Node) -> void:
	_rivals.erase(rival)


## Advances one turn, in the design doc's order: the player has acted; then the REVEAL of
## dungeon mechanisms (traps) requested since the last turn; then every rival plays; then the
## mechanisms activate (and afflictions such as poison elapse). The single integration point of
## the turn model, called by the player after a successful step.
func advance_turn() -> void:
	turn_count += 1
	turn_advanced.emit(turn_count)
	run_reveal_phase()
	var ptile := player_tile()
	for rival in _rivals.duplicate():
		if is_instance_valid(rival) and rival.has_method("take_turn"):
			rival.take_turn(ptile)
	# Ticked mechanisms (automated gateways and the like), on tiles and on edges alike.
	for dict in [_mechanisms, _edge_mechanisms]:
		for arr in dict.values():
			for m in arr:
				if is_instance_valid(m):
					m.on_turn(turn_count)
	# Per-actor lingering effects (poison), after the rivals have played.
	_tick_actor_afflictions()
	# Sight last: Meditate's reveal runs down by this move, then the rivals are shown or hidden
	# where they now stand, and a rival that has come within earshot is announced.
	sight.on_move()
	refresh_sight()
	var heard: String = sight.heard_message()
	if heard != "":
		post_message(heard)
	if _turn_owed:
		_turn_owed = false
		advance_turn()


## The turn of an action other than a move. During a step (an object used from the pause menu,
## opened in the middle of one) it waits for the step's own turn, and follows it.
func pass_turn() -> void:
	if _player != null and _player.has_method("is_at_rest") and not _player.is_at_rest():
		_turn_owed = true
		return
	advance_turn()


## Shows or hides every rival according to [member sight]. A hidden rival keeps playing; it is
## only not drawn. Called whenever something that sight depends on has changed.
func refresh_sight() -> void:
	if _player == null:
		return
	for rival in _rivals:
		if is_instance_valid(rival):
			rival.visible = sight.rival_visible(rival)
	sight.update_marks()


## Meditate in the dark: shows every rival for the next few moves.
func reveal_rivals() -> void:
	sight.reveal_rivals()
	refresh_sight()


## Asks for the `count` closest unrevealed traps to `from_tile` to be revealed in the next
## reveal phase ([method run_reveal_phase]). The way talents and abilities reveal traps: they
## ask, and the turn model decides when it happens.
func request_trap_reveal(count: int, from_tile: Vector3i) -> void:
	_reveal_requests.append({"count": count, "from": from_tile})


## The same for EVERY unrevealed trap within `tiles` of `from_tile` on its floor, counted in steps
## (Manhattan).
func request_trap_reveal_within(tiles: int, from_tile: Vector3i) -> void:
	_reveal_requests.append({"count": _mechanisms.size(), "from": from_tile, "within": tiles})


## The reveal phase: resolves every pending [method request_trap_reveal], in order, and returns
## the traps that came to light. Called by [method advance_turn] after the player and before the
## rivals; also called directly on entering a level, so that what Reveal Traps shows is on the
## map from the first step rather than from the second.
func run_reveal_phase() -> Array:
	var revealed: Array = []
	var requests := _reveal_requests.duplicate()
	_reveal_requests.clear()
	for req in requests:
		revealed.append_array(_reveal_nearest_traps(req.count, req.from, req.get("within", -1)))
	if not revealed.is_empty():
		post_message(tr("UI_TRAPS_REVEALED") % revealed.size())
	return revealed


## Reveals the `count` closest traps to `from_tile` that are not known yet, and returns them.
## Closest in a straight line, floors included; ties go to the lower tile, which keeps the
## choice deterministic. With `within` 0 or more, only those that many steps away or less, on the
## same floor.
func _reveal_nearest_traps(count: int, from_tile: Vector3i, within := -1) -> Array:
	var candidates: Array = []
	for tile in _mechanisms:
		var gap: Vector3i = (tile - from_tile).abs()
		if within >= 0 and (gap.y != 0 or gap.x + gap.z > within):
			continue
		for m in _mechanisms[tile]:
			if is_instance_valid(m) and m.is_floor_trap() and not m.revealed:
				var d: Vector3i = tile - from_tile
				candidates.append({"m": m, "tile": tile, "dist": d.x * d.x + d.y * d.y + d.z * d.z})
	candidates.sort_custom(_closer)
	var out: Array = []
	for candidate in candidates.slice(0, maxi(count, 0)):
		candidate.m.reveal()
		out.append(candidate.m)
	return out


## Reveals the ONE hidden chest or trap closest to `from_tile`, at once, and returns it (null when
## nothing is hidden). What Trick to Reveal does at the end of an effective dialogue.
##
## The design doc says "a chest or trap that hadn't been revealed yet" and no more, so: the
## closest one, chests and floor traps alike, as Reveal Traps picks its traps, ties to the lower
## tile. An opened chest and a spent trap are not candidates: nothing is left to find there.
## Immediate rather than queued for the reveal phase, because no player turn is passing: the
## encounter is.
func reveal_nearest_hidden(from_tile: Vector3i) -> Node:
	var candidates: Array = []
	for tile in _mechanisms:
		for m in _mechanisms[tile]:
			if not is_instance_valid(m) or not m.has_method("reveal") or not ("revealed" in m):
				continue
			if m.revealed or m.is_spent():
				continue
			var d: Vector3i = tile - from_tile
			candidates.append({"m": m, "tile": tile, "dist": d.x * d.x + d.y * d.y + d.z * d.z})
	if candidates.is_empty():
		return null
	candidates.sort_custom(_closer)
	var found: Node = candidates[0].m
	found.reveal()
	post_message(tr("UI_TRAP_REVEALED" if found.is_floor_trap() else "UI_CHEST_REVEALED"))
	return found


static func _closer(a: Dictionary, b: Dictionary) -> bool:
	if a.dist != b.dist:
		return a.dist < b.dist
	var ta: Vector3i = a.tile
	var tb: Vector3i = b.tile
	return [ta.x, ta.y, ta.z] < [tb.x, tb.y, tb.z]


## Elapses the player's and the rivals' afflictions. Each actor applies its own effect
## (poison hits DEN), which keeps the manager decoupled from them.
func _tick_actor_afflictions() -> void:
	if is_instance_valid(_player) and _player.has_method("on_turn_elapsed"):
		_player.on_turn_elapsed()
	for rival in _rivals.duplicate():
		if is_instance_valid(rival) and rival.has_method("on_turn_elapsed"):
			rival.on_turn_elapsed()


## Posts a feedback message for the player. The text is expected to be ALREADY translated.
func post_message(text: String) -> void:
	message_posted.emit(text)


## An agent of the Coal Vetch is no group of spirimonsters, so meeting one opens no encounter.
func request_encounter(rival: Node, initiated_by_rival: bool) -> void:
	if _is_agent(rival):
		agent_caught_player.emit(rival)
		return
	sight.note_seen(rival)
	encounter_requested.emit(rival, initiated_by_rival)


## An agent has met the player — on its own move, see [method request_encounter] for the player's.
func agent_reached_player(agent: Node) -> void:
	agent_caught_player.emit(agent)


## Two characters meet on the SAME narrow-bridge tile: both fall, per the design doc. The
## player-versus-rival case is arbitrated by `exploration.gd`, which drives the player's
## crossing.
func request_bridge_collision(rival: Node, tile: Vector3i) -> void:
	bridge_collision.emit(rival, tile)


## Registered rival GROUPS, as a copy — the caller is free to dissolve some while iterating. The
## Coal Vetch's agents are registered too (they take turns and occupy tiles) but are no groups:
## see [method agents].
func rivals() -> Array[Node]:
	var out: Array[Node] = []
	for r in _rivals:
		if not _is_agent(r):
			out.append(r)
	return out


## The Coal Vetch's agents on the map, as a copy.
func agents() -> Array[Node]:
	var out: Array[Node] = []
	for r in _rivals:
		if _is_agent(r):
			out.append(r)
	return out


func _is_agent(who: Node) -> bool:
	return is_instance_valid(who) and who.has_method("is_coal_vetch_agent")


## An actor has CHANGED FLOOR — a fall, stairs, tomorrow an elevator or anything else. The
## rivals that saw it leave can then chase it by their own means.
##
## The single broadcast point: any mechanism that moves the player between floors goes through
## here rather than notifying the rivals itself.
func notify_level_change(who: Node, from_tile: Vector3i, to_tile: Vector3i) -> void:
	if not is_player(who):
		return
	for rival in _rivals.duplicate():
		if is_instance_valid(rival) and rival.has_method("witness_player_level_change"):
			rival.witness_player_level_change(from_tile, to_tile)


## A mechanism made a noise at `tile` — a trap that springs, a die that rolls, a lift: the rivals
## within earshot hear it, which wakes the sleepers.
func make_noise(tile: Vector3i) -> void:
	for rival in rivals():
		rival.hear_noise(tile)


## Whether the tile is a narrow bridge, recognised by a mechanism exposing the balance test.
func is_narrow_bridge(tile: Vector3i) -> bool:
	for m in mechanisms_at(tile):
		if m.has_method("engage") and m.has_method("direction"):
			return true
	return false


# --------------------------------------------------------------------------
# Dungeon mechanisms (traps, gateways, special floors)
# --------------------------------------------------------------------------


## Registers a mechanism on a tile. Called by the mechanism node itself at boot.
func register_mechanism(tile: Vector3i, mechanism: Node) -> void:
	var arr: Array = _mechanisms.get(tile, [])
	if mechanism not in arr:
		arr.append(mechanism)
	_mechanisms[tile] = arr


func unregister_mechanism(tile: Vector3i, mechanism: Node) -> void:
	var arr: Array = _mechanisms.get(tile, [])
	arr.erase(mechanism)
	if arr.is_empty():
		_mechanisms.erase(tile)
	else:
		_mechanisms[tile] = arr


func mechanisms_at(tile: Vector3i) -> Array:
	return _mechanisms.get(tile, [])


# --------------------------------------------------------------------------
# Edge mechanisms (gateways) — between tiles, not on one
# --------------------------------------------------------------------------


## Canonical key for the edge between two neighbouring tiles: order-independent, so the same
## from either side. Vector4i(x, y, z, axis), where (x, y, z) is the lower of the two tiles
## along that axis and axis is 0 for an X boundary, 1 for a Z one.
static func edge_key(from_tile: Vector3i, to_tile: Vector3i) -> Vector4i:
	var lo := from_tile
	var d := to_tile - from_tile
	if d.x + d.z < 0:
		lo = to_tile
		d = -d
	var axis := 0 if d.x != 0 else 1
	return Vector4i(lo.x, lo.y, lo.z, axis)


## Registers a mechanism on the edge between two tiles. Called by the node itself at boot.
func register_edge_mechanism(from_tile: Vector3i, to_tile: Vector3i, mechanism: Node) -> void:
	var key := edge_key(from_tile, to_tile)
	var arr: Array = _edge_mechanisms.get(key, [])
	if mechanism not in arr:
		arr.append(mechanism)
	_edge_mechanisms[key] = arr


func unregister_edge_mechanism(from_tile: Vector3i, to_tile: Vector3i, mechanism: Node) -> void:
	var key := edge_key(from_tile, to_tile)
	var arr: Array = _edge_mechanisms.get(key, [])
	arr.erase(mechanism)
	if arr.is_empty():
		_edge_mechanisms.erase(key)
	else:
		_edge_mechanisms[key] = arr


func edge_mechanisms_between(from_tile: Vector3i, to_tile: Vector3i) -> Array:
	return _edge_mechanisms.get(edge_key(from_tile, to_tile), [])


## Whether the step from a tile to its neighbour is barred (closed gateway, guardrail).
## Symmetric.
func is_edge_blocked(from_tile: Vector3i, to_tile: Vector3i) -> bool:
	for m in edge_mechanisms_between(from_tile, to_tile):
		if m.blocks_walk():
			return true
	return _crosses_plank_sideways(from_tile, to_tile)


## A narrow bridge is crossed along its axis: a step onto one, or off one, from the side is barred
## like a wall. Without this, a bridge laid east-west could be walked across north-south, the
## balance test and all.
func _crosses_plank_sideways(from_tile: Vector3i, to_tile: Vector3i) -> bool:
	var delta := to_tile - from_tile
	for t in [from_tile, to_tile]:
		for m in mechanisms_at(t):
			if m.has_method("admits_step") and not m.admits_step(delta):
				return true
	return false


## Whether the edge is OPAQUE (a closed gateway). A guardrail bars the step but not the view.
func is_edge_opaque(from_tile: Vector3i, to_tile: Vector3i) -> bool:
	for m in edge_mechanisms_between(from_tile, to_tile):
		if m.blocks_sight():
			return true
	return false


## Tells a tile's mechanisms that an actor entered it — this is what springs traps. Called by
## the player and by the rivals once a step has logically gone through.
func notify_entered(tile: Vector3i, who: Node) -> void:
	for m in mechanisms_at(tile).duplicate():
		if is_instance_valid(m):
			m.on_enter(who)


## The contextual actions open to an actor standing on `from_tile` and looking at `facing`.
## Aggregates the on-tile actions of the mechanisms on `from_tile` (Dig), the adjacent actions
## of the mechanisms on the tile being looked at, `from_tile + facing` (Recycle, Examine), and
## those of the mechanisms sitting on the edge being looked at — a gateway can be opened or
## meditated at from either side. Consumed by the exploration action surface (the HUD).
##
## A zero `facing` means the player looks at nothing in particular (the view strays from the
## facing): only the on-tile actions are offered.
func actions_for(from_tile: Vector3i, facing: Vector3i, who: Node) -> Array:
	# While Static Camouflage's watch lasts, the choice between its groups is all there is.
	if scouting.active:
		return scouting.actions()
	var actions: Array = []
	for m in mechanisms_at(from_tile):
		actions.append_array(m.on_tile_actions(who))
		actions.append_array(m.on_facing_actions(who, facing))
	if facing == Vector3i.ZERO:
		return actions
	for m in edge_mechanisms_between(from_tile, from_tile + facing):
		actions.append_array(m.on_adjacent_actions(who, facing))
	# Whatever blocks sight blocks interaction: nothing BEHIND a closed gateway is actionable.
	# The gateway's own actions stay on offer, of course — it is the thing being acted on. Over
	# a guardrail, by contrast, you both see and act.
	if is_edge_opaque(from_tile, from_tile + facing):
		return actions
	for m in mechanisms_at(from_tile + facing):
		actions.append_array(m.on_adjacent_actions(who, facing))
	return actions


## The player interacts with the exit they stand on. Leaving is the exploration scene's business.
func request_exit(tile: Vector3i) -> void:
	if layout.is_exit(tile):
		exit_requested.emit(tile)


## Teleports an actor to a random free floor tile — the teleport trap. Returns the tile it
## landed on, unchanged when no destination was free. A rival never lands in a safe area.
func teleport_actor(who: Node) -> Vector3i:
	var from: Vector3i = who.tile
	return teleport_actor_to(who, tile_search.random_floor_tile(from, not is_player(who)))


## Teleports an actor to a SPECIFIC tile — a dungeon entrance or exit, a dieverting. Falls
## back to a free neighbouring tile when the destination is occupied, and keeps occupancy
## straight (rivals occupy their tile, the player does not). Returns the tile it landed on,
## unchanged when the destination is not walkable. Does NOT fire the destination's mechanisms:
## this is an instant relocation. A rival group that lands on the duo meets it.
func teleport_actor_to(who: Node, dest: Vector3i) -> Vector3i:
	var from: Vector3i = who.tile
	if not is_floor(dest):
		return from
	dest = tile_search.free_tile_near(dest)
	if dest == from:
		return from
	var occ := occupant_at(dest)
	if occ != null and occ != who:
		return from  # nothing free at the destination, and we will not evict anyone
	if _occupants.get(from) == who:
		_occupants.erase(from)
		_occupants[dest] = who
	if who.has_method("teleport_to"):
		who.teleport_to(dest)
	refresh_sight()
	if who.has_method("meet_duo"):
		who.meet_duo()
	return dest


# --------------------------------------------------------------------------
# Building the grid
# --------------------------------------------------------------------------


## Builds the visible geometry from the logical grid. The drawing itself lives in
## [DungeonRenderer]: this manager holds the MODEL, not the meshes.
func render_grid() -> void:
	# The layout remembers the walls for the mini-map, which redraws them every frame.
	DungeonRenderer.render_grid(self, layout.remember_walls())
