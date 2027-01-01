## The bodies of water of a dungeon, and the tile each one hands back whoever falls into it.
##
## A body is the water tiles that touch by a side on one storey: a river, a lake, a pond. The water
## under a bridge plank counts, so a plank does not cut a river in two. In `rules.cfg`:
##
## [codeblock]
## [water]
## emerge="F25@0"                     ; for every body not named below
## emerge_from={"M15@0": "N18@0"}     ; any one tile of the body: where one comes back up
## [/codeblock]
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const Kinds := preload("res://scripts/dungeon/dungeon_kinds.gd")
const DungeonLayout := preload("res://scripts/exploration/dungeon_layout.gd")


## The tiles of the body holding `tile`, in reading order; empty when it is not water.
## `water` is a set of tiles (Vector3i -> true), as plans and layouts keep it.
static func body_at(tile: Vector3i, water: Dictionary) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if not water.has(tile):
		return out
	var seen := {tile: true}
	out.append(tile)
	var i := 0
	while i < out.size():
		for d in DungeonLayout.NEIGHBOURS:
			var next: Vector3i = out[i] + d
			if water.has(next) and not seen.has(next):
				seen[next] = true
				out.append(next)
		i += 1
	out.sort_custom(_reads_before)
	return out


## Every body, each an Array[Vector3i], in the reading order of their first tiles.
static func bodies(water: Dictionary) -> Array:
	var out := []
	var seen := {}
	for tile in water:
		if seen.has(tile):
			continue
		var body := body_at(tile, water)
		for t in body:
			seen[t] = true
		out.append(body)
	out.sort_custom(func(a, b): return _reads_before(a[0], b[0]))
	return out


## The emerge tile for the bodies `rules` does not name, or null.
static func default_emerge(rules: Dictionary) -> Variant:
	return _tile(rules.get("water", {}).get("emerge", ""))


## `emerge_from` as written: text -> text, or an empty Dictionary.
static func written_links(rules: Dictionary) -> Dictionary:
	var links = rules.get("water", {}).get("emerge_from", {})
	return links if links is Dictionary else {}


## The bodies that have an emerge tile of their own: a tile of the body -> its emerge tile. What
## cannot be read is left out; the validator reports it.
static func links(rules: Dictionary) -> Dictionary:
	var out := {}
	var written := written_links(rules)
	for key in written:
		var from = _tile(key)
		var to = _tile(written[key])
		if from != null and to != null:
			out[from] = to
	return out


## Water tile -> the tile one comes back up on, for every water tile that has one.
static func emerge_by_tile(water: Dictionary, rules: Dictionary) -> Dictionary:
	var out := {}
	var fallback = default_emerge(rules)
	if fallback != null:
		for tile in water:
			out[tile] = fallback
	var own := links(rules)
	for anchor in own:
		for tile in body_at(anchor, water):
			out[tile] = own[anchor]
	return out


## Every emerge tile the rules name, the default included: Vector3i -> true.
static func emerge_tiles(rules: Dictionary) -> Dictionary:
	var out := {}
	var fallback = default_emerge(rules)
	if fallback != null:
		out[fallback] = true
	for tile in links(rules).values():
		out[tile] = true
	return out


static func _tile(text) -> Variant:
	return Kinds.parse_tile(String(text), 0) if text is String and text != "" else null


static func _reads_before(a: Vector3i, b: Vector3i) -> bool:
	return [a.y, a.z, a.x] < [b.y, b.z, b.x]
