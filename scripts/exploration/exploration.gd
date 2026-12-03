## Root of the exploration scene: 3D, and persistent.
##
## Connects the [DungeonManager]'s encounter request to opening an encounter as an additive
## OVERLAY through [TransitionManager] — exploration is paused, and stays visible behind. When
## it ends, the group on the map takes back what the encounter left of it, and a duo that ran
## away lands a few tiles off.
extends Node3D

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const RivalSpawner := preload("res://scripts/exploration/rival_spawner.gd")
const DungeonLoader := preload("res://scripts/dungeon/dungeon_loader.gd")
const CoalVetch := preload("res://scripts/exploration/coal_vetch.gd")
const DungeonState := preload("res://scripts/exploration/dungeon_state.gd")

## How many traps Reveal Traps shows on entering a level.
const REVEAL_TRAPS_COUNT := 3

const WORLD_MAP := "res://scenes/ui/world_map.tscn"
## DEV: where leaving a test scenario goes, since it is on no map.
const SCENARIO_SELECT := "res://scenes/dev/scenario_select.tscn"

@onready var _dungeon: DungeonManager = $DungeonManager

var _pending_rival: Node
## Set once the duo is on its way out, by an exit or wiped out: no encounter opens any more. Unlike
## [member _left], a check's scene, which stays, keeps it.
var _leaving := false

## The duo is on its way out: nothing leaves twice.
var _left := false

## Makes rival groups appear, when the dungeon has spawn rules. Null otherwise.
var _spawner

## Brings the Coal Vetch's agents in, when the dungeon has any. Null otherwise.
var _vetch

# --- Real-time narrow-bridge driver (per tile, in both directions) ---
var _active_bridge  ## the bridge tile in progress, or null
var _bridge_dir: Vector3i  ## direction of travel, as a tile delta
var _bridge_from: Vector3i  ## the tile the current advance started from
var _bridge_balance  ## the crossing's balance model, carried from tile to tile
var _in_bridge := false  ## a crossing is under way
## Maximum camera roll (degrees) at full imbalance — this is what losing your footing looks
## like.
const BRIDGE_ROLL_DEG := 28.0


func _ready() -> void:
	_dungeon.encounter_requested.connect(_on_encounter_requested)
	_dungeon.bridge_collision.connect(_on_bridge_collision)
	_dungeon.turn_advanced.connect(_on_turn_advanced)
	_dungeon.agent_caught_player.connect(_on_agent_caught_player)
	_dungeon.exit_requested.connect(leave_by_exit)
	TransitionManager.encounter_finished.connect(_on_encounter_finished)
	GameSession.party_wiped.connect(_on_party_wiped)
	# Entering a dungeon fully restores the duo's ETH (the "Game Units" rule), and resets the
	# tracking of once-per-visit exploration abilities.
	GameSession.restore_party_eth()
	GameSession.reset_exploration_abilities()
	GameSession.begin_dungeon_visit()
	# DEV: builds the chosen test scenario (populating the grid and the session) and places the
	# player. Done LAST so that the state the scenario sets — objects, abilities marked as used —
	# is not wiped by the dungeon-entry logic above.
	var start: Vector3i
	# The scenarios extend towards +z, so the player starts facing it; a real dungeon says which
	# way its entrance faces.
	var yaw := PI
	var world := GameSession.current_dungeon != &""
	if world:
		# A visit from the world map keeps the session the game has built up; a test scenario sets
		# its own.
		var scenario := ScenarioCatalog.scenario_for(GameSession.current_dungeon)
		start = ScenarioCatalog.build(scenario, _dungeon, true)
	elif ScenarioCatalog.selected_dungeon != &"":
		var built: Dictionary = DungeonLoader.build(ScenarioCatalog.selected_dungeon, _dungeon)
		start = built["start"]
		yaw = built["yaw"]
	else:
		start = ScenarioCatalog.build(ScenarioCatalog.selected_id, _dungeon)
	# DEV: the player starts where they would enter the dungeon, which makes that tile the
	# entrance — and, per the design doc, an exit too. Mechanisms that send them back there, like
	# dieverting, then have a real destination instead of a random fallback.
	_dungeon.layout.set_entrance(start)
	# What an earlier visit left behind replaces what level design has just laid down, before
	# anything is drawn.
	var state: Dictionary = {}
	if world:
		state = GameSession.dungeon_states.get(String(GameSession.current_dungeon), {})
	var returning := not state.is_empty()
	if returning:
		DungeonState.restore(_dungeon, state, start)
	_dungeon.render_grid()  # builds the visible floor and walls from the logical grid
	var player := get_node_or_null("Player")
	if player != null and player.has_method("teleport_to"):
		player.teleport_to(start)
		# The player looks towards -z by default, at the wall behind them in a scenario. Turn
		# them towards the dungeon, body and yaw target alike.
		if player.has_method("set_start_yaw"):
			player.set_start_yaw(yaw)
	# Reveal Traps (razél): "when entering a dungeon level, reveals the position of the 3 closest
	# traps". Asked of the reveal phase, which is run at once so the map shows them from the start.
	if GameSession.party_has_talent(&"reveal_traps"):
		_dungeon.request_trap_reveal(REVEAL_TRAPS_COUNT, start)
		_dungeon.run_reveal_phase()
	# Rival groups appear last, once the player stands where they entered: no group may appear
	# on them or next to them.
	# Initial spawns happen on the first visit only: later ones find the groups that were left.
	# Waves resume either way.
	if _dungeon.config != null:
		_spawner = RivalSpawner.new(_dungeon.config, _dungeon)
		if not returning:
			_spawner.populate()
		if not _dungeon.config.coal_vetch_arrivals.is_empty():
			_vetch = CoalVetch.new(_dungeon.config, _dungeon)
			_vetch.populate()


func _on_encounter_requested(rival: Node, initiated_by_rival: bool) -> void:
	if _pending_rival != null or _leaving:
		return
	_pending_rival = rival
	# Opened once the turn is over, not in the middle of it: poison ticks after the rivals have
	# moved, and the encounter must start from the DEN it left — or not start at all, if it wiped
	# the duo out.
	_open_encounter.call_deferred(rival, initiated_by_rival)


func _open_encounter(rival: Node, initiated_by_rival: bool) -> void:
	if _leaving or not is_instance_valid(rival):
		_pending_rival = null
		return
	# An encounter breaks any stealth the player had: fog mantel, torment veil, a costume.
	var pl := get_tree().get_first_node_in_group("player")
	if pl != null and pl.has_method("clear_hidden"):
		pl.clear_hidden()
	# The whole group comes into the encounter, each member with its map state: its maximums are
	# LEVEL DESIGN, and damage taken while exploring — a fall — carries over.
	var ids: Array = rival.encounter_species()
	var states: Array = rival.encounter_states()
	print(
		(
			"[Exploration] Encounter with %s (rival-initiated=%s, map state=%s)."
			% [ids, initiated_by_rival, states]
		)
	)
	TransitionManager.open_encounter(
		_player_duo(), ids, {}, states, Callable(self, "_reveal_for_encounter")
	)


## What an encounter's talents can do to this map: reveal the hidden chest or trap closest to
## the player. See [method DungeonManager.reveal_nearest_hidden].
func _reveal_for_encounter() -> bool:
	var player := get_node_or_null("Player")
	if player == null:
		return false
	return _dungeon.reveal_nearest_hidden(player.tile) != null


## `rivals` is the encounter's report on each member of the group, in order.
##
## Every encounter ends back here — the one exception being a devitalised duo, which
## [method _on_party_wiped] then takes out of the dungeon.
func _on_encounter_finished(result: StringName, rivals: Array) -> void:
	print("[Exploration] Encounter over: %s." % result)
	# The FDE counter is NOT updated here: the encounter UI already does it when the encounter
	# ends, where it can see every rival. Doing it here as well counted each victory twice.
	var group: Node = _pending_rival if is_instance_valid(_pending_rival) else null
	_pending_rival = null
	# The group takes back what the encounter left of it, and is gone if that is nobody.
	if group != null and not rivals.is_empty() and not group.take_encounter_report(rivals):
		group = null
	var balance := BalanceData.current()
	if result == &"fled":
		_run_away(group)
	elif group != null:
		group.rest(balance.rival_rest_turns)
	# If the whole duo is devitalised, this restores DEN to 1 each and emits party_wiped, which
	# runs _on_party_wiped to take the duo out of the dungeon.
	GameSession.resolve_party_wipe()


## The duo ran away: it lands 3 to 5 walkable steps from where the encounter took place. The
## rivals still in the encounter stay on the group's tile, and rest like after any other
## encounter.
##
## Above the first PSY rung ([method GameSession.psy_above]) the duo lands closer, only
## [member BalanceData.psy_flee_distance_min] to _max steps off, on a tile with no trap and no
## rival on it, turned to face the group; and the group is
## [member BalanceData.psy_flee_talk_malus] less likely to Talk while PSY stays above that rung.
## The group stays either way.
##
## The design doc was once read as adding "a 50 % chance the rival disappears"; that was dropped
## (2026-09-18) — a group vanishing looked exactly like every rival in it being devitalised.
func _run_away(group: Node) -> void:
	var balance := BalanceData.current()
	var player := get_node_or_null("Player")
	var shaken := GameSession.psy_above(1)
	if player != null:
		var dest: Vector3i = player.tile
		if shaken:
			dest = flight_destination(
				player.tile, balance.psy_flee_distance_min, balance.psy_flee_distance_max, true
			)
		else:
			dest = flight_destination(player.tile)
		if dest != player.tile:
			player.teleport_to(dest)
		if shaken and group != null and player.has_method("face_tile"):
			player.face_tile(group.tile)
	if group != null:
		if shaken:
			for m in group.members:
				m.talk_malus = balance.psy_flee_talk_malus
		group.rest(balance.rival_rest_turns)


## Where a duo running away from `from` lands: a random tile between
## [member BalanceData.flee_distance_min] and _max walkable steps away, preferring one with no
## mechanism on it and no rival next to it — running away onto a trap, or into the next
## group, would not be much of an escape. When nothing that far is reachable, the farthest
## reachable tile; `from` itself when there is none.
##
## `strict` (above the first PSY rung) turns the preference into a rule: only a tile with no
## trap and nobody on it will do (stairs, chests and decor are fine), and the farthest such tile
## when none is in range. Walkability comes from the search itself, so a hole is never picked.
func flight_destination(
	from: Vector3i, min_steps := -1, max_steps := -1, strict := false
) -> Vector3i:
	var balance := BalanceData.current()
	if min_steps < 0:
		min_steps = balance.flee_distance_min
	if max_steps < 0:
		max_steps = balance.flee_distance_max
	var steps: Dictionary = _dungeon.tile_search.walking_distances(from, max_steps)
	var in_range: Array[Vector3i] = []
	var quiet: Array[Vector3i] = []
	var farthest := from
	for t in steps:
		var tile: Vector3i = t
		if strict and (_dungeon.occupant_at(tile) != null or _has_trap(tile)):
			continue
		if steps[tile] > steps[farthest]:
			farthest = tile
		if steps[tile] < min_steps:
			continue
		in_range.append(tile)
		if _dungeon.mechanisms_at(tile).is_empty() and not _next_to_rival(tile):
			quiet.append(tile)
	if not quiet.is_empty():
		return quiet[randi() % quiet.size()]
	if not in_range.is_empty():
		return in_range[randi() % in_range.size()]
	return farthest


func _has_trap(tile: Vector3i) -> bool:
	for m in _dungeon.mechanisms_at(tile):
		if m is Trap:
			return true
	return false


func _next_to_rival(tile: Vector3i) -> bool:
	for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		if _dungeon.occupant_at(tile + d) != null:
			return true
	return false


## The player leaves by the exit on `tile`: the main exit and the secondary ones unlock what the
## dungeon says they do, the entrance nothing.
func leave_by_exit(tile: Vector3i) -> void:
	if _left:
		return
	var config := _dungeon.config
	if GameSession.current_dungeon != &"" and config != null:
		for id in config.unlocked_by_exit(tile, _dungeon.layout.entrance_tile()):
			GameSession.unlock_dungeon(id)
	_leave()


## The whole duo has been devitalised — in an encounter, by a fall, by poison. [GameSession]
## has already restored DEN to 1 each; the duo leaves the dungeon. It is the one way out of an
## encounter that does not come back to exploration.
func _on_party_wiped() -> void:
	print("[Exploration] Duo devitalised: leaving the dungeon.")
	_leave()


## Out of the dungeon, by whichever way: what it keeps between visits is written down, and the world
## map takes over — the scenario picker for a test scenario, which is on no map.
func _leave() -> void:
	_leaving = true
	if _left:
		return
	_left = true
	var destination := SCENARIO_SELECT
	if GameSession.current_dungeon != &"":
		GameSession.dungeon_states[String(GameSession.current_dungeon)] = DungeonState.capture(
			_dungeon
		)
		GameSession.current_dungeon = &""
		destination = WORLD_MAP
	# Only the running scene has anywhere to leave to. A check that builds an exploration scene
	# under itself is the current scene, and a scene change would swap the check out —
	# geometry_check's bottomless fall wipes the duo. Such a scene stays, and can leave again.
	if get_tree().current_scene != self:
		_left = false
		return
	# A game from the world map is saved each time the duo comes out of a dungeon.
	if destination == WORLD_MAP:
		SaveSystem.save_game()
	process_mode = Node.PROCESS_MODE_DISABLED  # no step is taken during the fade
	TransitionManager.change_scene(destination)


func _on_turn_advanced(turn: int) -> void:
	# New rival groups every T turns, per the dungeon's spawn rules. PSY, IFP and the like will
	# hook in here too.
	if _spawner != null:
		_spawner.on_turn(turn)
	# The Coal Vetch's agents, if the player has stayed long enough.
	if _vetch != null and not _vetch.on_turn(turn).is_empty():
		_dungeon.post_message(tr("UI_VETCH_ARRIVES"))


## An agent of the Coal Vetch reached the player: it takes its toll and leaves.
func _on_agent_caught_player(agent: Node) -> void:
	if _vetch == null:
		return
	_dungeon.post_message(tr("UI_VETCH_CAUGHT") % _vetch.catch_player(agent))


# --------------------------------------------------------------------------
# Real-time narrow-bridge driver (the balance test)
# --------------------------------------------------------------------------


func _process(delta: float) -> void:
	_drive_bridge(delta)


func _drive_bridge(delta: float) -> void:
	var player := get_node_or_null("Player")
	if player == null:
		return
	# Detects an engaged bridge tile, meaning we have stepped onto a plank.
	if _active_bridge == null:
		for m in _dungeon.get_children():
			if m.has_method("is_engaged") and m.is_engaged():
				_begin_bridge_tile(m, player)
				break
		return
	# Lateral input, INVERTED so that it CORRECTS: leaning the right way restores balance.
	var input := -Input.get_axis("move_left", "move_right")
	var state: StringName = _active_bridge.advance(delta, input)
	var bal = _active_bridge.balance()
	# Advance along the tile (from -> from+dir); imbalance shows up as camera ROLL.
	var t := clampf(bal.progress, 0.0, 1.0)
	var from_w := _dungeon.tile_to_world(_bridge_from)
	var to_w := _dungeon.tile_to_world(_bridge_from + _bridge_dir)
	player.global_position = from_w.lerp(to_w, t)
	_set_camera_roll(player, bal.imbalance)
	_hud_show_balance(bal.imbalance)
	if state == &"complete":
		_advance_bridge_tile(player)
	elif state == &"fell":
		_fall_off_bridge(player)


## Starts an advance onto a bridge tile, along the direction being faced. When a crossing is
## already under way, the tile PICKS UP the current balance test — imbalance and lateral
## velocity both carried over — instead of starting a fresh one.
func _begin_bridge_tile(bridge, player) -> void:
	_active_bridge = bridge
	_bridge_dir = bridge.direction()
	_bridge_from = bridge.tile
	if _in_bridge and _bridge_balance != null:
		bridge.adopt_balance(_bridge_balance)
	else:
		_in_bridge = true
		_bridge_balance = bridge.balance()
	player.lock_input(&"bridge")
	_hud_show_balance(_bridge_balance.imbalance)


## Tile crossed: move to the next one, carrying on if there is more bridge, otherwise finishing.
##
## The design doc: "turns here are not defined by player interaction, but by bridge length" —
## so every bridge tile crossed costs one turn, exactly like an ordinary step.
func _advance_bridge_tile(player) -> void:
	var dest: Vector3i = _bridge_from + _bridge_dir
	_bridge_balance = _active_bridge.balance()  # carried to the next tile
	_active_bridge = null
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
		_dungeon.is_edge_blocked(_bridge_from, dest) or _dungeon.is_blocked_by_mechanism(dest)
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
			_on_bridge_collision(occupant, dest)
		else:
			_finish_bridge(player)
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
	_dungeon.notify_entered(dest, player)  # engages the next tile if it is still bridge
	var still := false
	for m in _dungeon.mechanisms_at(dest):
		if m.has_method("is_engaged") and m.is_engaged():
			still = true
	if not still:
		_finish_bridge(player)  # landed on solid floor
	_dungeon.advance_turn()


## The tile ahead of the plank is no ground: a plank boarded from its side, or one level design
## ends against something. Open water or open air is stepped into, stairs are taken if met their
## way, and anything solid stops the character on the plank, free to step back.
func _leave_plank(player, dest: Vector3i) -> void:
	var plank := _bridge_from
	var dir := _bridge_dir
	_finish_bridge(player)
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
func _fall_off_bridge(player) -> void:
	# You fall from whichever tile you are closest to: the one ahead if you are past halfway AND
	# there is genuinely empty space below it — otherwise you are already over solid floor.
	var from_tile := _bridge_from
	var ahead: Vector3i = _bridge_from + _bridge_dir
	if (
		_active_bridge != null
		and _active_bridge.balance().progress >= 0.5
		and _dungeon.layout.has_drop(ahead)
	):
		from_tile = ahead
	_finish_bridge(player)
	# Water counts as a place a fall ends: the plank's own tile when it lies over water (height 0),
	# or water further down.
	var landing := _dungeon.layout.fall_end(from_tile)
	if not _dungeon.layout.has_drop(from_tile):
		# Nothing below: the bridge spans no gap at all, which is incomplete level design. Catch
		# yourself on the plank rather than vanishing.
		## TODO(dungeon checker): the design doc requires a narrow bridge to ALWAYS span a floor,
		## with a way back up before the bridge (unless the fall devitalises). Nothing checks that
		## on a real dungeon — only the dev scenario is verified, by `geometry_check`. Revisit
		## when a dungeon validator exists; until then, this runtime guardrail.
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
func _on_bridge_collision(rival, tile: Vector3i) -> void:
	var player := get_node_or_null("Player")
	if player == null or not is_instance_valid(rival):
		return
	if not _dungeon.layout.has_drop(tile):
		return  # nothing empty under this plank: nobody falls
	var landing := _dungeon.layout.fall_end(tile)
	var levels := tile.y - landing.y
	var water := _dungeon.layout.drops_into_water(tile)
	_finish_bridge(player)  # the crossing is cut short
	player.teleport_to(tile)
	# The player occupies no tile, so the rival can land exactly on theirs. Out of the water, both
	# come back up together: the rival on the emerge tile (or the free one nearest), and the player
	# on the rival's tile, for the encounter.
	var rival_alive: bool = rival.drop_to(landing, levels, water)
	if water and rival_alive and is_instance_valid(rival):
		await player.fall_to(landing, levels, true, rival.tile)
	else:
		await player.fall_to(landing, levels, water)
	if rival_alive and is_instance_valid(rival):
		_dungeon.request_encounter(rival, true)


func _finish_bridge(player) -> void:
	_active_bridge = null
	_in_bridge = false
	_bridge_balance = null
	player.unlock_input(&"bridge")
	_set_camera_roll(player, 0.0)
	_hud_hide_balance()


## The roll of losing your balance, applied to the PLAYER — whose pivot is at the origin, near
## the feet — and not to the camera rig, which would pivot at eye level.
func _set_camera_roll(player, imbalance: float) -> void:
	player.rotation.z = deg_to_rad(imbalance * BRIDGE_ROLL_DEG)


func _hud_show_balance(imbalance: float) -> void:
	var hud := get_node_or_null("HudExploration")
	if hud != null and hud.has_method("show_balance"):
		hud.show_balance(imbalance)


func _hud_hide_balance() -> void:
	var hud := get_node_or_null("HudExploration")
	if hud != null and hud.has_method("hide_balance"):
		hud.hide_balance()


## The playable duo from the session, with a demo fallback when the run is not initialised.
func _player_duo() -> Array:
	var ids: Array = []
	if GameSession.main_character != &"":
		ids.append(GameSession.main_character)
	if GameSession.teammate != &"":
		ids.append(GameSession.teammate)
	if ids.is_empty():
		# Demo fallback: a DUO, so the teammate shows up in the turn order while the run does not
		# set main_character/teammate. draka is the main character; kalilk is only a stand-in
		# teammate, picked because it has a sprite and so a visible turn-order portrait. The real
		# teammate is the duo's second personality, which has no species and no assets yet.
		ids = [&"draka", &"kalilk"]
	return ids
