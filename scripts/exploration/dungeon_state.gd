## What a dungeon keeps between two visits, written into [member GameSession.dungeon_states].
##
## The design doc ("Exit + Reentry"): environments and examinable decor stay the same; rivals who
## had not disappeared stay where they were when the player left; initial spawns do not happen
## again, periodic spawns resume. And ("Walls + Decors"): unexamined special decor keeps its
## position, examined ones disappear when the players leave, and as many new ones are placed at
## random among the places level design allows ([member DungeonConfig.decor_spots]).
##
## [method capture] is called on leaving and [method restore] on a later visit, over the dungeon
## freshly built from level design: what the state says replaces what was built. A mechanism says
## what it keeps through `save_state` and `restore_state`; whatever it does not keep starts afresh,
## which is how elevators, cycling gateways, crystals and dug ground behave.
##
## Beside what the dungeon holds, the state counts the visits that have ended (`visits`), keeps
## the traps `[spawn_at_entry]` drew (`drawn_traps`) and what has been drawn or spawned once and
## for all (`traps_drawn`, `decor_drawn`, `populated`), and how many times the Coal Vetch's
## corruptible agent has been paid (`vetch_bribes`): the price goes on rising from one visit to the
## next, while the arrivals start over with each visit, since they come when the player "stays too
## long", counted from the start of the visit. See [method visit_record].
##
## Everything stored is plain JSON, since [SaveSystem] writes it as such: a tile is [x, y, z], and
## numbers read back as floats.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const DuoLook := preload("res://scripts/moods/duo_look.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const RivalConduct := preload("res://scripts/exploration/rival_conduct.gd")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const Chest := preload("res://scripts/exploration/mechanisms/chest.gd")
const ExaminableDecor := preload("res://scripts/exploration/mechanisms/examinable_decor.gd")
const DungeonEntry := preload("res://scripts/exploration/dungeon_entry.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")


## The state of `dm` as the players leave it. Draws the places of the decor that replaces what was
## examined, with `rng`.
static func capture(dm, rng: RandomNumberGenerator = null) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var mechanisms := {}
	var chests: Array = []
	var decor: Array = []
	var examined: Array = []
	for m in _mechanisms(dm):
		if m is ExaminableDecor:
			var entry := {
				"tile": _pack(m.tile), "type": int(m.decor_type), "wall": _pack(m.wall_dir)
			}
			(examined if m.has_been_examined() else decor).append(entry)
			continue
		# A chest that fixed contents made may have been dropped during the visit (the dieverting),
		# and level design would not build it again.
		if m is Chest and not m.fixed_loot.is_empty() and not m.is_opened():
			chests.append({"tile": _pack(m.tile), "loot": _strings(m.fixed_loot)})
		var state: Dictionary = m.save_state()
		if not state.is_empty():
			mechanisms[_key(m)] = state
	_replace_decor(dm, decor, examined, rng)
	var groups: Array = []
	for rival in dm.rivals():
		if is_instance_valid(rival):
			groups.append(_pack_group(rival))
	var lit: Array = []
	for tile in dm.sight.lit_tiles():
		lit.append(_pack(tile))
	var visit: Dictionary = dm.visit
	var bribes := int(visit.get("vetch_bribes", 0))
	if dm.coal_vetch != null:
		bribes = dm.coal_vetch.bribes
	return {
		"mechanisms": mechanisms,
		"chests": chests,
		"decor": decor,
		"groups": groups,
		"lit": lit,
		"visits": int(visit.get("number", 1)),
		"drawn_traps": visit.get("traps", []).duplicate(true),
		"traps_drawn": bool(visit.get("traps_drawn", false)),
		"decor_drawn": bool(visit.get("decor_drawn", false)),
		"populated": bool(visit.get("populated", false)),
		"vetch_bribes": bribes,
	}


## What [member DungeonManager.visit] starts from, `state` being what [method capture] last wrote
## for the dungeon (empty before the first visit). A state written before these fields existed comes
## from at least one visit, which spawned the rivals at entry as the game then did.
static func visit_record(state: Dictionary) -> Dictionary:
	var returning := not state.is_empty()
	var ended := maxi(1, int(state.get("visits", 1))) if returning else 0
	return {
		"number": ended + 1,
		"traps": state.get("drawn_traps", []).duplicate(true),
		"traps_drawn": bool(state.get("traps_drawn", false)),
		"decor_drawn": bool(state.get("decor_drawn", false)),
		"populated": bool(state.get("populated", returning)),
		"vetch_bribes": int(state.get("vetch_bribes", 0)),
	}


## Puts `state`, as [method capture] returned it, over the freshly built `dm`. `entrance` is where
## the player is about to stand: a group that was left there is moved next to it.
static func restore(dm, state: Dictionary, entrance: Vector3i) -> void:
	_restore_decor(dm, state.get("decor", []))
	# The traps drawn at entry, which level design does not build: back first, so that what the
	# mechanisms' states say (sprung, revealed) finds them.
	for entry in state.get("drawn_traps", []):
		DungeonEntry.place_trap(dm, _unpack(entry.tile), String(entry.type))
	for entry in state.get("chests", []):
		var tile := _unpack(entry.tile)
		if _chest_at(dm, tile) == null:
			var chest := Chest.new()
			chest.fixed_loot.assign(_names(entry.loot))
			_add(dm, chest, tile)
	var saved: Dictionary = state.get("mechanisms", {})
	for m in _mechanisms(dm):
		var key := _key(m)
		if saved.has(key):
			m.restore_state(saved[key])
		m.reset_between_visits()
	for rival in dm.rivals():
		rival.remove_from_dungeon()
	for entry in state.get("groups", []):
		_restore_group(dm, entry, entrance)
	var lit: Array = []
	for tile in state.get("lit", []):
		lit.append(_unpack(tile))
	dm.sight.light_tiles(lit)


# --- Mechanisms ---


static func _mechanisms(dm) -> Array:
	var out: Array = []
	for child in dm.get_children():
		if child.is_in_group("dungeon_mechanism") and not child.is_queued_for_deletion():
			out.append(child)
	return out


## What tells one mechanism of a dungeon from another from one visit to the next: its script, its
## tile and, for one that sits on an edge, which edge.
static func _key(m) -> String:
	var script: Script = m.get_script()
	var edge: Variant = m.get("edge_dir")
	return "%s %s %s" % [script.resource_path.get_file(), m.tile, "" if edge == null else str(edge)]


static func _chest_at(dm, tile: Vector3i) -> Node:
	for m in dm.mechanisms_at(tile):
		if m is Chest:
			return m
	return null


static func _add(dm, mechanism: Node3D, tile: Vector3i) -> void:
	mechanism.position = dm.tile_to_world(tile)
	dm.add_child(mechanism)


# --- Examinable decor ---


## Appends to `decor` one new piece for each of `examined`, of the same type, on a free place drawn
## among the dungeon's decor spots. Never where a piece was just examined. With no place left, the
## examined piece is simply gone.
static func _replace_decor(dm, decor: Array, examined: Array, rng: RandomNumberGenerator) -> void:
	if dm.config == null or examined.is_empty():
		return
	var taken := {}
	for entry in decor + examined:
		taken[_unpack(entry.tile)] = true
	var free: Array[Vector3i] = []
	for spot in dm.config.decor_spots:
		if not taken.has(spot) and dm.mechanisms_at(spot).is_empty():
			free.append(spot)
	for entry in examined:
		if free.is_empty():
			return
		var index := rng.randi_range(0, free.size() - 1)
		var wall := DungeonEntry.pick_wall(dm, free[index], rng)
		decor.append({"tile": _pack(free[index]), "type": entry.type, "wall": _pack(wall)})
		free.remove_at(index)


static func _restore_decor(dm, decor: Array) -> void:
	for m in _mechanisms(dm):
		if m is ExaminableDecor:
			dm.remove_child(m)  # unregisters it at once
			m.queue_free()
	for entry in decor:
		var piece := ExaminableDecor.new()
		piece.decor_type = int(entry.type) as ExaminableDecor.DecorType
		if entry.has("wall"):  # a save from before decor hung on walls has none
			piece.wall_dir = _unpack(entry.wall)
		_add(dm, piece, _unpack(entry.tile))


# --- Rival groups ---


static func _pack_group(rival) -> Dictionary:
	var members: Array = []
	for m in rival.members:
		(
			members
			. append(
				{
					"species": String(m.species_id),
					"den": m.den,
					"max_den": m.max_den,
					"eth": m.eth,
					"max_eth": m.max_eth,
					"objects": _strings(m.objects),
					"objects_known": m.objects_known,
					"forlorn": m.forlorn,
					"mood": m.mood.pack(),
				}
			)
		)
	return {
		"tile": _pack(rival.tile),
		"fall_chance": rival.bridge_fall_chance,
		"members": members,
		"conduct": rival.conduct.pack(),
	}


static func _restore_group(dm, entry: Dictionary, entrance: Vector3i) -> void:
	var members: Array = []
	for saved in entry.members:
		var member := RivalMember.new(
			StringName(saved.species), int(saved.max_den), int(saved.max_eth)
		)
		member.den = int(saved.den)
		member.eth = int(saved.eth)
		member.objects.assign(_names(saved.objects))
		member.objects_known = bool(saved.objects_known)
		member.forlorn = bool(saved.forlorn)  # its maximums were saved already raised
		if saved.has("mood"):  # absent from a save made before moods: the species' default stays
			member.mood = Mood.unpack(saved.mood)
		DuoLook.show_to(member)
		members.append(member)
	var tile: Vector3i = dm.tile_search.free_tile_near(_unpack(entry.tile))
	if tile == entrance:
		var around: Array[Vector3i] = dm.tile_search.free_tiles_for_rivals_near(entrance, 3)
		if not around.is_empty():
			tile = around[0]
	var group = RIVAL_SCENE.instantiate()
	group.members = members
	group.bridge_fall_chance = float(entry.fall_chance)
	if entry.has("conduct"):  # absent from a save made before the behaviours
		group.conduct = RivalConduct.unpack(entry.conduct)
	group.position = dm.tile_to_world(tile)
	dm.add_child(group)


# --- JSON ---


static func _pack(tile: Vector3i) -> Array:
	return [tile.x, tile.y, tile.z]


static func _unpack(value: Array) -> Vector3i:
	return Vector3i(int(value[0]), int(value[1]), int(value[2]))


static func _strings(names: Array) -> Array:
	var out: Array = []
	for n in names:
		out.append(String(n))
	return out


static func _names(strings: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for s in strings:
		out.append(StringName(s))
	return out
