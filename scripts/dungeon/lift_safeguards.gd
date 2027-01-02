## The design doc's safeguards for an area reached by lift, as the dungeon validator checks them
## (`LIFT_NO_SAFEGUARD`).
##
## A platform stays where it was last left, so whoever falls out of the area it serves finds it
## gone. Each such area needs another route, a teleport gate leading out of it, or to be a safe area
## throughout.
##
## Another lift is another route only when the two are linked both ways and start at opposite ends:
## one of them then always waits outside. Two that are not linked can both be left at the far end.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted


## The lifts of `plan` that have a path: `{tile, far, linked, source}`, `tile` being where the
## platform starts.
static func lifts(plan) -> Array:
	var out: Array = []
	for p in plan.placements:
		var path: Array = p["props"].get("path", [])
		if p["kind"] == &"lift" and not path.is_empty():
			(
				out
				. append(
					{
						"tile": p["tile"],
						"far": path[-1],
						"linked": p["props"].get("linked", []),
						"source": p["source"],
					}
				)
			)
	return out


## The lifts of `plan` whose area has no safeguard, as [method lifts] gives them. `reach` is the
## validator's walk, `(start, links) -> {tile: true}`; `fixed_links` are its links but the lifts'.
static func missing(plan, reach: Callable, fixed_links: Dictionary) -> Array:
	var out: Array = []
	var safe: Dictionary = plan.tiles_with_tag("safe")
	var all := lifts(plan)
	for lift in all:
		var far: Vector3i = lift["far"]
		if not plan.is_floor(far):
			continue  # said by `LIFT_END_NOT_FLOOR`
		var links := fixed_links.duplicate(true)
		for other in all:
			if lift["linked"].has(other["tile"]) and other["linked"].has(lift["tile"]):
				# With this platform gone to its far end, the other one waits at its own.
				links[other["far"]] = links.get(other["far"], []) + [other["tile"]]
		var outside: Dictionary = reach.call(lift["tile"], links)
		if plan.has_entrance:
			outside.merge(reach.call(plan.entrance, links))
		if outside.has(far):
			continue
		var area := {}
		for tile in reach.call(far, links):
			if not outside.has(tile):
				area[tile] = true
		if not safe.has_all(area.keys()) and not _gate_leads_out(plan, area, outside):
			out.append(lift)
	return out


static func _gate_leads_out(plan, area: Dictionary, outside: Dictionary) -> bool:
	for p in teleport_gates(plan):
		if not outside.has(p["props"].get("arrival")):
			continue
		for side in gate_sides(p):
			if area.has(side):
				return true
	return false


## The placements of the teleport gates that say which edge they sit on.
static func teleport_gates(plan) -> Array:
	var out: Array = []
	for p in plan.placements:
		var props: Dictionary = p["props"]
		if p["kind"] == &"gate" and props.get("type") == "teleport" and props.has("edge"):
			out.append(p)
	return out


## The tiles a teleport gate is entered from.
static func gate_sides(p: Dictionary) -> Array:
	var tile: Vector3i = p["tile"]
	return [tile, tile + p["props"]["edge"]] if p["props"].get("two_sided", false) else [tile]
