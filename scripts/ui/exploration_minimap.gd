## The exploration mini-map (element 1 of the HUD, per the design doc's "User Interface").
##
## Draws the dungeon's LOGICAL grid from above: floor slabs, mechanisms, and the player's
## position. The full-screen dungeon map (`dungeon_map_screen.gd`) is this same drawing, with
## [member fit_to_frame] set. A test placeholder made of simple shapes, redrawn every frame. Asks
## the dungeon (the "dungeon" group) and the player (the "player" group).
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends Control

## How big one tile is on the mini-map, in pixels.
const TILE_PX := 11.0

const EXIT_COLOR := Color(0.92, 0.92, 1.0)
const FLOOR_COLOR := Color(0.30, 0.30, 0.36)
## Tiles on a storey BELOW the player's: dimmed, so the edge of the storey you are on — a
## platform's lip, a stairwell — reads at a glance.
const FLOOR_BELOW_COLOR := Color(0.15, 0.15, 0.19)
## Walls on the current storey: darker than the floor but clearly above the background, so a
## room's OUTLINE reads. The design doc has the map show floor and walls.
const WALL_COLOR := Color(0.20, 0.20, 0.25)
## Water: blue, nothing like a floor or a wall, so a pond and its shore read at a glance.
const WATER_COLOR := Color(0.16, 0.42, 0.78)
const WATER_BELOW_COLOR := Color(0.08, 0.20, 0.38)
const MECH_COLOR := Color(0.90, 0.65, 0.20)
## A SPENT mechanism — a sprung trap, an emptied chest, a rolled die, dug ground. The same rule
## as in 3D: what is no longer actionable must stop drawing the eye like a lead worth following.
## It stays drawn, as a landmark, and because the design doc explicitly asks for an icon on the
## map for crumbly ground already dug — but dulled.
const MECH_SPENT_COLOR := Color(0.38, 0.33, 0.26)
const PLAYER_COLOR := Color(0.40, 0.90, 0.55)
## Where a rival group is known to stand, or to have stood (Serene Waves): a ring, which is no
## tile's shape and no mechanism's colour.
const RIVAL_MARK_COLOR := Color(0.95, 0.55, 0.90)
const BG_COLOR := Color(0.05, 0.05, 0.07, 0.6)
## DEV rival-vision view: what a wandering rival sees, what a chasing one sees, and the rivals.
const SEEN_COLOR := Color(0.95, 0.85, 0.30, 0.30)
const SEEN_CHASING_COLOR := Color(0.95, 0.30, 0.25, 0.40)
const RIVAL_COLOR := Color(0.95, 0.85, 0.30)
const RIVAL_CHASING_COLOR := Color(0.95, 0.30, 0.25)

## DEV: draws what each rival sees, toggled by F3 in exploration (see hud_exploration.gd).
var show_rival_vision := false

## How big one tile is drawn: [constant TILE_PX] on the HUD. With [member fit_to_frame], as the
## full-screen dungeon map sets it, the tile grows so the whole storey fits the frame, between
## [constant TILE_PX] and [member max_tile_px].
var tile_px := TILE_PX
var fit_to_frame := false
var max_tile_px := 32.0

var _dungeon
var _player
## What the map was last drawn from; see [method _view_state].
var _drawn_state: Array = []


func _ready() -> void:
	custom_minimum_size = Vector2(170, 170)
	clip_contents = true  # a large dungeon must not spill over the rest of the HUD


func _process(_delta: float) -> void:
	if _dungeon == null:
		_dungeon = get_tree().get_first_node_in_group("dungeon")
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
	# Drawn again only when something it shows may have changed: every tile of every storey is
	# a rectangle, which costs a real share of the frame on a dungeon of a few hundred tiles.
	var state := _view_state()
	if state != _drawn_state:
		_drawn_state = state
		queue_redraw()


## Draws again on the next frame, whatever the state says: for a change it cannot see, such as a
## mechanism spent by an action that took no turn.
func refresh() -> void:
	_drawn_state = []


## Everything the drawing depends on: where the player stands and faces, the turn (rivals,
## mechanisms, light and sight all move with it), the debug view and the frame's size.
func _view_state() -> Array:
	var state: Array = [show_rival_vision, size]
	if _dungeon != null:
		state.append(_dungeon.turn_count)
		state.append(_dungeon.sight.marked_tiles())
	if is_instance_valid(_player):
		state.append(_player.tile)
		state.append(snappedf(_player.rotation.y, 0.01))
	return state


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR)
	if _dungeon == null:
		return
	var floors: Array = _dungeon.layout.floor_tiles().keys()
	if floors.is_empty():
		return
	# Grid bounds over floors AND walls, or the outline would be drawn outside the frame.
	var minx: int = floors[0].x
	var minz: int = floors[0].z
	var maxx: int = minx
	var maxz: int = minz
	for tile in floors + _dungeon.layout.wall_tiles().keys() + _dungeon.layout.water_tiles().keys():
		minx = mini(minx, tile.x)
		minz = mini(minz, tile.z)
		maxx = maxi(maxx, tile.x)
		maxz = maxi(maxz, tile.z)
	if fit_to_frame:
		var fit := minf(size.x / float(maxx - minx + 1), size.y / float(maxz - minz + 1))
		tile_px = clampf(floorf(fit), TILE_PX, max_tile_px)
	var grid := Vector2((maxx - minx + 1) * tile_px, (maxz - minz + 1) * tile_px)
	var focus := grid * 0.5
	if is_instance_valid(_player):
		focus = (
			_tile_px(_player.tile, Vector2.ZERO, minx, minz, tile_px)
			+ Vector2(tile_px, tile_px) * 0.5
		)
	var origin := map_origin(grid, size, focus)

	# The player's current storey: what is below is dimmed, what is above is not mapped at all —
	# you do not see through a ceiling.
	var level: int = _player.tile.y if is_instance_valid(_player) else 0
	# Floor slabs: the lower storeys first, the current one over them.
	for tile in floors:
		if tile.y < level and mapped(tile):
			draw_rect(
				Rect2(
					_tile_px(tile, origin, minx, minz, tile_px),
					Vector2(tile_px - 1.0, tile_px - 1.0)
				),
				FLOOR_BELOW_COLOR
			)
	# Water over the lower storeys' floors and under the current one's, so a plank laid over it
	# (floor as well) is drawn on top: the water of lower storeys dimmed, this storey's bright.
	for want_current in [false, true]:
		for tile in _dungeon.layout.water_tiles():
			if tile.y <= level and (tile.y == level) == want_current:
				draw_rect(
					Rect2(
						_tile_px(tile, origin, minx, minz, tile_px),
						Vector2(tile_px - 1.0, tile_px - 1.0)
					),
					WATER_COLOR if want_current else WATER_BELOW_COLOR
				)
	for tile in floors:
		if tile.y == level and mapped(tile):
			draw_rect(
				Rect2(
					_tile_px(tile, origin, minx, minz, tile_px),
					Vector2(tile_px - 1.0, tile_px - 1.0)
				),
				FLOOR_COLOR
			)
	# Walls on the current storey, over the floors: a wall may carry the storey above's floor, and
	# on this storey what you should see is a wall.
	for w in _dungeon.layout.wall_tiles():
		if w.y == level and mapped(w):
			draw_rect(
				Rect2(
					_tile_px(w, origin, minx, minz, tile_px), Vector2(tile_px - 1.0, tile_px - 1.0)
				),
				WALL_COLOR
			)
	# Mechanisms on the current storey: on a tile (a solid block) or on the edge between two tiles
	# (a thin bar, for the gateways, which occupy no tile).
	for m in mapped_mechanisms(level):
		# A mechanism may impose its own hue — a guardrail uses the grey of decor, since you never
		# act on it. Otherwise the orange of interactive mechanisms, dulled once spent.
		var color: Color = MECH_SPENT_COLOR if m.is_spent() else MECH_COLOR
		if m.has_method("map_color"):
			color = m.map_color()
		var edge = m.get("edge_dir")
		if edge != null:
			_draw_edge_mech(m.tile, edge, origin, minx, minz, color)
		else:
			draw_rect(
				Rect2(
					_tile_px(m.tile, origin, minx, minz, tile_px),
					Vector2(tile_px - 1.0, tile_px - 1.0)
				),
				color
			)
	for e in _dungeon.layout.exit_tiles():
		if e.y == level and mapped(e):
			var corner := _tile_px(e, origin, minx, minz, tile_px)
			draw_rect(Rect2(corner, Vector2(tile_px - 1.0, tile_px - 1.0)), EXIT_COLOR, false, 1.0)
	for tile in mapped_rivals(level):
		var middle := (
			_tile_px(tile, origin, minx, minz, tile_px) + Vector2.ONE * (tile_px - 1.0) * 0.5
		)
		draw_arc(middle, tile_px * 0.3, 0.0, TAU, 20, RIVAL_MARK_COLOR, maxf(2.0, tile_px * 0.16))
	if show_rival_vision:
		_draw_rival_vision(level, origin, minx, minz)
	# The player, as an arrow pointing the way they face.
	if is_instance_valid(_player):
		var p := (
			_tile_px(_player.tile, origin, minx, minz, tile_px) + Vector2(tile_px, tile_px) * 0.5
		)
		_draw_player_arrow(p)


## Where the grid's corner goes in a frame of `frame` pixels: centred along an axis it fits in,
## and otherwise following `focus` (the player, in grid pixels) without leaving an empty margin.
static func map_origin(grid: Vector2, frame: Vector2, focus: Vector2) -> Vector2:
	var origin := (frame - grid) * 0.5
	for axis in 2:
		if grid[axis] > frame[axis]:
			origin[axis] = clampf(frame[axis] * 0.5 - focus[axis], frame[axis] - grid[axis], 0.0)
	return origin


## The mechanisms the map shows on storey `level`: those that show themselves (an unknown trap
## does not give itself away) on a tile the map shows.
func mapped_mechanisms(level: int) -> Array:
	var out: Array = []
	for m in get_tree().get_nodes_in_group("dungeon_mechanism"):
		if is_instance_valid(m) and m.tile.y == level and m.shows_on_map() and mapped(m.tile):
			out.append(m)
	return out


## The rival positions the map shows on storey `level`: those the duo knows (Serene Waves, see
## `dungeon_sight.gd`), on a tile the map shows.
func mapped_rivals(level: int) -> Array:
	return _dungeon.sight.marked_tiles().filter(func(t): return t.y == level and mapped(t))


## Does the map show `tile`? In a dark dungeon only what the player sees or what is lit: the
## map would otherwise give away what the darkness hides.
func mapped(tile: Vector3i) -> bool:
	return _dungeon.sight.tile_visible(tile)


## DEV: every rival on this storey, and the tiles it sees — red when it is chasing the player.
## The game's own map only ever shows the positions Serene Waves gives ([method mapped_rivals]):
## this view is a test tool.
func _draw_rival_vision(level: int, origin: Vector2, minx: int, minz: int) -> void:
	var square := Vector2(tile_px - 1.0, tile_px - 1.0)
	for rival in _dungeon.rivals():
		if not is_instance_valid(rival) or rival.tile.y != level:
			continue
		var chasing: bool = rival.is_chasing()
		var seen_color := SEEN_CHASING_COLOR if chasing else SEEN_COLOR
		for t in rival.seen_tiles():
			draw_rect(Rect2(_tile_px(t, origin, minx, minz, tile_px), square), seen_color)
		var p := _tile_px(rival.tile, origin, minx, minz, tile_px) + square * 0.5
		draw_circle(p, tile_px * 0.45, RIVAL_CHASING_COLOR if chasing else RIVAL_COLOR)


## Tile to pixel. North is up the map, as on the designers' viewer and in the dungeon editor: +x
## goes right and +z down. The map does not turn with the player; the arrow does.
static func _tile_px(
	tile: Vector3i, origin: Vector2, minx: int, minz: int, px: float = TILE_PX
) -> Vector2:
	return origin + Vector2((tile.x - minx) * px, (tile.z - minz) * px)


## An edge mechanism (a gateway): a thin bar on the boundary between `tile` and
## `tile + edge_dir`.
func _draw_edge_mech(
	tile: Vector3i, edge_dir: Vector3i, origin: Vector2, minx: int, minz: int, color: Color
) -> void:
	draw_rect(edge_bar(_tile_px(tile, origin, minx, minz, tile_px), edge_dir, tile_px), color)


## The bar along the side of the tile drawn at `p` that faces `edge_dir`.
static func edge_bar(p: Vector2, edge_dir: Vector3i, px: float = TILE_PX) -> Rect2:
	var thick := maxf(2.0, px * 0.18)
	if edge_dir.x != 0:
		var x := p.x + (px - thick if edge_dir.x > 0 else 0.0)
		return Rect2(Vector2(x, p.y), Vector2(thick, px - 1.0))
	var y := p.y + (px - thick if edge_dir.z > 0 else 0.0)
	return Rect2(Vector2(p.x, y), Vector2(px - 1.0, thick))


## A small triangle pointing along the player's MOVEMENT direction — cardinal, a multiple of 90
## degrees — rather than free look, so it predicts where a step would actually go.
func _draw_player_arrow(center: Vector2) -> void:
	var dir := Vector2(0.0, -1.0)  # default: upwards
	if _player.has_method("facing_delta"):
		var fd: Vector3i = _player.facing_delta()  # a cardinal tile delta
		var d := Vector2(fd.x, fd.z)
		if d.length() > 0.01:
			dir = d.normalized()
	var perp := Vector2(-dir.y, dir.x)
	var r := tile_px * 0.6
	var pts := PackedVector2Array(
		[
			center + dir * r,
			center - dir * r * 0.7 + perp * r * 0.6,
			center - dir * r * 0.7 - perp * r * 0.6,
		]
	)
	draw_colored_polygon(pts, PLAYER_COLOR)
