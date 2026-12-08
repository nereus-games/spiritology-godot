## What a dungeon lays down as it is entered, from the `[spawn_at_entry]` and `[conditions]`
## sections of its `rules.cfg` (see docs/dungeon-tooling.md):
##
## ```
## [spawn_at_entry]
## rivals=10              ; groups on spawn points at the first entry (DungeonConfig.initial_spawns)
## examinable_decor=13    ; examinable decor drawn on free tiles
## traps=4                ; traps drawn on free tiles
## decor_types=[...]      ; optional: the decor types drawn from (all three by default)
## trap_types=[...]       ; optional: the trap types drawn from (all three by default)
##
## [conditions]
## decor_on_first_visit=false          ; the decor is drawn from the second visit on
## rivals_require_item="encyclopaedia" ; no rival spawns while the duo lacks this key item
## ```
##
## Drawn once per game, not once per visit: the design doc ("Exit + Reentry") has a dungeon's
## environment and examinable decor "remain the same" on reentry. The drawn traps are kept by
## `dungeon_state.gd` as a list of their own (level design would not build them again); the drawn
## decor joins the dungeon's decor, which that state keeps already; and
## [member DungeonManager.visit] records what has been drawn so far.
##
## Where: [method candidate_tiles], floor that level design left bare and that the player can
## reach. Never the entrance or an exit, a safe area, a mechanism or any other placement, a
## staircase or its two ends, a lift's path, a teleport gate's arrival, water or the tile the player
## comes out of it on, nor a tile tagged `unreachable_ok`. At entry, a candidate a mechanism or
## somebody stands on is skipped as well, and so is the player's tile.
##
## A dungeon built by code (a test scenario) has no rules: everything is allowed and nothing drawn.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const Kinds := preload("res://scripts/dungeon/dungeon_kinds.gd")
## Loaded when needed rather than preloaded: the validator preloads this script.
const VALIDATOR_PATH := "res://scripts/dungeon/dungeon_validator.gd"
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const ExaminableDecor := preload("res://scripts/exploration/mechanisms/examinable_decor.gd")

const DECOR_TYPES := ["gooey_marks", "posters", "scratch_marks"]
const TRAP_TYPES := ["disarray", "teleport", "poison"]

## The dungeon's `rules.cfg`, section -> key -> value. Empty for a test scenario.
var rules: Dictionary = {}

## Which visit this is: 1 for the first.
var visit_number := 1


func _init(p_rules: Dictionary = {}, p_visit_number: int = 1) -> void:
	rules = p_rules
	visit_number = p_visit_number


func _rule(section: String, key: String, fallback):
	return rules.get(section, {}).get(key, fallback)


## The key item rivals wait for, or empty when they wait for nothing.
func rivals_item() -> StringName:
	return StringName(str(_rule("conditions", "rivals_require_item", "")))


## Whether rival groups may spawn right now. Read live, so that a dungeon whose rivals wait for the
## encyclopaedia starts its waves the turn it is given.
func rivals_allowed() -> bool:
	var item := rivals_item()
	return item == &"" or GameSession.has_key_item(item)


## Whether this visit may draw the examinable decor.
func decor_allowed() -> bool:
	return visit_number > 1 or bool(_rule("conditions", "decor_on_first_visit", true))


func decor_count() -> int:
	return maxi(0, int(_rule("spawn_at_entry", "examinable_decor", 0)))


func trap_count() -> int:
	return maxi(0, int(_rule("spawn_at_entry", "traps", 0)))


## Draws into `dm` what this entry lays down, as far as `record` ([member DungeonManager.visit])
## says it has not been drawn yet, and updates `record`. Returns the mechanisms placed.
func draw(dm, record: Dictionary, start: Vector3i, rng: RandomNumberGenerator) -> Array:
	var placed: Array = []
	var free := _free_tiles(dm, start)
	if not bool(record.get("traps_drawn", false)) and trap_count() > 0:
		var kinds := _types("trap_types", TRAP_TYPES)
		var traps: Array = record.get("traps", [])
		for tile in _take(free, trap_count(), rng):
			var kind: String = kinds[rng.randi_range(0, kinds.size() - 1)]
			placed.append(place_trap(dm, tile, kind))
			traps.append({"tile": [tile.x, tile.y, tile.z], "type": kind})
		record["traps"] = traps
		record["traps_drawn"] = true
	if not bool(record.get("decor_drawn", false)) and decor_count() > 0 and decor_allowed():
		var types := _types("decor_types", DECOR_TYPES)
		# Decor hangs on walls: only tiles in front of one take it, when there are any.
		var walled: Array[Vector3i] = []
		for tile in free:
			if not wall_sides(dm, tile).is_empty():
				walled.append(tile)
		var pool := walled if not walled.is_empty() else free
		for tile in _take(pool, decor_count(), rng):
			var type: String = types[rng.randi_range(0, types.size() - 1)]
			placed.append(place_decor(dm, tile, type, pick_wall(dm, tile, rng)))
		record["decor_drawn"] = true
	return placed


## A trap of `kind` (a name of [constant TRAP_TYPES]) on `tile`.
static func place_trap(dm, tile: Vector3i, kind: String) -> Node:
	var trap := Trap.new()
	trap.kind = Trap.Kind[kind.to_upper()]
	trap.position = dm.tile_to_world(tile)
	dm.add_child(trap)
	return trap


## A piece of examinable decor of `type` (a name of [constant DECOR_TYPES]) on `tile`, hanging on
## the wall on its `wall` side (none: standing on the tile).
static func place_decor(dm, tile: Vector3i, type: String, wall := Vector3i.ZERO) -> Node:
	var piece := ExaminableDecor.new()
	piece.decor_type = ExaminableDecor.DecorType[type.to_upper()]
	piece.wall_dir = wall
	piece.position = dm.tile_to_world(tile)
	dm.add_child(piece)
	return piece


## The sides of `tile` a plain wall stands on, in a fixed order. A wall that carries a mechanism
## (a cracked wall) is no place for decor.
static func wall_sides(dm, tile: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for d in [Vector3i(0, 0, -1), Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(-1, 0, 0)]:
		var n: Vector3i = tile + d
		if not dm.mechanisms_at(n).is_empty():
			continue
		if dm.layout.is_wall(n) or dm.layout.is_declared_wall(n):
			out.append(d)
	return out


## One of the walls of `tile` drawn at random, or zero when it has none.
static func pick_wall(dm, tile: Vector3i, rng: RandomNumberGenerator) -> Vector3i:
	var sides := wall_sides(dm, tile)
	if sides.is_empty():
		return Vector3i.ZERO
	return sides[rng.randi_range(0, sides.size() - 1)]


func _types(key: String, fallback: Array) -> Array:
	var listed = _rule("spawn_at_entry", key, fallback)
	if typeof(listed) != TYPE_ARRAY:
		return fallback
	var out: Array = []
	for t in listed:
		if fallback.has(String(t)):
			out.append(String(t))
	return out if not out.is_empty() else fallback


## Up to `count` tiles taken at random out of `free`, which loses them.
static func _take(free: Array[Vector3i], count: int, rng: RandomNumberGenerator) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	while out.size() < count and not free.is_empty():
		var index := rng.randi_range(0, free.size() - 1)
		out.append(free[index])
		free.remove_at(index)
	return out


## The candidates nothing stands on right now, the player's tile left out.
func _free_tiles(dm, start: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if dm.plan == null:
		return out
	for tile in candidate_tiles(dm.plan):
		if tile == start or not dm.mechanisms_at(tile).is_empty():
			continue
		if dm.occupant_at(tile) != null or dm.safe_areas.has(tile):
			continue
		out.append(tile)
	return out


## Where a piece drawn at entry may stand, as level design left the dungeon: see the class
## description. Sorted, so that a seeded draw is reproducible. Also the pool examined decor is
## replaced from on a later visit when the dungeon's config names none
## ([member DungeonConfig.decor_spots]). `reached` is what the validator's model reaches from the
## entrance, computed when not given.
static func candidate_tiles(plan, reached: Dictionary = {}) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if not plan.has_entrance:
		return out
	var excluded := {plan.entrance: true}
	for exit in plan.exits:
		excluded[exit] = true
	excluded.merge(plan.tiles_with_tag("safe"))
	excluded.merge(plan.tiles_with_tag("unreachable_ok"))
	var emerge = plan.rule("water", "emerge")
	if emerge != null:
		var t = Kinds.parse_tile(String(emerge), 0)
		if t != null:
			excluded[t] = true
	for p in plan.placements:
		var tile: Vector3i = p["tile"]
		var props: Dictionary = p["props"]
		excluded[tile] = true
		match p["kind"]:
			&"stairs":
				if props.has("face"):
					var dy := 1 if props.get("dir", "up") == "up" else -1
					excluded[tile - props["face"]] = true
					excluded[tile + props["face"] + Vector3i(0, dy, 0)] = true
			&"lift":
				for step in props.get("path", []):
					excluded[step] = true
			&"gate":
				if props.has("arrival"):
					excluded[props["arrival"]] = true
	for tile in plan.tile_props:
		if plan.tile_props[tile].has("exit_edge") or plan.tile_props[tile].has("tags"):
			excluded[tile] = true
	if reached.is_empty():
		reached = load(VALIDATOR_PATH).new().reachable_from_entrance(plan)
	for tile in plan.floor_tiles:
		if reached.has(tile) and not excluded.has(tile) and not plan.water_tiles.has(tile):
			out.append(tile)
	out.sort_custom(_tile_less)
	return out


static func _tile_less(a: Vector3i, b: Vector3i) -> bool:
	if a.y != b.y:
		return a.y < b.y
	if a.z != b.z:
		return a.z < b.z
	return a.x < b.x
