## An agent of the Coal Vetch on the dungeon grid, hunting the player.
##
## It reuses everything a rival group is on the map — it occupies a tile, takes a turn after the
## player's, falls to traps, answers to the staircase code — and replaces what a rival decides:
## no sight, no memory, no wandering. Each turn it takes one step along the SHORTEST path to the
## player, found by [method TileSearch.shortest_path], across floors by staircase. It sees through
## stealth (fog mantel, torment veil, a costume): it is not a spirimonster hunting by sight.
##
## Meeting the player opens an encounter, as with any rival group; the agent is a group of one, its
## member drawn as an agent called into an encounter is (`coal_vetch.gd`). What the encounter
## leaves of it goes on as a rival group would: it rests, or gives the duo up for a while, then
## hunts again.
## Nothing bars it but walls, closed gateways, a rival in the way (it waits a turn), and safe
## areas, which keep it out like any rival; with no path it waits where it stands.
##
## No `class_name` (the CLI class-cache trap): preloaded. It extends [RivalBehavior] by path.
extends "res://scripts/exploration/rival_behavior.gd"

## An agent that has just arrived does not move on the turn of its arrival.
var _fresh := true


func _ready() -> void:
	super()
	_add_marker()


## Always true: what tells an agent from a rival group, for the queries that want groups only
## ([method DungeonManager.rivals]).
func is_coal_vetch_agent() -> bool:
	return true


## A torment veil does not stop it: it sees through stealth.
func is_held_off() -> bool:
	return false


## Its member enters the encounter as the Coal Vetch's agent.
func encounter_states() -> Array:
	var states := super()
	for state in states:
		state["coal_vetch_agent"] = true
	return states


## A dark red post, until the agents have art.
func _add_marker() -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.9, 0.5)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.05, 0.08)
	mi.material_override = mat
	mi.position.y = 0.45
	add_child(mi)


## One step towards the player. See the class comment.
func take_turn(player_tile: Vector3i) -> void:
	finish_move()
	if _busy or _dungeon == null or is_queued_for_deletion():
		return
	if _fresh:
		_fresh = false
		return
	if await _pauses(player_tile):
		return
	if tile == player_tile:
		_make_contact(tile)
		return
	var path := _dungeon.tile_search.shortest_path(tile, player_tile, true)
	if path.size() < 2:
		return
	var next := path[1]
	if next == player_tile:
		_make_contact(next)
		return
	var delta := next - tile
	if delta.y == 0 and absi(delta.x) + absi(delta.z) == 1:
		if _dungeon.move_occupant(tile, next, self):
			await _step_to(next)
			if _dungeon == null:
				return
			_dungeon.notify_entered(next, self)
		return
	# Not a neighbour: a staircase from here leads there.
	for m in _dungeon.get_children():
		if (
			m.has_method("has_level_link")
			and m.has_level_link()
			and m.level_link_from() == tile
			and m.level_link_to() == next
		):
			await _use_level_link(m)
			return
