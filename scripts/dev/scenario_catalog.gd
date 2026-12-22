## Catalogue of dev TEST scenarios: each one populates a [DungeonManager] with a subset of
## mechanisms, so one element can be tested at a time without standing the whole thing up.
##
## Two halves, split on purpose: the TEXTS (title, instructions) are [ScenarioData] in
## `data/scenarios/`, editable without touching code; BUILDING the dungeon is the code below,
## one builder per scenario. The `id` ties the two together, and `data_integrity_check` verifies
## that neither side points at nothing.
##
## `selected_id` is set by the selection screen and read by `exploration.gd`, which calls
## [method build] and places the player on the tile it returns. The HUD's MENU button goes back
## to the selection screen, for now.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`. References the autoloads
## and the mechanism scripts, which is fine in game since it loads after boot.
extends RefCounted

const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")
const CrumblyGround := preload("res://scripts/exploration/mechanisms/crumbly_ground.gd")
const Litter := preload("res://scripts/exploration/mechanisms/litter.gd")
const Chest := preload("res://scripts/exploration/mechanisms/chest.gd")
const RefreshCrystal := preload("res://scripts/exploration/mechanisms/refresh_crystal.gd")
const Dieverting := preload("res://scripts/exploration/mechanisms/dieverting.gd")
const CrackedWall := preload("res://scripts/exploration/mechanisms/cracked_wall.gd")
const ExaminableDecor := preload("res://scripts/exploration/mechanisms/examinable_decor.gd")
const NarrowBridge := preload("res://scripts/exploration/mechanisms/narrow_bridge.gd")
const Stairs := preload("res://scripts/exploration/mechanisms/stairs.gd")
const Elevator := preload("res://scripts/exploration/mechanisms/elevator.gd")
const Guardrail := preload("res://scripts/exploration/mechanisms/guardrail.gd")
const AbilityCatalog := preload(
	"res://scripts/exploration/abilities/exploration_ability_catalog.gd"
)
const MapParser := preload("res://scripts/dungeon/dungeon_map_parser.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")

## The scenario picked on the selection screen; the first one by default.
static var selected_id: StringName = &"movement"

## The real dungeon picked on the selection screen's second tab, or empty when it is a scenario
## that was. `exploration.gd` builds this one in preference.
static var selected_dungeon: StringName = &""
## DEV: the tab of the picker last shown, so that coming back lands where one left.
static var picker_tab := 0

## The species the mini personality quiz can give the MAIN CHARACTER (the design doc's
## "Introduction / Mini Personality Quiz", Available Results).
const MAIN_SPECIES: Array[StringName] = [&"ravbak", &"akturlin", &"erzelak", &"zuk"]

## The species the quiz can give the TEAMMATE: the same as the main character's, plus six more
## (same section). The duo can carry the same species twice.
const TEAMMATE_SPECIES: Array[StringName] = [
	&"ravbak",
	&"akturlin",
	&"erzelak",
	&"zuk",
	&"razel",
	&"jezal",
	&"gelmi",
	&"granop",
	&"fopin",
	&"spodra",
]

## DEV: the duo forced on the scenarios, picked on the selection screen. In the real game the
## personality quiz assigns it; here it is chosen by hand, staying within the results the quiz
## can give each of the two roles.
static var main_species: StringName = &"ravbak"
static var teammate_species: StringName = &"razel"

## DEV: the maximum DEN forced on the scenarios' rivals, set with a slider on the selection
## screen. A rival's DEN is normally a LEVEL DESIGN knob, per dungeon; this slider exists to try
## values by hand. 0 keeps the rival's own default.
static var rival_den_override := 0

## DEV: the variety every rival of the scenario is forced to, picked on the selection screen to
## try one variety's abilities. Empty keeps the scenario's own draw and placements.
static var rival_species_override := &""

## DEV: the PSY every scenario starts with, set with a slider on the selection screen. In the
## real game it builds up over the play-through.
static var psy_score := 0

const SCENARIO_DIR := "res://data/scenarios/"

## The scenario records, in the selection screen's order. The directory is read alphabetically,
## so [member ScenarioData.order] is what sets the intended progression.
static var _list: Array = []


static func list() -> Array:
	if not _list.is_empty():
		return _list
	var dir := DirAccess.open(SCENARIO_DIR)
	if dir == null:
		push_error("[ScenarioCatalog] directory not found: %s" % SCENARIO_DIR)
		return _list
	for f in dir.get_files():
		if f.ends_with(".tres"):
			var res := load(SCENARIO_DIR + f) as ScenarioData
			if res != null:
				_list.append(res)
	_list.sort_custom(func(a, b): return a.order < b.order)
	return _list


static func title_for(id: StringName) -> String:
	for s in list():
		if s.id == id:
			return String(TranslationServer.translate(s.name_key()))
	return String(id)


## The scenario that builds the dungeon `dungeon_id` of the world map, or an empty name.
static func scenario_for(dungeon_id: StringName) -> StringName:
	for s in list():
		if s.dungeon != null and s.dungeon.id == dungeon_id and s.dungeon.on_world_map:
			return s.id
	return &""


## The scenario record with this id, or null.
static func find(id: StringName) -> ScenarioData:
	for s in list():
		if s.id == id:
			return s
	return null


## The REAL dungeons, for the selection screen's second tab: every [DungeonConfig] that no test
## scenario runs under. `dev_rivals` belongs to the "rivals" scenario, so it is a test fixture
## and stays out; whatever is left in `data/dungeons/` is a dungeon proper. Sorted by id so the
## list does not depend on the order the directory was read in.
static func real_dungeons() -> Array:
	var owned := {}
	for scenario in list():
		if scenario.dungeon != null:
			owned[scenario.dungeon.id] = true
	var out: Array = []
	for config in GameData.all_dungeons():
		if not owned.has(config.id):
			out.append(config)
	out.sort_custom(func(a, b) -> bool: return String(a.id) < String(b.id))
	return out


## The ids of every real dungeon, from either source: a [DungeonConfig] no scenario runs under, or
## a folder of maps in `data/dungeons/`. A dungeon can be one, the other, or both. Sorted.
static func real_dungeon_ids() -> Array:
	var ids := {}
	for config in real_dungeons():
		ids[config.id] = true
	for slug in MapParser.slugs():
		ids[slug] = true
	var out: Array = ids.keys()
	out.sort_custom(func(a, b): return String(a) < String(b))
	return out


## Builds the scenario into `dm` and returns the player's starting tile. A scenario that runs
## under a [DungeonConfig] hands it to `dm`, where exploration picks it up.
##
## `keep_session` is for a visit from the world map: the duo, its gauges and its belongings are the
## game's own, and only what a visit resets is reset.
static func build(id: StringName, dm, keep_session := false) -> Vector3i:
	_reset_balance()
	AbilityCatalog.dev_granted = []
	if not keep_session:
		reset_session()
	var record := find(id)
	dm.config = record.dungeon if record != null else null
	if dm.config != null and rival_species_override != &"":
		dm.config = _config_forced_to(dm.config, rival_species_override)
	match id:
		&"movement":
			return _movement(dm)
		&"traps":
			return _traps(dm)
		&"gates":
			return _gates(dm)
		&"grounds":
			return _grounds(dm)
		&"chests":
			return _chests(dm)
		&"walls":
			return _walls(dm)
		&"bridge":
			return _bridge(dm)
		&"bridge_rival":
			return _bridge_rival(dm)
		&"stairs":
			return _stairs(dm)
		&"elevator_safeguards":
			return _elevator_safeguards(dm)
		&"abilities":
			return _abilities(dm)
		&"rivals":
			return _rivals(dm)
		&"behaviours":
			return _behaviours(dm)
		&"water":
			return _water(dm)
		&"dark":
			return _dark(dm)
		&"psy_mid":
			return _psy_mid(dm)
		&"psy_high":
			return _psy_high(dm)
		&"afflictions":
			return _afflictions(dm)
		&"forlorn_objects":
			return _forlorn_objects(dm)
		&"coal_vetch":
			return _coal_vetch(dm)
		&"world_first":
			return _world_first(dm)
		&"world_next":
			return _world_next(dm)
		&"world_bonus":
			return _world_bonus(dm)
	# Silently falling back to another scenario made an unknown id look like it "worked" for a
	# while. Something is still built, so the game does not crash, but it is said out loud — and
	# the checks fail on a reported error.
	push_error("[ScenarioCatalog] scenario with no builder: %s" % id)
	return _traps(dm)


# --------------------------------------------------------------------------
# Building helpers
# --------------------------------------------------------------------------

## The balance figures a scenario forced, with the value each had before: put back by
## [method reset_session], so that one scenario's odds never leak into the next.
static var _balance_originals: Dictionary = {}


## Forces a figure of `balance.tres` for the scenario being built (in memory only).
static func _override_balance(property: StringName, value) -> void:
	var balance := BalanceData.current()
	if not _balance_originals.has(property):
		_balance_originals[property] = balance.get(property)
	balance.set(property, value)


## A copy of `config` whose every rival is of `species`: the draw has only that variety, and the
## preset and fixed groups take it too. The resource on disk is left as it is.
static func _config_forced_to(config: DungeonConfig, species: StringName) -> DungeonConfig:
	var forced := config.duplicate(true) as DungeonConfig
	forced.possible_species = [species]
	forced.common_species = []
	forced.rare_species = []
	for group in forced.special_compositions + forced.fixed_groups:
		for member in group.members:
			member.species_id = species
	return forced


static func _reset_balance() -> void:
	for property in _balance_originals:
		BalanceData.current().set(property, _balance_originals[property])
	_balance_originals.clear()


## Puts the session in the state a dungeon visit starts from: empty bag, fresh abilities, full
## DEN and ETH, and the duo picked on the selection screen. A test scenario starts from a session
## of its own, which ends any game under way.
static func reset_session() -> void:
	_reset_balance()
	GameSession.current_dungeon = &""
	GameSession.world_run = false
	GameSession.psy_score = 0
	GameSession.inventory.clear()
	GameSession.used_exploration_abilities.clear()
	GameSession.begin_dungeon_visit()
	# A test scenario, and a real dungeon played from the dev picker, run with the encyclopaedia in
	# hand, as they always have: a dungeon whose rivals wait for it is tried that way from the world
	# map, or by a check that takes it away.
	GameSession.give_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA)
	AbilityCatalog.dev_granted = []
	GameSession.set_den(GameSession.PartySlot.MAIN, GameSession.MAX_DEN)
	GameSession.set_den(GameSession.PartySlot.TEAMMATE, GameSession.MAX_DEN)
	GameSession.restore_party_eth()
	GameSession.main_character = main_species
	GameSession.teammate = teammate_species
	GameSession.psy_score = psy_score


static func _floor_rect(dm, x0: int, z0: int, w: int, d: int) -> void:
	for x in range(x0, x0 + w):
		for z in range(z0, z0 + d):
			dm.layout.add_floor(Vector3i(x, 0, z))


static func _floor_line(dm, x: int, z0: int, length: int) -> void:
	for z in range(z0, z0 + length):
		dm.layout.add_floor(Vector3i(x, 0, z))


## A rectangular floor at a given STOREY (y).
static func _floor_rect_y(dm, x0: int, z0: int, w: int, d: int, y: int) -> void:
	for x in range(x0, x0 + w):
		for z in range(z0, z0 + d):
			dm.layout.add_floor(Vector3i(x, y, z))


## Public face of [method _place], for the dungeon loader.
static func place(dm, script, tile: Vector3i, props: Dictionary = {}) -> Node:
	return _place(dm, script, tile, props)


## Instantiates a mechanism, applies `props`, puts it on `tile` and adds it to the dungeon.
static func _place(dm, script, tile: Vector3i, props: Dictionary = {}) -> Node:
	var m = script.new()
	for k in props:
		m.set(k, props[k])
	m.position = dm.tile_to_world(tile)
	dm.add_child(m)
	return m


static func _spawn_rival(dm, species: StringName, tile: Vector3i) -> Node:
	var r = RIVAL_SCENE.instantiate()
	r.species_id = rival_species_override if rival_species_override != &"" else species
	if rival_den_override > 0:
		r.max_den = rival_den_override  # set BEFORE entering the tree, since _ready reads it
	r.position = dm.tile_to_world(tile)
	dm.add_child(r)
	return r


# --------------------------------------------------------------------------
# Scenarios
# --------------------------------------------------------------------------


static func _movement(dm) -> Vector3i:
	# An empty room with a few pillars to navigate around; removing tiles renders them as walls.
	_floor_rect(dm, 0, 0, 7, 9)
	for pillar in [
		Vector3i(2, 0, 3),
		Vector3i(4, 0, 3),
		Vector3i(3, 0, 6),
		Vector3i(1, 0, 6),
		Vector3i(5, 0, 6)
	]:
		dm.layout.remove_floor(pillar)
	return Vector3i(3, 0, 0)


static func _traps(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 3, 9)
	_place(dm, Trap, Vector3i(1, 0, 2), {"kind": Trap.Kind.POISON, "revealed": true})
	_place(dm, Trap, Vector3i(1, 0, 4), {"kind": Trap.Kind.TELEPORT, "revealed": true})
	_place(dm, Trap, Vector3i(1, 0, 6), {"kind": Trap.Kind.DISARRAY, "revealed": true})
	# One left HIDDEN, for the reveal phase to find (see reveal_phase_check.gd).
	_place(dm, Trap, Vector3i(1, 0, 8), {"kind": Trap.Kind.POISON})
	return Vector3i(1, 0, 0)


static func _gates(dm) -> Vector3i:
	_floor_line(dm, 1, 0, 11)  # a one-tile corridor, so the gateways genuinely block
	# The gateways sit on the EDGE between the anchor tile and the next one (+z), so both tiles
	# stay walkable and you can wait right in front.
	var gate_edge := Vector3i(0, 0, 1)
	_place(dm, Gateway, Vector3i(1, 0, 3), {"kind": Gateway.Kind.AUTOMATED, "edge_dir": gate_edge})
	# THIS gateway's currency, a level-design choice: the design doc's "spades OR rune stones" is
	# the author's pick, not an alternative offered to the player.
	_place(
		dm,
		Gateway,
		Vector3i(1, 0, 6),
		{
			"kind": Gateway.Kind.LOCKED,
			"cost_tier": Gateway.CostTier.EARLY,
			"cost_currency": &"spade",
			"edge_dir": gate_edge
		}
	)
	_place(dm, Gateway, Vector3i(1, 0, 9), {"kind": Gateway.Kind.MEDITATION, "edge_dir": gate_edge})
	# A heap BEHIND the meditation gateway: while it is closed the gateway hides the heap, so its
	# examine and recycle actions are not offered. They appear once it opens.
	_place(dm, Litter, Vector3i(1, 0, 10))
	GameSession.add_object(&"spade", 2)  # enough to open the locked gateway
	# A rival behind the grey gateway: it cannot see the player through it while it is closed,
	# and comes once it opens (rivals see no further than walls and closed gateways).
	_spawn_rival(dm, &"ravbak", Vector3i(1, 0, 5))
	return Vector3i(1, 0, 0)


static func _grounds(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 3, 5)
	_place(dm, CrumblyGround, Vector3i(1, 0, 1))
	_place(dm, Litter, Vector3i(1, 0, 3))
	GameSession.add_object(&"spade", 1)  # for Dig
	AbilityCatalog.dev_granted = [&"fog_mantel"]  # an ability for Recycle to refresh
	GameSession.mark_exploration_ability_used(&"fog_mantel")
	return Vector3i(1, 0, 0)


static func _chests(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 3, 9)
	_place(dm, Chest, Vector3i(1, 0, 1))  # loot
	# A disguised teleport trap. With razél in the duo, and so the Reveal Traps talent, it offers
	# the teleport-or-stay choice instead of teleporting outright.
	_place(dm, Chest, Vector3i(1, 0, 3), {"is_trap": true})
	_place(dm, RefreshCrystal, Vector3i(0, 0, 2))  # an obstacle, refreshable from adjacent
	# Two dice: on the first the player can choose, holding a spade; the second goes off on its
	# own, the spade having been spent or lost to the outcome rolled.
	_place(dm, Dieverting, Vector3i(1, 0, 5))
	_place(dm, Dieverting, Vector3i(1, 0, 7))
	GameSession.add_object(&"spade", 1)  # enough to destroy ONE die
	# An exit at the end of the corridor, to tell "sent back to the entrance" apart from "sent to
	# an exit". The entrance itself is declared by `exploration.gd` on the starting tile.
	dm.layout.add_exit(Vector3i(1, 0, 8))
	AbilityCatalog.dev_granted = [&"fog_mantel"]  # so the crystal has something to refresh
	GameSession.mark_exploration_ability_used(&"fog_mantel")
	return Vector3i(1, 0, 0)


static func _walls(dm) -> Vector3i:
	# Two areas split by a row of walls at z=3, pierced by a cracked wall at (1,0,3).
	_floor_rect(dm, 0, 0, 3, 3)  # z 0..2
	_floor_rect(dm, 0, 4, 3, 3)  # z 4..6
	_place(dm, CrackedWall, Vector3i(1, 0, 3))
	_place(
		dm, ExaminableDecor, Vector3i(0, 0, 1), {"decor_type": ExaminableDecor.DecorType.POSTERS}
	)
	AbilityCatalog.dev_granted = [&"cranny_crossing"]
	return Vector3i(1, 0, 0)


## The same ravine as [method _bridge], plus a rival that follows you onto the plank. Exercises
## the design doc's rival rules: the simplified balance test, meeting means both fall, and
## chasing through a fall.
static func _bridge_rival(dm) -> Vector3i:
	# No disarray trap: what is being exercised here is the rival rules, not command inertia.
	var start := _build_bridge_map(dm, false)
	# The rival is placed on the FAR SIDE of the ravine, so it has to take the bridge to reach
	# you and the encounter necessarily happens ON a plank. Placed on the starting side it caught
	# you before you even set off, and all that got tested was ordinary contact.
	_spawn_rival(dm, &"ravbak", Vector3i(1, 2, 7))
	return start


static func _bridge(dm) -> Vector3i:
	return _build_bridge_map(dm)


## Geometry shared by both bridge scenarios. `disarray_trap` decides whether the trap on the
## far tile is placed: useful to test the return trip under disarray, noise when testing rivals.
static func _build_bridge_map(dm, disarray_trap: bool = true) -> Vector3i:
	# A ravine TWO storeys deep, spanned by a narrow log. Falling off the bridge is not a "back to
	# the start": you land at the BOTTOM, taking normal fall damage proportional to the depth, and
	# climb back up two flights of stairs on the x = 3 side.
	#
	#   y = 2  platforms + bridge     y = 1  return ledge     y = 0  floor of the ravine
	_floor_rect_y(dm, 0, 0, 3, 2, 2)  # starting platform, x 0..2, z 0..1
	dm.layout.add_floor(Vector3i(3, 2, 0))  # top landing of the second flight
	dm.layout.add_floor(Vector3i(1, 2, 7))  # arrival: ONE tile, walled on 3 sides by render_grid
	# (the bridge is the only way out, so the return trip
	# starts on it without wasting disarray moves)
	# The bridge: every tile carries the mechanism, engaged along whichever way you face. Walkable
	# but marked a pit — only the plank holds it up, and the ravine opens below.
	for z in range(2, 7):
		var c := Vector3i(1, 2, z)
		dm.layout.add_floor(c)
		dm.layout.mark_pit(c)
		spawn_plank(dm, c)
		_place(dm, NarrowBridge, c)
	# Floor of the ravine, 2 storeys down, catching a fall along the whole length of the bridge.
	_floor_rect_y(dm, 0, 2, 4, 5, 0)  # x 0..3, z 2..6
	dm.layout.remove_floor(Vector3i(3, 0, 4))  # the first flight's shaft: you never land ON the stairs
	# The intermediate ledge linking the two flights.
	dm.layout.add_floor(Vector3i(3, 1, 2))
	dm.layout.add_floor(Vector3i(3, 1, 3))
	# The climb back: floor to ledge, then ledge to the STARTING platform — falling does not win
	# you the crossing. Each flight is one upward tile plus its downward tile above it.
	_place(dm, Stairs, Vector3i(3, 0, 4), {"level_delta": 1, "face_dir": Vector3i(0, 0, -1)})
	_place(dm, Stairs, Vector3i(3, 1, 4), {"level_delta": -1, "face_dir": Vector3i(0, 0, 1)})
	_place(dm, Stairs, Vector3i(3, 1, 1), {"level_delta": 1, "face_dir": Vector3i(0, 0, -1)})
	_place(dm, Stairs, Vector3i(3, 2, 1), {"level_delta": -1, "face_dir": Vector3i(0, 0, 1)})
	# A disarray trap on the ARRIVAL tile: it springs by itself as you step off the bridge, so the
	# outward trip is tested in the normal state and the return under disarray (+25% command
	# inertia). The duration is raised to 6-8 moves for THIS test, against the design doc's 3-5:
	# turning around already costs 2 moves and stepping onto the plank a third, so at 3-5 the
	# return crossing would be a coin flip on whether any disarray was left. At 6-8 there are 3-5
	# left for the bridge, which counts them down tile by tile — you watch the HUD counter drop as
	# you cross.
	if disarray_trap:
		_place(
			dm,
			Trap,
			Vector3i(1, 2, 7),
			{"kind": Trap.Kind.DISARRAY, "revealed": true, "disarray_min": 6, "disarray_max": 8}
		)
	return Vector3i(1, 2, 0)


## A bridge plank: a narrow brown box along the direction of travel, its top face level with the
## tile's floor — which the pit marking left empty.
static func spawn_plank(dm, tile: Vector3i, along_x := false) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(dm.TILE_SIZE, 0.1, 0.35) if along_x else Vector3(0.35, 0.1, dm.TILE_SIZE)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.52, 0.38, 0.24)
	mi.material_override = mat
	mi.position = dm.tile_to_world(tile) + Vector3(0.0, -0.05, 0.0)
	dm.add_child(mi)


static func _stairs(dm) -> Vector3i:
	# A FIVE-tier pyramid, to exercise the design doc's whole fall scale (1 unit = 0 damage,
	# 2 = 10, 3 = 15, 4 = 20) and both shapes of elevator.
	#
	#   storey 0: x 0..7, z 0..12      (the access hall, running UNDER every tier)
	#   storey 1: x 1..6, z 4..12
	#   storey 2: x 2..6, z 4..12
	#   storey 3: x 3..6, z 4..12
	#   storey 4: x 4..6, z 4..12
	#
	# The EAST column (x = 7): nothing stops a fall before storey 0, so stepping off tier 1/2/3/4
	# costs 1/2/3/4 units, that is 0/10/15/20 DEN. On the WEST side each tier overhangs the next,
	# a single unit, and so is painless.
	_floor_rect_y(dm, 0, 0, 8, 13, 0)
	_floor_rect_y(dm, 1, 4, 6, 9, 1)
	_floor_rect_y(dm, 2, 4, 5, 9, 2)
	_floor_rect_y(dm, 3, 4, 4, 9, 3)
	_floor_rect_y(dm, 4, 4, 3, 9, 4)

	# A PILLAR: one tile of storey 0 is removed under tier 1, so it becomes a wall block and ITS
	# top face serves as the floor of the tile above (the design doc's "Walls + Decors": a wall can
	# serve as ground on the floor above it, which avoids stacking wall plus slab).
	dm.layout.remove_floor(Vector3i(1, 0, 8))

	# GUARDRAILS: the top tier's east edge is protected only along its first two tiles. Two steps
	# further the same edge is open, and costs a 4-unit fall — the two are a step apart, so they
	# can be compared directly.
	for z in [4, 5]:
		_place(dm, Guardrail, Vector3i(6, 4, z), {"edge_dir": Vector3i(1, 0, 0)})

	# ONE STAIRCASE PER TIER, staggered towards +z. This is the always-usable route: an elevator
	# stays where it was left — the design doc has you step back on to call it — so without these
	# flights, falling off a storey served only by the elevator would make the top permanently
	# unreachable.
	for flight in [Vector3i(1, 0, 4), Vector3i(2, 1, 6), Vector3i(3, 2, 8), Vector3i(4, 3, 10)]:
		var up: Vector3i = flight
		var down: Vector3i = up + Vector3i(0, 1, 0)
		dm.layout.remove_floor(up)  # a flight's tile is not walkable: you are carried past it
		dm.layout.remove_floor(down)
		_place(dm, Stairs, up, {"level_delta": 1, "face_dir": Vector3i(0, 0, 1)})
		_place(dm, Stairs, down, {"level_delta": -1, "face_dir": Vector3i(0, 0, -1)})

	# The elevators are SHORTCUTS, doubled by the staircases above.
	# `path` is a TYPED Array[Vector3i]: passing an untyped Array through `set()` would fail
	# silently, and the mechanism would end up with no path at all.
	# 1 <-> 2: a plain VERTICAL trip, one waypoint.
	var straight: Array[Vector3i] = [Vector3i(6, 2, 12)]
	_place(dm, Elevator, Vector3i(6, 1, 12), {"path": straight})
	# 3 <-> 4: a COMPLEX trip that swings out over empty space and chains segments along all three
	# axes (+x, +z, +y, -x) before settling on the top tier.
	var winding: Array[Vector3i] = [
		Vector3i(7, 3, 5), Vector3i(7, 3, 12), Vector3i(7, 4, 12), Vector3i(6, 4, 12)
	]
	_place(dm, Elevator, Vector3i(6, 3, 5), {"path": winding})
	return Vector3i(3, 0, 0)


## The design doc's safeguards for areas reached by elevator ("Mechanisms / Elevators"): an
## elevator stays where it was left, so a platform stranded at the far end — after a fall, say —
## must never cut an area off for good. Three raised areas, one safeguard each:
##
##   WEST   linked elevators: a pair moving in opposite directions, so a platform always waits
##          at the bottom — the alternative route;
##   MIDDLE a one-way teleport gate set against the back wall, leading back down to the hall;
##   EAST   a safe area: railed all round, with no hazard and no rival — you leave it the way you
##          came in.
##
## Plus a TWO-SIDED teleport gate standing in the hall, a shortcut that cannot be taken in
## reverse, and a rival to watch keep out of the safe area.
##
##   storey 2:  west x 0..3 · middle x 5..9 · east x 11..14, all z 7..10
##   storey 0:  the hall, x 0..14, z 0..10, running UNDER all three
static func _elevator_safeguards(dm) -> Vector3i:
	_floor_rect_y(dm, 0, 0, 15, 11, 0)
	_floor_rect_y(dm, 0, 7, 4, 4, 2)
	_floor_rect_y(dm, 5, 7, 5, 4, 2)
	_floor_rect_y(dm, 11, 7, 4, 4, 2)
	# The ends of every elevator are floor on both storeys, so each platform rises straight
	# through the ceiling above its hall tile, as in the "stairs" scenario.

	# WEST: one platform at the bottom, its twin at the top. Stepping onto either sends them both
	# the other way, so whichever end you are stranded at, a platform is waiting there.
	var up: Array[Vector3i] = [Vector3i(1, 2, 8)]
	var down: Array[Vector3i] = [Vector3i(2, 0, 8)]
	var lower = _place(dm, Elevator, Vector3i(1, 0, 8), {"path": up})
	var upper = _place(dm, Elevator, Vector3i(2, 2, 8), {"path": down})
	lower.linked = [upper]
	upper.linked = [lower]

	# MIDDLE: a plain elevator, and a teleport gate on the back wall leading down to the hall.
	var middle: Array[Vector3i] = [Vector3i(7, 2, 8)]
	_place(dm, Elevator, Vector3i(7, 0, 8), {"path": middle})
	_place(
		dm,
		Gateway,
		Vector3i(7, 2, 10),
		{
			"kind": Gateway.Kind.TELEPORT,
			"edge_dir": Vector3i(0, 0, 1),
			"arrival_tile": Vector3i(7, 0, 3),
		}
	)

	# EAST: the safe area. The back and the far side are walls; the two open sides are railed.
	var east: Array[Vector3i] = [Vector3i(12, 2, 8)]
	_place(dm, Elevator, Vector3i(12, 0, 8), {"path": east})
	var safe: Array = []
	for x in range(11, 15):
		for z in range(7, 11):
			safe.append(Vector3i(x, 2, z))
	dm.safe_areas.mark(safe)
	for z in range(7, 11):
		_place(dm, Guardrail, Vector3i(11, 2, z), {"edge_dir": Vector3i(-1, 0, 0)})
	for x in range(11, 15):
		_place(dm, Guardrail, Vector3i(x, 2, 7), {"edge_dir": Vector3i(0, 0, -1)})

	# The HALL's two-sided gate: from either side it leads to the far corner, and never across to
	# the other side — walk round it for that. Out of step with the middle one.
	_place(
		dm,
		Gateway,
		Vector3i(3, 0, 3),
		{
			"kind": Gateway.Kind.TELEPORT,
			"edge_dir": Vector3i(1, 0, 0),
			"two_sided": true,
			"arrival_tile": Vector3i(14, 0, 0),
			"phase_offset": 1,
		}
	)

	_spawn_rival(dm, &"ravbak", Vector3i(13, 0, 4))
	return Vector3i(7, 0, 0)


static func _abilities(dm) -> Vector3i:
	# A wide room, so that a chase — and the moment it stops — can be watched from a distance.
	_floor_rect(dm, 0, 0, 9, 16)
	# Granted abilities plus exploration objects in the inventory.
	AbilityCatalog.dev_granted = [&"fog_mantel", &"static_camouflage"]
	GameSession.add_object(&"tea_drop", 1)
	GameSession.add_object(&"rune_stone", 2)
	GameSession.add_object(&"torment_veil", 1)
	GameSession.add_object(&"smoke_bomb", 1)  # must stay unavailable during exploration
	# A poison trap to test tea_drop, and a chasing rival to test fog mantel and torment veil.
	_place(dm, Trap, Vector3i(4, 0, 2), {"kind": Trap.Kind.POISON, "revealed": true})
	_spawn_rival(dm, &"ravbak", Vector3i(4, 0, 14))
	return Vector3i(4, 0, 0)


## Rival groups under a dungeon's spawn rules (`data/dungeons/dev_rivals.tres`): a room with six
## spawn points, a fixed rival near the entrance, groups appearing on arrival and then in waves.
## Smoke bombs to run away with, so the whole round trip can be walked: into an encounter, out of
## it, and back to a group that remembers what happened.
static func _rivals(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 9, 13)
	for pillar in [Vector3i(2, 0, 4), Vector3i(6, 0, 4), Vector3i(4, 0, 9)]:
		dm.layout.remove_floor(pillar)
	GameSession.add_object(&"smoke_bomb", 3)
	# Hidden things for Trick to Reveal (érzélak): an encounter ended on an effective Talk reveals
	# the closest one on the map.
	_place(dm, Chest, Vector3i(0, 0, 12))
	_place(dm, Trap, Vector3i(8, 0, 12), {"kind": Trap.Kind.POISON})
	return Vector3i(4, 0, 0)


## What rivals do on the map (`data/dungeons/dev_behaviours.tres`): a corridor with three rooms on
## each side, one group in each, with a reaction and an activity of its own. The walls keep one room
## from noticing what happens in the next. A trap in the corridor is within earshot of the sleeper.
static func _behaviours(dm) -> Vector3i:
	_floor_rect(dm, 5, 0, 2, 20)
	for z in [2, 8, 14]:
		_floor_rect(dm, 0, z, 4, 4)
		_floor_rect(dm, 8, z, 4, 4)
		dm.layout.add_floor(Vector3i(4, 0, z + 1))
		dm.layout.add_floor(Vector3i(7, 0, z + 1))
	_place(dm, Trap, Vector3i(5, 0, 12), {"kind": Trap.Kind.POISON, "revealed": true})
	GameSession.add_object(&"torment_veil", 2)
	GameSession.add_object(&"ravbak_costume", 2)
	return Vector3i(5, 0, 0)


## Water, and the three ways into it. Nobody walks into water on purpose; you fall in, and come
## back up on the emerge tile with the damage of the fall and nothing more.
##
##   ground (y = 0)  x 0..8, z 0..17. A pond at x 2..5, z 3..5; a channel across z 13..15 with a
##                   plank over it at x = 4. The emerge tile is (1, 0, 1), near the start.
##   storey 1        one landing, (7, 1, 9), between two flights of stairs at x = 7.
##   storey 2        a platform at x 2..7, z 6..7. Its north edge is unrailed: west of x = 6 it
##                   overhangs the pond, east of it the ground, so the same step costs the same
##                   10 DEN and ends either in the water or on the floor.
##
## A revealed disarray trap sits at (6, 0, 2), just before the pond's east shore.
static func _water(dm) -> Vector3i:
	_floor_rect_y(dm, 0, 0, 9, 18, 0)
	# The pond: removing the floor and declaring the water. A tile that is water is not a wall.
	for x in range(2, 6):
		for z in range(3, 6):
			_water_tile(dm, Vector3i(x, 0, z))
	# The channel, bank to bank, and the plank across it at x = 4: a bridge laid ON the water, at
	# height 0, so falling off it costs nothing.
	for x in range(0, 9):
		for z in range(13, 16):
			_water_tile(dm, Vector3i(x, 0, z))
	for x in [-1, 9]:
		for z in range(13, 16):
			dm.layout.declare_wall(Vector3i(x, 0, z))  # the bank, so the channel ends in a wall
	for z in range(13, 16):
		var plank := Vector3i(4, 0, z)
		dm.layout.add_floor(plank)
		dm.layout.mark_pit(plank)
		spawn_plank(dm, plank)
		_place(dm, NarrowBridge, plank)
	dm.layout.set_emerge_tile(Vector3i(1, 0, 1))

	# The way up: two flights at x = 7, with a landing between them, to a platform two storeys up.
	_floor_rect_y(dm, 2, 6, 6, 2, 2)  # x 2..7, z 6..7
	dm.layout.add_floor(Vector3i(7, 1, 9))
	for flight in [Vector3i(7, 0, 10), Vector3i(7, 1, 8)]:
		var up: Vector3i = flight
		var down: Vector3i = up + Vector3i(0, 1, 0)
		dm.layout.remove_floor(up)  # a flight's tile is not walkable: you are carried past it
		_place(dm, Stairs, up, {"level_delta": 1, "face_dir": Vector3i(0, 0, -1)})
		_place(dm, Stairs, down, {"level_delta": -1, "face_dir": Vector3i(0, 0, 1)})

	_place(
		dm,
		Trap,
		Vector3i(6, 0, 2),
		{"kind": Trap.Kind.DISARRAY, "revealed": true, "disarray_min": 6, "disarray_max": 8}
	)
	return Vector3i(4, 0, 0)


## A water tile: not floor, and marked as water.
static func _water_tile(dm, tile: Vector3i) -> void:
	dm.layout.remove_floor(tile)
	dm.layout.mark_water(tile)


## "In the Dark": a dungeon flagged dark (`data/dungeons/dev_dark.tres`), PSY left at 0. Sight is
## one tile, rivals out of sight are hidden and announced by a message when they come within
## earshot, and Meditate shows them for 2 moves.
static func _dark(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 5, 13)
	for pillar in [Vector3i(1, 0, 4), Vector3i(3, 0, 7)]:
		dm.layout.remove_floor(pillar)
	_spawn_rival(dm, &"ravbak", Vector3i(2, 0, 8))
	_spawn_rival(dm, &"kalilk", Vector3i(4, 0, 12))
	GameSession.add_object(&"smoke_bomb", 2)
	return Vector3i(2, 0, 0)


## PSY 35: the rungs above 10, 20 and 30 in one room (the rival dungeon, `dev_rivals`). Flight
## lands you off with the group facing you; every rival's Talker chance is lowered; the density of
## a rival is hidden in the turn order; after an encounter an oddity may begin (swapped icons in
## the encyclopaedia: event #3 is marked as past, since no dungeon plays it yet); fragments are
## likelier to be lost on the assembly desk and one more wrong one comes with each batch. The
## dungeon is NOT dark yet: that is above 40.
static func _psy_mid(dm) -> Vector3i:
	var start := _rivals(dm)
	GameSession.psy_score = 35
	GameSession.fired_events[String(BalanceData.current().psy_oddity_after_event)] = true
	return start


## PSY 45: everything above 40. The dungeon is dark, a poisoned player cannot Meditate or use
## objects (tea drop first), rivals have no cooldown turn on the map, the encyclopaedia is closed
## while poisoned, and the teammate refuses the first action of the first encounter, then one
## action in five.
static func _psy_high(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 5, 12)
	_place(dm, Trap, Vector3i(2, 0, 2), {"kind": Trap.Kind.POISON, "revealed": true})
	_spawn_rival(dm, &"ravbak", Vector3i(2, 0, 9))
	_spawn_rival(dm, &"kalilk", Vector3i(0, 0, 11))
	GameSession.add_object(&"tea_drop", 2)
	GameSession.add_object(&"smoke_bomb", 2)
	GameSession.psy_score = 45
	return Vector3i(2, 0, 0)


## Afflictions that reach the encounter. A revealed disarray trap, then a revealed poison trap,
## then a rival right behind them, so that the poison has not run out when the encounter opens.
## Poison ticks once a round and can
## end the encounter; disarray turns some of your actions into another kind. A tea drop cures
## the poison, on the map or in the encounter.
static func _afflictions(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 3, 7)
	_place(
		dm,
		Trap,
		Vector3i(1, 0, 1),
		{"kind": Trap.Kind.DISARRAY, "revealed": true, "disarray_min": 8, "disarray_max": 10}
	)
	_place(dm, Trap, Vector3i(1, 0, 2), {"kind": Trap.Kind.POISON, "revealed": true})
	_spawn_rival(dm, &"ravbak", Vector3i(1, 0, 4))
	GameSession.add_object(&"tea_drop", 1)
	return Vector3i(1, 0, 0)


## Forlorn rivals, and rivals carrying objects. The odds are forced to 100 % for this scenario
## (`forlorn_chance`, `rival_object_chance`), so every group on the map is Forlorn and carries
## what its species can. Examine to read the objects, Steal (a granop teammate) to take one,
## Altruism to destroy one; Static Camouflage shows the groups, Forlorn ones marked.
static func _forlorn_objects(dm) -> Vector3i:
	_override_balance(&"forlorn_chance", 1.0)
	_override_balance(&"rival_object_chance", 1.0)
	_floor_rect(dm, 0, 0, 9, 13)
	for pillar in [Vector3i(2, 0, 4), Vector3i(6, 0, 4), Vector3i(4, 0, 9)]:
		dm.layout.remove_floor(pillar)
	AbilityCatalog.dev_granted = [&"static_camouflage"]
	GameSession.add_object(&"smoke_bomb", 3)
	GameSession.add_object(&"spade", 2)
	GameSession.add_object(&"tea_drop", 2)
	return Vector3i(4, 0, 0)


## The Coal Vetch in a dungeon (`dev_coal_vetch`): a corridor 20 tiles long. An agent arrives at
## the far end on turn 8, another on turn 20, and each walks the shortest path to you; reaching
## you costs 20 DEN each. The corruptible agent stands at the side of the corridor: face it to
## pay objects and delay the agents still to come, the price rising by one each time.
static func _coal_vetch(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 3, 20)
	GameSession.add_object(&"spade", 3)
	GameSession.add_object(&"tea_drop", 3)
	GameSession.add_object(&"rune_stone", 3)
	return Vector3i(1, 0, 0)


## DEV: the three small dungeons of the world map, enough to walk the whole loop. The first has its
## main exit at the far end and a secondary one on the side, which opens the bonus dungeon; a chest,
## a rearming trap, examinable decor and rivals, so that what a second visit keeps can be seen.
static func _world_first(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 5, 11)
	for pillar in [Vector3i(1, 0, 4), Vector3i(3, 0, 7)]:
		dm.layout.remove_floor(pillar)
	dm.layout.add_exit(Vector3i(2, 0, 10))
	dm.layout.add_exit(Vector3i(4, 0, 5))
	_place(dm, Chest, Vector3i(0, 0, 2))
	_place(dm, Trap, Vector3i(2, 0, 3), {"kind": Trap.Kind.POISON, "reactivates": true})
	_place(dm, ExaminableDecor, Vector3i(0, 0, 6))
	return Vector3i(2, 0, 0)


static func _world_next(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 3, 9)
	dm.layout.add_exit(Vector3i(1, 0, 8))
	return Vector3i(1, 0, 0)


static func _world_bonus(dm) -> Vector3i:
	_floor_rect(dm, 0, 0, 5, 5)
	_place(dm, Chest, Vector3i(2, 0, 3))
	_place(dm, ExaminableDecor, Vector3i(0, 0, 4), {"decor_type": 2})
	return Vector3i(2, 0, 0)
