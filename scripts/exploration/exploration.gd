## Root of the exploration scene: 3D, and persistent.
##
## Connects the [DungeonManager]'s encounter request to opening an encounter as an additive
## OVERLAY through [TransitionManager] — exploration is paused, and stays visible behind. When
## it ends, the group on the map takes back what the encounter left of it, and a duo that ran
## away lands a few tiles off.
extends Node3D

const DuoLook := preload("res://scripts/moods/duo_look.gd")
const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")

const DungeonCatalog := preload("res://scripts/dungeon/dungeon_catalog.gd")
const DevScenarios := preload("res://scripts/dungeon/dev_scenarios.gd")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const RivalSpawner := preload("res://scripts/exploration/rival_spawner.gd")
const DungeonLoader := preload("res://scripts/dungeon/dungeon_loader.gd")
const DungeonDressing := preload("res://scripts/dungeon/dungeon_dressing.gd")
const CoalVetch := preload("res://scripts/exploration/coal_vetch.gd")
const BridgeCrossing := preload("res://scripts/exploration/bridge_crossing.gd")
const DungeonState := preload("res://scripts/exploration/dungeon_state.gd")
const DungeonEntry := preload("res://scripts/exploration/dungeon_entry.gd")
const EncounterApproach := preload("res://scripts/exploration/encounter_approach.gd")
const DungeonEvents := preload("res://scripts/exploration/dungeon_events.gd")

## How many traps Reveal Traps shows on entering a level.
const REVEAL_TRAPS_COUNT := 3

## Who holds the player still while a rival comes at them.
const APPROACH := &"encounter_approach"

const WORLD_MAP := "res://scenes/ui/world_map.tscn"
## DEV: where leaving a test scenario goes, since it is on no map.
const SCENARIO_SELECT := TransitionManager.SCENARIO_PICKER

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

## The dungeon's entry rules (`dungeon_entry.gd`): what is drawn at entry, and whether rivals may
## spawn.
var entry: DungeonEntry

## The dungeon's scripted events (`dungeon_events.gd`).
var events: DungeonEvents

## The narrow-bridge crossing under way, if any: see `bridge_crossing.gd`.
var bridge: BridgeCrossing


func _ready() -> void:
	_dungeon.encounter_requested.connect(_on_encounter_requested)
	bridge = BridgeCrossing.new(self, _dungeon)
	_dungeon.bridge_collision.connect(bridge.on_collision)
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
		# A dungeon of the world map is a test scenario's, or a real one built from its map files.
		var scenario := DungeonCatalog.scenario_for(GameSession.current_dungeon)
		if scenario != &"":
			start = DevScenarios.build(scenario, _dungeon)
		else:
			var from_maps: Dictionary = DungeonLoader.build(
				GameSession.current_dungeon, _dungeon, true
			)
			start = from_maps["start"]
			yaw = from_maps["yaw"]
	else:
		var picked := DevScenarios.build_picked(_dungeon)
		start = picked["start"]
		yaw = picked["yaw"]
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
	_dungeon.visit = DungeonState.visit_record(state)
	if returning:
		DungeonState.restore(_dungeon, state, start)
	# What `rules.cfg` lays down at entry, once per game: traps, and decor from the visit it allows.
	var rules: Dictionary = _dungeon.plan.rules if _dungeon.plan != null else {}
	entry = DungeonEntry.new(rules, int(_dungeon.visit["number"]))
	var draw_rng := RandomNumberGenerator.new()
	draw_rng.randomize()
	entry.draw(_dungeon, _dungeon.visit, start, draw_rng)
	events = DungeonEvents.new(_dungeon.plan, _dungeon)
	events.begin(start)
	_dungeon.render_grid()  # builds the visible floor and walls from the logical grid
	DungeonDressing.attach(_dungeon)  # what level design placed by hand over it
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
	# Initial spawns happen once: later visits find the groups that were left. A dungeon whose
	# rivals wait for a key item spawns them at the first entry made with it. Waves resume either
	# way, whenever rivals are allowed.
	if _dungeon.config != null:
		_spawner = RivalSpawner.new(_dungeon.config, _dungeon)
		if not bool(_dungeon.visit.get("populated", false)) and entry.rivals_allowed():
			_spawner.populate()
			_dungeon.visit["populated"] = true
		if not _dungeon.config.coal_vetch_arrivals.is_empty():
			_vetch = CoalVetch.new(_dungeon.config, _dungeon)
			_vetch.bribes = int(_dungeon.visit.get("vetch_bribes", 0))
			_dungeon.coal_vetch = _vetch
			_vetch.populate()
	# Serene Waves (spodra): "when entering a dungeon, reveals the initial position of individuals in
	# the entry / ground level". Once every group is where this visit finds it.
	if GameSession.party_has_talent(&"serene_waves"):
		_dungeon.sight.mark_rivals(start.y)


func _on_encounter_requested(rival: Node, initiated_by_rival: bool) -> void:
	if _pending_rival != null or _leaving:
		return
	_pending_rival = rival
	var player := get_node_or_null("Player")
	if player != null:
		player.lock_input(APPROACH)  # held until the encounter is open
	# Opened once the turn is over, not in the middle of it: poison ticks after the rivals have
	# moved, and the encounter must start from the DEN it left — or not start at all, if it wiped
	# the duo out.
	_approach_then_open.call_deferred(rival, initiated_by_rival)


## The rival comes onto the duo's tile, in view, and floods the screen; the encounter opens under
## the black. Whoever made contact, and however (see `encounter_approach.gd`).
func _approach_then_open(rival: Node, initiated_by_rival: bool) -> void:
	var player := get_node_or_null("Player")
	if player != null and not _leaving and is_instance_valid(rival):
		await EncounterApproach.play(player, rival)
	if is_instance_valid(rival):
		_open_encounter(rival, initiated_by_rival)
	else:
		_pending_rival = null
	TransitionManager.lift_flood()
	if player != null:
		player.unlock_input(APPROACH)


func _open_encounter(rival: Node, initiated_by_rival: bool) -> void:
	if _leaving or not is_instance_valid(rival):
		_pending_rival = null
		return
	# An encounter breaks the fog mantel. A torment veil lasts its moves, and a costume is worn
	# until the encounter ends.
	var pl := get_tree().get_first_node_in_group("player")
	if pl != null and pl.has_method("clear_invisibility"):
		pl.clear_invisibility()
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
	var config: DungeonConfig = _dungeon.config if _dungeon != null else null
	TransitionManager.open_encounter(
		_player_duo(),
		ids,
		{},
		states,
		Callable(self, "_reveal_for_encounter"),
		config.talker_chance_bonus if config != null else 0.0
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
	DuoLook.take_off(_dungeon)
	for other in _dungeon.rivals():  # unmasked during the encounter, it was off already
		for member in other.members:
			DuoLook.show_to(member)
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
## At or under the first PSY rung ([method GameSession.psy_above]), the group may give the duo up:
## with [member BalanceData.flee_withdraw_chance] it walks away from it for
## [member BalanceData.flee_withdraw_turns] turns instead of resting (design doc, "Rivals").
##
## Above that rung the duo lands closer, only [member BalanceData.psy_flee_distance_min] to _max
## steps off, on a tile with no trap and no rival on it, turned to face the group; and the group
## never gives it up.
##
## The design doc was once read as adding "a 50 % chance the rival disappears"; that was dropped
## (2026-09-18) — a group vanishing looked exactly like every rival in it being devitalised. What
## came back on 2026-12-08 is a group that goes away on the map, in sight.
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
	if group == null:
		return
	if not shaken and randf() < balance.flee_withdraw_chance:
		group.withdraw(balance.flee_withdraw_turns)
	else:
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
	for d in _dungeon.layout.NEIGHBOURS:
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
	if destination == WORLD_MAP and GameSession.saves_on_exit:
		SaveSystem.save_game()
	process_mode = Node.PROCESS_MODE_DISABLED  # no step is taken during the fade
	TransitionManager.change_scene(destination)


func _on_turn_advanced(turn: int) -> void:
	# The dungeon's events first: one may give what the spawns below wait for.
	if events != null:
		events.on_turn(_dungeon.player_tile())
	# New rival groups every T turns, per the dungeon's spawn rules. PSY, IFP and the like will
	# hook in here too.
	if _spawner != null and (entry == null or entry.rivals_allowed()):
		_spawner.on_turn(turn)
	# The Coal Vetch's agents, if the player has stayed long enough.
	if _vetch != null and not _vetch.on_turn(turn).is_empty():
		_dungeon.post_message(tr("UI_VETCH_ARRIVES"))


## An agent of the Coal Vetch reached the player: it takes its toll and leaves.
func _on_agent_caught_player(agent: Node) -> void:
	if _vetch == null:
		return
	_dungeon.post_message(tr("UI_VETCH_CAUGHT") % _vetch.catch_player(agent))


func _process(delta: float) -> void:
	bridge.drive(delta)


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
