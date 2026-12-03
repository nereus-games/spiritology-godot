## A dungeon's SAFE AREAS, from the design doc's "Elevators": every area reached by elevator needs
## a safeguard against its platform being left stranded at the far end, and a safe area is one of
## them. Nothing in it can get the player devitalised — no rival, no ledge to fall from, no trap —
## and the player cannot be taken out of it against their will, so they always leave it the way
## they came in.
##
## Level design DECLARES the area ([method mark]); the game keeps rivals out of it
## ([method rival_may_enter]), and [method violations] reports whatever level design put in it
## that has no business there.
##
## Held by the [DungeonManager] as [member DungeonManager.safe_areas].
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const DungeonLayout := preload("res://scripts/exploration/dungeon_layout.gd")
## The four tiles beside one on the same floor; see [constant DungeonLayout.NEIGHBOURS].
const NEIGHBOURS := DungeonLayout.NEIGHBOURS

var _dungeon
# tile:Vector3i -> true.
var _tiles: Dictionary = {}


func _init(dungeon) -> void:
	_dungeon = dungeon


## Declares tiles as part of a safe area.
func mark(tiles: Array) -> void:
	for tile in tiles:
		_tiles[tile] = true


func has(tile: Vector3i) -> bool:
	return _tiles.has(tile)


## The safe tiles (tile -> true). Read-only: this is the live dictionary.
func tiles() -> Dictionary:
	return _tiles


## Whether a rival may step onto `tile`: not into a safe area, nor onto a mechanism that would
## carry it into one — an elevator, stairs.
func rival_may_enter(tile: Vector3i) -> bool:
	if _tiles.has(tile):
		return false
	for m in _dungeon.mechanisms_at(tile):
		if m.has_method("far_end") and _tiles.has(m.far_end()):
			return false
		if m.has_level_link() and _tiles.has(m.level_link_to()):
			return false
	return true


## What breaks a safe area, one line per fault, for the checks and for level design: a hazard on
## one of its tiles, an unrailed ledge on its edge, a rival spawn point inside it, a platform
## elsewhere linked to one serving it. Empty when every area holds.
func violations() -> Array[String]:
	var faults: Array[String] = []
	for safe_tile in _tiles:
		if not _dungeon.is_floor(safe_tile):
			faults.append("%s: safe tile with no floor" % safe_tile)
		for m in _dungeon.mechanisms_at(safe_tile):
			if m.is_hazard():
				faults.append(
					"%s: hazard in a safe area (%s)" % [safe_tile, m.get_script().resource_path]
				)
		for d in NEIGHBOURS:
			var n: Vector3i = safe_tile + d
			if _dungeon.is_floor(n) or _dungeon.is_edge_blocked(safe_tile, n):
				continue
			if _dungeon.layout.is_bottomless(n) or _dungeon.layout.fall_landing(n) != n:
				faults.append("%s -> %s: ledge with no railing" % [safe_tile, n])
	var config: DungeonConfig = _dungeon.config
	if config != null:
		for point in config.spawn_points:
			if _tiles.has(point):
				faults.append("%s: rival spawn point in a safe area" % point)
		for group in config.fixed_groups:
			if group != null and _tiles.has(group.tile):
				faults.append("%s: fixed rival group in a safe area" % group.tile)
	# A linked platform moves on someone else's step. It leaves its rider behind, but one serving
	# a safe area could still be taken away from it — and with it the way out.
	for m in _dungeon.get_children():
		if not ("linked" in m):
			continue
		for other in m.linked:
			if is_instance_valid(other) and platform_serves(_tiles, other.tile, other.far_end()):
				faults.append("%s: moves a platform serving a safe area" % m.tile)
	return faults


## Whether a lift platform standing on `platform_tile` and running to `far_end` serves one of the
## `safe` tiles (tile -> true). Shared with the dungeon validator's `LIFT_LINKED_SAFE`.
static func platform_serves(safe: Dictionary, platform_tile: Vector3i, far_end: Vector3i) -> bool:
	return safe.has(platform_tile) or safe.has(far_end)
