## Checks a [DungeonPlan] against the design doc's level-design rules, and reports every fault
## at once rather than the first.
##
## An issue is a Dictionary: `severity` ("error" or "warning"), `code`, `tile` (a Vector3i, or
## null), `source` (file and line, when the fault comes from a file) and `args`. [method message]
## gives the English line the command-line tool prints. The editor will show the same issues
## through translation keys of its own.
##
## Reachability is walked forward from the entrance, through what the game allows: steps between
## floor tiles not barred by a guardrail, stairs, lifts, teleport gates, cracked walls (the
## ability is taken as available) and falls — a tile that can only be reached by falling is
## still reached. A region nothing reaches is an ERROR unless the notes say otherwise: tag a
## tile or a zone `unreachable_ok`.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const Kinds := preload("res://scripts/dungeon/dungeon_kinds.gd")
const WaterBodies := preload("res://scripts/dungeon/water_bodies.gd")
const LiftSafeguards := preload("res://scripts/dungeon/lift_safeguards.gd")
const Writer := preload("res://scripts/dungeon/dungeon_map_writer.gd")

const Reactions := preload("res://scripts/moods/reactions.gd")
const DungeonLayout := preload("res://scripts/exploration/dungeon_layout.gd")
const SafeAreas := preload("res://scripts/exploration/safe_areas.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")
const DungeonEntry := preload("res://scripts/exploration/dungeon_entry.gd")
const DungeonEvents := preload("res://scripts/exploration/dungeon_events.gd")
const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")
## The four tiles beside one on the same floor; see [constant DungeonLayout.NEIGHBOURS].
const NEIGHBOURS := DungeonLayout.NEIGHBOURS

const MESSAGES := {
	"NO_DIRECTORY": "no directory for this dungeon: %s",
	"NO_MAP_FILES": "no floor_*.map file in %s",
	"UNKNOWN_SECTION": "unknown section [%s]",
	"LINE_OUTSIDE_SECTION": "line outside any section: %s",
	"MISSING_FLOOR_Y": "no `y = N` in [floor]",
	"BAD_LINE": "cannot read this line: %s",
	"BAD_TILE": "not a tile: %s",
	"BAD_VALUE": "bad value: %s",
	"UNCLOSED_QUOTE": "unclosed quote: %s",
	"LEGEND_CORE_CHAR": "'%s' is a grid character and cannot be redefined",
	"UNKNOWN_KIND": "unknown kind '%s'",
	"UNKNOWN_CHAR": "'%s' is not in the legend",
	"DUPLICATE_ENTRANCE": "a second entrance (E)",
	"NO_ENTRANCE": "the dungeon has no entrance (E)",
	"UNKNOWN_PROP": "kind '%s' has no property '%s' (use custom.<name> for a special case)",
	"ASSET_MISSING": "asset does not exist: %s",
	"BOTTOMLESS_HOLE": "a hole with nothing below it",
	"WALL_NOT_DRAWN": "%d empty cell(s) beside floor, nothing below: walls in the game (from %s)",
	"STAIRS_APPROACH": "the tile before the stairs is not floor",
	"STAIRS_DESTINATION": "the stairs lead to %s, which is not floor",
	"STAIRS_ABOVE": "the tile directly above the stairs is floor",
	"STAIRS_ABOVE_TAKEN": "the tile directly above the stairs is not empty: %s",
	"STAIRS_FACE": "stairs need `face=N|E|S|W`",
	"DECOR_ON_WALL": "decor on a wall tile hides the wall: list it on the floor in front, `wall=`",
	"DECOR_WALL_MISSING": "the decor hangs on its %s side, where there is no wall",
	"DECOR_NOT_FLOOR": "decor hung on a wall must stand on floor, in front of it",
	"BRIDGE_NOT_PIT": "a bridge plank on a tile that is not a pit",
	"BRIDGE_NO_GAP": "a bridge over nothing: no floor or water below",
	"BRIDGE_NOT_OVER_WATER": "the bridge says `over=water` but the tile has no water",
	"BRIDGE_NO_AXIS": "a bridge needs `axis=ns|ew`: the way it is crossed",
	"BRIDGE_END_NOT_FLOOR": "the bridge leads onto %s, which is neither floor nor stairs",
	"WATER_NO_EMERGE": "this body of water has no emerge tile (`[water]` in rules.cfg)",
	"WATER_BAD_LINK":
	'`emerge_from` links "%s" to "%s": the first must be water, the second a tile',
	"WATER_TWO_EMERGES": "this body of water has two emerge tiles: %s and %s",
	"WATER_EMERGE_NOT_FLOOR": "the tile the player emerges on (%s) is not floor",
	"WATER_NO_WAY_BACK": "after falling into the water there is no way back to the entrance",
	"WAIVER_UNUSED": "the waiver '%s' matches no fault any more: remove it from rules.cfg",
	"EXIT_NO_EDGE": "an exit or entrance with no `exit_edge`: nobody knows which way to leave",
	"EXIT_EDGE_INSIDE": "the exit leads across `exit_edge` onto %s, which is floor, not outside",
	"ENTRANCE_NO_FACING": "the entrance has no `facing`",
	"BAD_RULES_FILE": "rules.cfg cannot be read (error %d)",
	"SPAWN_POINTS_SHORT": "%d rivals spawn at entry but only %d basic rival spawn points exist",
	"BRIDGE_NO_WAY_BACK": "after a fall from this bridge there is no way back to the entrance",
	"LIFT_NO_PATH": "a lift with no `path`",
	"LIFT_END_NOT_FLOOR": "the lift's far end %s is not floor",
	"LIFT_NO_SAFEGUARD":
	"only this lift reaches %s: add another route, a teleport gate out, or make it a safe area",
	"GATE_NO_ARRIVAL": "a teleport gate with no `arrival`",
	"GATE_ARRIVAL_NOT_FLOOR": "the teleport gate arrives on %s, which is not floor",
	"GATE_ARRIVAL_HAS_GATE":
	"the teleport gate arrives on %s, which has a teleport gate of its own",
	"GATE_SIDE_NOT_FLOOR": "the teleport gate is entered from %s, which is not floor",
	"GATE_NOT_AGAINST_WALL":
	"a one-sided teleport gate stands against a wall, and %s is none (or `two_sided=true`)",
	"GATE_NO_EDGE": "a gate or guardrail needs `edge=N|E|S|W`",
	"TELEPORT_INTO_RESTRICTED": "a teleport lands on %s, in a no_teleport zone",
	"CRACKED_WALL_THICKNESS": "a cracked wall is one tile thick: no floor on both sides of it",
	"SAFE_NO_FLOOR": "a safe tile with no floor",
	"SAFE_HAZARD": "a hazard (%s) in a safe area",
	"SAFE_LEDGE": "a safe tile has an unrailed ledge towards %s",
	"SPAWN_NOT_FLOOR": "%s: not a floor tile",
	"SPAWN_IN_SAFE_AREA": "%s: inside a safe area",
	"MOOD_REACTION": "a placed group's mood (%s) does not go with its reaction (%s)",
	"PATROL_NO_PATH": "a patrol with no path: it needs two tiles at least",
	"PATROL_NOT_FLOOR": "a patrol goes through %s, which is not a floor tile",
	"EXIT_UNREACHABLE": "an exit that cannot be reached from the entrance",
	"UNREACHABLE": "%d floor tile(s) cannot be reached from the entrance (from %s)",
	"LIFT_LINKED_SAFE": "a linked lift moves the platform at %s, which serves a safe area",
	"GATE_BAD_PATTERN":
	'a gate\'s `pattern` lists `closed` and `open`, one per turn, `open` at least once: "%s"',
	"GATE_COST_NO_RATE": "a locked gate asks for %s, which has no rate at the %s tier",
	"GATE_COST_TIER": "a locked gate costs %d, but its tier asks %d",
	"EVENT_UNDEFINED": "the event area names '%s', which has no [event.%s] in rules.cfg",
	"EVENT_BAD_STEPS": "the event area's custom.event_steps is not a whole number: %s",
	"VETCH_TURNS_MISMATCH": "%d Coal Vetch arrival point(s) but %d turn(s) in [coal_vetch]",
	"VETCH_ON_SPAWN_POINT": "%s: a Coal Vetch arrival point on a normal rival spawn point",
	"ENTRY_TILES_SHORT": "%d decor and trap(s) to draw at entry but only %d free tile(s)",
}

var _plan
## Water tile -> where whoever falls into it comes back up.
var _emerge: Dictionary = {}
var _config
var _issues: Array = []
# Directed links that are not a plain step: tile -> Array[Vector3i].
var _links: Dictionary = {}
# The same without the lifts, whose platform may be away.
var _fixed_links: Dictionary = {}
# Edges (canonical key) -> "block" for a guardrail or a teleport gate.
var _blocked_edges: Dictionary = {}


## All issues for `plan`: the parser's own, then the rules'. `config` is the dungeon's
## [DungeonConfig] when it has one.
func validate(plan, config = null) -> Array:
	_plan = plan
	_emerge = WaterBodies.emerge_by_tile(plan.water_tiles, plan.rules)
	_config = config
	_issues = plan.issues.duplicate()
	_links.clear()
	_blocked_edges.clear()
	# Said once: a missing folder or an empty one is the parser's to report.
	if not plan.has_entrance and not _issues.any(_says_nothing_to_enter):
		_add("error", "NO_ENTRANCE", null)
	_check_props_and_assets()
	_check_holes()
	_check_undrawn_walls()
	_index_edges_and_links()
	_check_stairs()
	_check_decor()
	_check_water()
	_check_bridges()
	_check_lifts()
	_check_lift_safeguards()
	_check_gates()
	_check_cracked_walls()
	_check_reachability()
	_check_exits()
	_check_safe_areas()
	_check_linked_lifts()
	_check_gate_costs()
	_check_gate_patterns()
	_check_events()
	_check_entry_rules()
	_check_arrival_points()
	_check_config()
	_apply_waivers()
	return _issues


## Every tile the validator's model reaches from the entrance of `plan` (Vector3i -> true), empty
## when there is none. Read-only, and independent of [method validate]: the preview tools use it to
## count the reachable tiles and to compare the model with the engine's own walk.
func reachable_from_entrance(plan) -> Dictionary:
	_plan = plan
	_emerge = WaterBodies.emerge_by_tile(plan.water_tiles, plan.rules)
	_links.clear()
	_blocked_edges.clear()
	var kept := _issues
	_issues = []
	_index_edges_and_links()
	_issues = kept
	return _reach(plan.entrance) if plan.has_entrance else {}


## Faults the dungeon's own `rules.cfg` says to tolerate for now, under `[waive]`: a key is an issue
## code, or `CODE:tile` (`UNREACHABLE:F27@0`) for one place only, and its value is the reason, which
## is required. A waived error is still reported, as a warning that carries the reason, so that it
## cannot be forgotten — and so that CI passes on a dungeon whose known faults are written down.
func _apply_waivers() -> void:
	var waivers: Dictionary = _plan.rules.get("waive", {})
	if waivers.is_empty():
		return
	var used := {}
	for issue in _issues:
		if issue["severity"] != "error":
			continue
		var code: String = issue["code"]
		var key := ""
		if waivers.has(code):
			key = code
		elif issue["tile"] != null:
			for k in waivers:
				var at := String(k).find(":")
				if at > 0 and String(k).substr(0, at) == code:
					var t = Kinds.parse_tile(String(k).substr(at + 1), 0)
					if t != null and t == issue["tile"]:
						key = k
						break
		if key != "":
			issue["severity"] = "warning"
			issue["waived"] = String(waivers[key])
			used[key] = true
	# A waiver that matches nothing is a fault that got fixed: say so, so the line gets removed.
	for k in waivers:
		if not used.has(k):
			_add("warning", "WAIVER_UNUSED", null, [String(k)], "rules.cfg")


static func _says_nothing_to_enter(issue: Dictionary) -> bool:
	return issue["code"] in ["NO_ENTRANCE", "NO_DIRECTORY", "NO_MAP_FILES"]


## The English line for an issue.
static func message(issue: Dictionary) -> String:
	var text: String = MESSAGES.get(issue["code"], issue["code"])
	var args: Array = issue["args"]
	if args.size() > 0 and text.contains("%"):
		text = text % args
	return text


## "error  floor_00.map:12  D5@0  message", one line per issue.
static func format_issue(issue: Dictionary) -> String:
	var where := ""
	if issue["tile"] != null:
		var t: Vector3i = issue["tile"]
		where = "  " + _tile_label(t)
	var text := "%-7s %s%s  %s" % [issue["severity"], issue["source"], where, message(issue)]
	if issue.has("waived"):
		text += "  [waived: %s]" % issue["waived"]
	return text


## A tile as the maps, the waivers and the editor name it: `AB24@0`.
static func _tile_label(tile: Vector3i) -> String:
	return "%s@%d" % [Writer.cell_name(tile.x, tile.z), tile.y]


static func error_count(issues: Array) -> int:
	var n := 0
	for i in issues:
		if i["severity"] == "error":
			n += 1
	return n


# --------------------------------------------------------------------------
# Rules
# --------------------------------------------------------------------------


func _check_props_and_assets() -> void:
	for p in _plan.placements:
		for name in p["props"]:
			if Kinds.prop_type(p["kind"], name) == "":
				_add("warning", "UNKNOWN_PROP", p["tile"], [p["kind"], name], p["source"])
		_check_asset(p["props"], p["tile"], p["source"])
	for tile in _plan.tile_props:
		_check_asset(_plan.tile_props[tile], tile, "")


func _check_asset(props: Dictionary, tile: Vector3i, source: String) -> void:
	var asset: String = props.get("asset", "")
	if asset != "" and not ResourceLoader.exists(asset):
		_add("error", "ASSET_MISSING", tile, [asset], source)


## A hole nothing catches is a level-design mistake. `player_controller.gd`'s `fall_forever` is the
## runtime guardrail for the same fault.
func _check_holes() -> void:
	for tile in _plan.hole_tiles:
		if _plan.fall_landing(tile) == tile:
			_add("error", "BOTTOMLESS_HOLE", tile)


## An empty cell beside floor, with no floor or water under it, is no ledge: the game draws a wall
## there ([method DungeonLayout.derive_wall_tiles]) that the map does not show. The map should say
## which it is, `#` a wall or `:` a hole. Said once per storey.
func _check_undrawn_walls() -> void:
	var by_storey := {}
	for tile in undrawn_walls(_plan):
		if not by_storey.has(tile.y):
			by_storey[tile.y] = []
		by_storey[tile.y].append(tile)
	for tiles in by_storey.values():
		_add("warning", "WALL_NOT_DRAWN", tiles[0], [tiles.size(), _tile_label(tiles[0])])


## The cells of `plan` the game would make a wall of without the map saying so, in reading order.
func undrawn_walls(plan) -> Array:
	var found := {}
	for tile in plan.floor_tiles:
		for d in NEIGHBOURS:
			var n: Vector3i = tile + d
			if plan.floor_tiles.has(n) or plan.wall_tiles.has(n) or plan.hole_tiles.has(n):
				continue
			if plan.water_tiles.has(n) or plan.pit_tiles.has(n) or _carries_mechanism(n, plan):
				continue
			if plan.fall_landing(n) == n and not _over_climbing_stairs(n, plan):
				found[n] = true
	var out: Array = found.keys()
	out.sort_custom(_tile_less)
	return out


func _index_edges_and_links() -> void:
	for p in _plan.placements:
		var tile: Vector3i = p["tile"]
		var props: Dictionary = p["props"]
		match p["kind"]:
			&"guardrail":
				if not props.has("edge"):
					_add("error", "GATE_NO_EDGE", tile, [], p["source"])
				else:
					_blocked_edges[_edge_key(tile, tile + props["edge"])] = true
			&"gate":
				if not props.has("edge"):
					_add("error", "GATE_NO_EDGE", tile, [], p["source"])
					continue
				var other: Vector3i = tile + props["edge"]
				if props.get("type", "automated") == "teleport":
					_blocked_edges[_edge_key(tile, other)] = true
					if props.has("arrival"):
						_link(tile, props["arrival"])
						if props.get("two_sided", false):
							_link(other, props["arrival"])
			&"stairs":
				if props.has("face"):
					var dy := 1 if props.get("dir", "up") == "up" else -1
					_link(tile - props["face"], tile + props["face"] + Vector3i(0, dy, 0))
			&"bridge":
				# A fall off the plank happens in place: to the floor below, or to the emerge tile.
				var end = _fall_end(tile)
				if end != null:
					_link(tile, end)
				# And it is crossed along its axis only: its sides are closed like walls.
				for d in _across(props):
					_blocked_edges[_edge_key(tile, tile + d)] = true
			&"cracked_wall":
				var axis: String = props.get("axis", "")
				for d in NEIGHBOURS:
					if axis == "ew" and d.x == 0 or axis == "ns" and d.z == 0:
						continue
					_link(tile - d, tile + d)
	_fixed_links = _links.duplicate(true)
	for lift in LiftSafeguards.lifts(_plan):
		_link(lift["tile"], lift["far"])
		_link(lift["far"], lift["tile"])


## Examinable decor hangs on a wall, seen from the floor in front of it. Placed on the wall tile
## itself, the wall would not be drawn: a tile that carries a mechanism draws itself.
func _check_decor() -> void:
	for p in _plan.placements:
		if p["kind"] != &"decor":
			continue
		var tile: Vector3i = p["tile"]
		var props: Dictionary = p["props"]
		if _plan.wall_tiles.has(tile):
			_add("error", "DECOR_ON_WALL", tile, [], p["source"])
			continue
		if not props.has("wall"):
			continue
		if not _plan.is_floor(tile):
			_add("error", "DECOR_NOT_FLOOR", tile, [], p["source"])
		var side: Vector3i = props["wall"]
		if not _plan.wall_tiles.has(tile + side) or _carries_mechanism(tile + side):
			_add("error", "DECOR_WALL_MISSING", tile, [_side_name(side)], p["source"])


## Whether something on `tile` draws itself in place of the wall (a cracked wall). Scenery is not
## drawn yet, and stands on walls freely.
func _carries_mechanism(tile: Vector3i, plan = _plan) -> bool:
	for p in plan.placements_at(tile):
		if p["kind"] != &"scenery":
			return true
	return false


## The headroom of stairs going up stays open: see the layout's function of the same name.
func _over_climbing_stairs(tile: Vector3i, plan) -> bool:
	for p in plan.placements_at(tile + Vector3i.DOWN):
		if p["kind"] == &"stairs" and p["props"].get("dir", "up") == "up":
			return true
	return false


func _side_name(d: Vector3i) -> String:
	for key in Kinds.DIRECTIONS:
		if Kinds.DIRECTIONS[key] == d:
			return key
	return str(d)


func _check_stairs() -> void:
	for p in _plan.placements:
		if p["kind"] != &"stairs":
			continue
		var tile: Vector3i = p["tile"]
		var props: Dictionary = p["props"]
		if not props.has("face"):
			_add("error", "STAIRS_FACE", tile, [], p["source"])
			continue
		var dy := 1 if props.get("dir", "up") == "up" else -1
		var destination: Vector3i = tile + props["face"] + Vector3i(0, dy, 0)
		if not _plan.is_floor(tile - props["face"]):
			_add("error", "STAIRS_APPROACH", tile, [], p["source"])
		if not _plan.is_floor(destination):
			_add("error", "STAIRS_DESTINATION", tile, [_tile_label(destination)], p["source"])
		# The block of steps rises a full tile: a floor laid over it would cut straight through.
		if _plan.is_floor(tile + Vector3i(0, 1, 0)):
			_add("error", "STAIRS_ABOVE", tile, [], p["source"])
		elif dy == 1:
			var above := _above_stairs(tile, props["face"])
			if above != "":
				_add("error", "STAIRS_ABOVE_TAKEN", tile, [above], p["source"])


## What the tile over stairs going up holds besides floor, or "" when it is empty as it must be.
## Not counted: the same flight drawn from the storey above (its `dir=down`), and what stands beside
## the tile rather than on it — a gate or a guardrail is on its border, a `corner` scenery on its
## corner.
func _above_stairs(tile: Vector3i, face: Vector3i) -> String:
	var above := tile + Vector3i.UP
	if _plan.wall_tiles.has(above):
		return "wall"
	if _plan.water_tiles.has(above):
		return "water"
	for p in _plan.placements_at(above):
		var props: Dictionary = p["props"]
		match p["kind"]:
			&"gate", &"guardrail":
				continue
			&"scenery" when props.get("corner", false):
				continue
			&"stairs" when props.get("dir", "up") == "down" and props.get("face") == -face:
				continue
		return p["kind"]
	return ""


## The two directions a bridge is NOT crossed in: across its axis. None without an axis.
func _across(props: Dictionary) -> Array:
	match props.get("axis", ""):
		"ew":
			return [Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
		"ns":
			return [Vector3i(1, 0, 0), Vector3i(-1, 0, 0)]
	return []


## A narrow bridge runs along an axis, from floor to floor; it spans a drop, and a fall from it
## must leave a way back, unless nobody survives it ([method fall_devitalises]).
func _check_bridges() -> void:
	var back: Dictionary = {}  # where a fall ends -> bool, so a long bridge walks once per end
	for p in _plan.placements:
		if p["kind"] != &"bridge":
			continue
		var tile: Vector3i = p["tile"]
		_check_bridge_ends(p)
		var over_water: bool = p["props"].get("over", "void") == "water"
		if over_water and not _plan.water_tiles.has(tile):
			_add("warning", "BRIDGE_NOT_OVER_WATER", tile, [], p["source"])
		var end = _fall_end(tile)
		if end == null:
			# Nothing to fall onto. Over water the missing piece is the emerge tile, said once.
			if not _plan.water_tiles.has(tile):
				_add("error", "BRIDGE_NO_GAP", tile, [], p["source"])
			continue
		if not back.has(end):
			back[end] = _plan.has_entrance and _reach(end).has(_plan.entrance)
		if not back[end] and not fall_devitalises(tile.y - _plan.fall_landing(tile).y):
			_add(
				"error",
				"WATER_NO_WAY_BACK" if _plan.water_tiles.has(tile) else "BRIDGE_NO_WAY_BACK",
				tile,
				[],
				p["source"]
			)


## Whether a fall of `levels` storeys devitalises the duo whatever its state, which is when the doc
## lets a narrow bridge do without a way back up. "The character" is read as the WHOLE duo at full
## DEN: one survivor is enough to be stranded below, so the fall must take the most DEN a player
## character can have. Every species has the same maximum, [constant GameSession.MAX_DEN].
##
## Out of reach today: a fall is only looked for 11 storeys down ([method DungeonPlan.fall_landing],
## as in the engine), and it takes 20. Anything deeper is `BRIDGE_NO_GAP`.
static func fall_devitalises(levels: int) -> bool:
	return DungeonManager.fall_damage(levels) >= GameSession.MAX_DEN


## Each end of a bridge, along its axis, is ground to step onto: floor (another plank counts) or
## a flight of stairs. Néd met a plank laid towards a wall.
func _check_bridge_ends(p: Dictionary) -> void:
	var tile: Vector3i = p["tile"]
	var axis: String = p["props"].get("axis", "")
	if axis == "":
		_add("error", "BRIDGE_NO_AXIS", tile, [], p["source"])
		return
	var step := Vector3i(1, 0, 0) if axis == "ew" else Vector3i(0, 0, 1)
	for end in [tile + step, tile - step]:
		if _plan.is_floor(end):
			continue
		var stairs := false
		for q in _plan.placements_at(end):
			stairs = stairs or q["kind"] == &"stairs"
		if not stairs:
			_add("error", "BRIDGE_END_NOT_FLOOR", tile, [_tile_label(end)], p["source"])


## Water is a place to fall into, never to walk into, and it hands the player back on a tile the
## level names in `rules.cfg`.
func _check_water() -> void:
	for body in WaterBodies.bodies(_plan.water_tiles):
		if not _emerge.has(body[0]):
			_add("error", "WATER_NO_EMERGE", body[0])
	for emerge in WaterBodies.emerge_tiles(_plan.rules):
		if not _plan.water_tiles.is_empty() and not _plan.is_floor(emerge):
			_add("error", "WATER_EMERGE_NOT_FLOOR", emerge, [_tile_label(emerge)])
	var written := WaterBodies.written_links(_plan.rules)
	var linked := {}  # water tile -> the emerge tile its body was given
	for key in written:
		var from = Kinds.parse_tile(str(key), 0)
		var to = Kinds.parse_tile(str(written[key]), 0)
		if from == null or to == null or not _plan.water_tiles.has(from):
			_add("error", "WATER_BAD_LINK", from, [str(key), str(written[key])])
			continue
		if linked.get(from, to) != to:
			_add("error", "WATER_TWO_EMERGES", from, [_tile_label(linked[from]), _tile_label(to)])
		for tile in WaterBodies.body_at(from, _plan.water_tiles):
			linked[tile] = to


## Where a fall from `tile` ends, or null when it ends nowhere: the floor below, or the emerge
## tile when what lies below is water.
func _fall_end(tile: Vector3i):
	var landing: Vector3i = _plan.fall_landing(tile)
	if _plan.water_tiles.has(tile) and landing == tile:
		return _emerge.get(tile)  # a plank laid over water of its own tile
	if landing == tile:
		return null
	if _plan.water_tiles.has(landing):
		return _emerge.get(landing)
	return landing


func _check_lifts() -> void:
	for p in _plan.placements:
		if p["kind"] != &"lift":
			continue
		var path: Array = p["props"].get("path", [])
		if path.is_empty():
			_add("error", "LIFT_NO_PATH", p["tile"], [], p["source"])
		elif not _plan.is_floor(path[-1]):
			_add("error", "LIFT_END_NOT_FLOOR", p["tile"], [_tile_label(path[-1])], p["source"])


func _check_lift_safeguards() -> void:
	for lift in LiftSafeguards.missing(_plan, _reach, _fixed_links):
		var far := _tile_label(lift["far"])
		_add("error", "LIFT_NO_SAFEGUARD", lift["tile"], [far], lift["source"])


func _check_gates() -> void:
	_check_teleport_sides()
	var entered := {}
	for p in LiftSafeguards.teleport_gates(_plan):
		for side in LiftSafeguards.gate_sides(p):
			entered[side] = true
	var restricted: Dictionary = _plan.tiles_with_tag("no_teleport")
	for p in _plan.placements:
		if p["kind"] != &"gate" or p["props"].get("type", "automated") != "teleport":
			continue
		if not p["props"].has("arrival"):
			_add("error", "GATE_NO_ARRIVAL", p["tile"], [], p["source"])
			continue
		var arrival: Vector3i = p["props"]["arrival"]
		if not _plan.is_floor(arrival):
			_add("error", "GATE_ARRIVAL_NOT_FLOOR", p["tile"], [_tile_label(arrival)], p["source"])
		if entered.has(arrival):
			_add("error", "GATE_ARRIVAL_HAS_GATE", p["tile"], [_tile_label(arrival)], p["source"])
		if restricted.has(arrival) or _plan.has_tag(arrival, "no_teleport"):
			_add(
				"error", "TELEPORT_INTO_RESTRICTED", p["tile"], [_tile_label(arrival)], p["source"]
			)


## A teleport gate is set against a wall and entered from one side, or stands between two floor
## tiles and is entered from both.
func _check_teleport_sides() -> void:
	var gates := LiftSafeguards.teleport_gates(_plan)
	var undrawn := undrawn_walls(_plan) if not gates.is_empty() else []
	for p in gates:
		for side in LiftSafeguards.gate_sides(p):
			if not _plan.is_floor(side):
				_add("error", "GATE_SIDE_NOT_FLOOR", p["tile"], [_tile_label(side)], p["source"])
		var across: Vector3i = p["tile"] + p["props"]["edge"]
		var wall: bool = _plan.wall_tiles.has(across) or undrawn.has(across)
		if not wall and not p["props"].get("two_sided", false):
			_add("error", "GATE_NOT_AGAINST_WALL", p["tile"], [_tile_label(across)], p["source"])


## A cracked wall is exactly one tile thick: floor on both sides of it, along its `axis`, or along
## one of the two when it names none.
func _check_cracked_walls() -> void:
	for p in _plan.placements:
		if p["kind"] != &"cracked_wall":
			continue
		var tile: Vector3i = p["tile"]
		var axis: String = p["props"].get("axis", "")
		var ew: bool = (
			_plan.is_floor(tile + Vector3i.LEFT) and _plan.is_floor(tile + Vector3i.RIGHT)
		)
		var ns: bool = (
			_plan.is_floor(tile + Vector3i.FORWARD) and _plan.is_floor(tile + Vector3i.BACK)
		)
		if not (ew and axis != "ns" or ns and axis != "ew"):
			_add("error", "CRACKED_WALL_THICKNESS", tile, [], p["source"])


## Everything walkable must be reachable, exits included.
func _check_reachability() -> void:
	if not _plan.has_entrance:
		return
	var reached := _reach(_plan.entrance)
	for exit in _plan.exits:
		if not reached.has(exit) and not _plan.has_tag(exit, "unreachable_ok"):
			_add("error", "EXIT_UNREACHABLE", exit)
	# One issue per region rather than one per tile, however large the region.
	var seen: Dictionary = {}
	var tiles: Array = _plan.floor_tiles.keys()
	tiles.sort_custom(_tile_less)
	for start in tiles:
		if reached.has(start) or seen.has(start):
			continue
		var region := _region(start, seen, reached)
		var count := 0
		for t in region:
			if not _plan.has_tag(t, "unreachable_ok") and not _is_obstacle(t):
				count += 1
		if count > 0:
			_add("error", "UNREACHABLE", start, [count, _tile_label(start)])


## The entrance and the exits are left across a border, and the border opens onto outside.
func _check_exits() -> void:
	var places: Array = _plan.exits.duplicate()
	if _plan.has_entrance:
		places.append(_plan.entrance)
		if not _plan.tile_props.get(_plan.entrance, {}).has("facing"):
			_add("warning", "ENTRANCE_NO_FACING", _plan.entrance)
	for tile in places:
		var props: Dictionary = _plan.tile_props.get(tile, {})
		if not props.has("exit_edge"):
			_add("warning", "EXIT_NO_EDGE", tile)
		elif _plan.is_floor(tile + props["exit_edge"]):
			var n: Vector3i = tile + props["exit_edge"]
			_add("warning", "EXIT_EDGE_INSIDE", tile, [_tile_label(n)])


## A safe area holds no hazard, no rival's spawn point and no unrailed ledge (`safe_areas.gd`).
func _check_safe_areas() -> void:
	var safe: Dictionary = _plan.tiles_with_tag("safe")
	for tile in safe:
		if not _plan.is_floor(tile):
			_add("error", "SAFE_NO_FLOOR", tile)
			continue
		for p in _plan.placements_at(tile):
			if Kinds.is_hazard(p["kind"], p["props"]):
				_add("error", "SAFE_HAZARD", tile, [p["kind"]], p["source"])
			if p["kind"] == &"rival_spawn" or p["kind"] == &"special_spawn":
				_add("error", "SPAWN_IN_SAFE_AREA", tile, [_tile_label(tile)], p["source"])
		for d in NEIGHBOURS:
			var n: Vector3i = tile + d
			if _plan.is_floor(n) or _blocked_edges.has(_edge_key(tile, n)):
				continue
			if _plan.wall_tiles.has(n):
				continue
			if _plan.hole_tiles.has(n) or _plan.fall_landing(n) != n:
				_add("error", "SAFE_LEDGE", tile, [_tile_label(n)])


## A linked lift moves another platform on its own step: one serving a safe area could be taken
## away from it, and with it the way out. The same rule as [method SafeAreas.violations], through
## [method SafeAreas.platform_serves].
func _check_linked_lifts() -> void:
	var safe: Dictionary = _plan.tiles_with_tag("safe")
	if safe.is_empty():
		return
	var far_ends := {}
	for p in _plan.placements:
		if p["kind"] == &"lift":
			var path: Array = p["props"].get("path", [])
			far_ends[p["tile"]] = path[-1] if not path.is_empty() else p["tile"]
	for p in _plan.placements:
		if p["kind"] != &"lift":
			continue
		for other in p["props"].get("linked", []):
			var far: Vector3i = far_ends.get(other, other)
			if SafeAreas.platform_serves(safe, other, far):
				_add("error", "LIFT_LINKED_SAFE", p["tile"], [_tile_label(other)], p["source"])


## A locked gate's price follows from its tier and currency ([constant Gateway.LOCKED_COSTS]): the
## currency must have a rate at that tier, or the gate would ask nothing; and a `cost=` written on
## the map (as the designers' notes give it) must be the tier's.
func _check_gate_costs() -> void:
	for p in _plan.placements:
		if p["kind"] != &"gate" or p["props"].get("type", "automated") != "locked":
			continue
		var props: Dictionary = p["props"]
		var tier: String = props.get("tier", "early")
		var currency := StringName(props.get("currency", "spade"))
		var rates: Dictionary = Gateway.LOCKED_COSTS[Gateway.CostTier[tier.to_upper()]]
		if not rates.has(currency):
			_add("error", "GATE_COST_NO_RATE", p["tile"], [currency, tier], p["source"])
		elif props.has("cost") and int(props["cost"]) != int(rates[currency]):
			_add(
				"error",
				"GATE_COST_TIER",
				p["tile"],
				[int(props["cost"]), int(rates[currency])],
				p["source"]
			)


## A gate's own pattern is made of [constant Gateway.PATTERN_STATES] and opens at some point. The
## loader leaves a gate whose pattern is not on the default one.
func _check_gate_patterns() -> void:
	for p in _plan.placements:
		if p["kind"] != &"gate" or not p["props"].has("pattern"):
			continue
		var pattern: Array = p["props"]["pattern"]
		if not pattern_ok(pattern):
			_add("error", "GATE_BAD_PATTERN", p["tile"], [",".join(pattern)], p["source"])


static func pattern_ok(pattern: Array) -> bool:
	return pattern.has("open") and Gateway.PATTERN_STATES.has_all(pattern)


## Every event area names an event `rules.cfg` defines, and waits a whole number of steps.
func _check_events() -> void:
	for name in _plan.zones:
		var zone: Dictionary = _plan.zones[name]
		if not zone["tags"].has(DungeonEvents.TAG):
			continue
		var tiles: Array = zone["tiles"].keys()
		tiles.sort_custom(_tile_less)
		var at = tiles[0] if not tiles.is_empty() else null
		var event := str(zone["props"].get("custom.event", ""))
		if DungeonEvents.definition(_plan.rules, StringName(event)).is_empty():
			_add("error", "EVENT_UNDEFINED", at, [event, event])
		var steps := str(zone["props"].get("custom.event_steps", "0"))
		if not steps.is_valid_int() or steps.to_int() < 0:
			_add("error", "EVENT_BAD_STEPS", at, [steps])


## What `rules.cfg` asks for at entry can be laid down: the Coal Vetch's points each have a turn,
## and the decor and traps drawn at entry have enough free tiles.
func _check_entry_rules() -> void:
	var points := 0
	for p in _plan.placements:
		if p["kind"] == &"special_spawn" and str(p["props"].get("faction", "")) == "coal_vetch":
			points += 1
	var turns = _plan.rule("coal_vetch", "arrival_turns", [])
	var count: int = turns.size() if typeof(turns) == TYPE_ARRAY else 0
	if count != points:
		_add("error" if count > 0 else "warning", "VETCH_TURNS_MISMATCH", null, [points, count])
	var entry := DungeonEntry.new(_plan.rules)
	var wanted := entry.decor_count() + entry.trap_count()
	if wanted > 0:
		var reached := _reach(_plan.entrance) if _plan.has_entrance else {}
		var free := DungeonEntry.candidate_tiles(_plan, reached).size()
		if free < wanted:
			_add("warning", "ENTRY_TILES_SHORT", null, [wanted, free])


## The Coal Vetch arrives elsewhere than where rivals normally appear. Each list is the config's
## when it has one, else the map's, as the loader takes them.
func _check_arrival_points() -> void:
	var spawns: Array = []
	var arrivals: Array = []
	for p in _plan.placements:
		if p["kind"] == &"rival_spawn":
			spawns.append(p["tile"])
		elif p["kind"] == &"special_spawn" and str(p["props"].get("faction", "")) == "coal_vetch":
			arrivals.append(p["tile"])
	if _config != null and not _config.spawn_points.is_empty():
		spawns = _config.spawn_points
	if _config != null and not _config.coal_vetch_arrivals.is_empty():
		arrivals = _config_arrivals()
	for tile in arrivals:
		if spawns.has(tile):
			_add("error", "VETCH_ON_SPAWN_POINT", tile, [_tile_label(tile)])


func _config_arrivals() -> Array:
	var out: Array = []
	for arrival in _config.coal_vetch_arrivals:
		if arrival != null:
			out.append(arrival.tile)
	return out


func _check_config() -> void:
	# Rules from rules.cfg: a rival cannot appear on a spawn point that does not exist.
	var wanted: int = int(_plan.rule("spawn_at_entry", "rivals", 0))
	var points := 0
	for p in _plan.placements:
		if p["kind"] == &"rival_spawn":
			points += 1
	if wanted > points:
		_add("error", "SPAWN_POINTS_SHORT", null, [wanted, points])
	if _config == null:
		return
	var safe: Dictionary = _plan.tiles_with_tag("safe")
	var tiles: Array = []
	for point in _config.spawn_points:
		tiles.append(point)
	for group in _config.fixed_groups:
		if group != null:
			tiles.append(group.tile)
	tiles.append_array(_config_arrivals())
	for point in tiles:
		if not _plan.is_floor(point):
			_add("error", "SPAWN_NOT_FLOOR", point, [_tile_label(point)])
		elif safe.has(point):
			_add("error", "SPAWN_IN_SAFE_AREA", point, [_tile_label(point)])
	for fault in Reactions.faults(_config):
		_add("error", fault[0], fault[1], fault[2])
	for group in _config.special_compositions + _config.fixed_groups:
		if group == null or not group.sets_behaviour:
			continue
		for point in group.patrol:
			if not _plan.is_floor(point):
				_add("error", "PATROL_NOT_FLOOR", point, [_tile_label(point)])


# --------------------------------------------------------------------------
# Walking
# --------------------------------------------------------------------------


## Every tile reachable from `start`, through `links` besides the steps and the falls.
func _reach(start: Vector3i, links := _links) -> Dictionary:
	var seen := {start: true}
	var queue: Array[Vector3i] = [start]
	var head := 0
	while head < queue.size():
		var tile := queue[head]
		head += 1
		for n in _moves(tile, links):
			if not seen.has(n):
				seen[n] = true
				queue.append(n)
	return seen


## The unreached floor region containing `start`, ignoring the direction of one-way links, so
## that a pocket is reported once. Marks every tile of it in `seen`; never enters `reached`.
func _region(start: Vector3i, seen: Dictionary, reached: Dictionary) -> Array:
	var out: Array = []
	var queue: Array[Vector3i] = [start]
	seen[start] = true
	var head := 0
	while head < queue.size():
		var tile := queue[head]
		head += 1
		out.append(tile)
		var next: Array[Vector3i] = []
		for d in NEIGHBOURS:
			var m: Vector3i = tile + d
			if _plan.is_floor(m) and not _blocked_edges.has(_edge_key(tile, m)):
				next.append(m)
		for target in _links.get(tile, []):
			next.append(target)
		for m in next:
			if _plan.is_floor(m) and not seen.has(m) and not reached.has(m):
				seen[m] = true
				queue.append(m)
	return out


## Where one move from `tile` can end: a step, a fall off a ledge, or a link.
func _moves(tile: Vector3i, links: Dictionary) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	for d in NEIGHBOURS:
		var n: Vector3i = tile + d
		if _blocked_edges.has(_edge_key(tile, n)):
			continue
		if _plan.is_floor(n):
			# A refresh crystal is an indestructible obstacle (`refresh_crystal.gd`): nobody
			# stands on its tile, so it is never a step. Found by `dungeon_walk.gd`.
			if not _is_obstacle(n):
				out.append(n)
			continue
		# Water at the same level is never entered on purpose, and a wall is a wall.
		if _plan.water_tiles.has(n) or _plan.wall_tiles.has(n):
			continue
		# Open air with floor further down: a ledge, and stepping off it is a fall. A staircase
		# or a cracked wall stands on a tile that is not floor but is not air either.
		var end = _fall_end(n)
		if end != null and not _is_solid_mechanism(n):
			out.append(end)
	for target in links.get(tile, []):
		if _plan.is_floor(target):
			out.append(target)
	return out


## A tile nobody can stand on though it is floor: a refresh crystal.
func _is_obstacle(tile: Vector3i) -> bool:
	for p in _plan.placements_at(tile):
		if p["kind"] == &"crystal":
			return true
	return false


func _is_solid_mechanism(tile: Vector3i) -> bool:
	for p in _plan.placements_at(tile):
		if p["kind"] == &"stairs" or p["kind"] == &"cracked_wall":
			return true
	return false


func _link(from: Vector3i, to: Vector3i) -> void:
	if not _links.has(from):
		_links[from] = []
	_links[from].append(to)


func _edge_key(a: Vector3i, b: Vector3i) -> String:
	if _tile_less(b, a):
		return "%s|%s" % [b, a]
	return "%s|%s" % [a, b]


func _tile_less(a: Vector3i, b: Vector3i) -> bool:
	if a.y != b.y:
		return a.y < b.y
	if a.z != b.z:
		return a.z < b.z
	return a.x < b.x


func _add(severity: String, code: String, tile, args: Array = [], source: String = "") -> void:
	_issues.append(
		{"severity": severity, "code": code, "tile": tile, "source": source, "args": args}
	)
