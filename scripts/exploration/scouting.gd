## The watch of Static Camouflage, from the design doc: the player turns into a motionless object
## and the wandering rival groups are shown ONE AT A TIME — their exact number and species. At
## each, the player either takes that group on or keeps waiting for the next. There are 2 to 4
## groups in all; waiting through the last one ends the watch with "It seems no other group is
## wandering here". Taking a group on ends the transformation, and no further group is shown.
##
## Held by the [DungeonManager] as [member DungeonManager.scouting]. The choice is two
## [ExplorationAction]s that replace the usual menu while the watch lasts ([method actions]); the
## HUD shows [method description] for as long as a group is pending.
##
## Decisions where the doc is silent:
## - which groups are shown: for each of the 2 to 4 places of the watch, either an unknown group
##   (below) or a random draw among the groups on the map, none twice. A place that gets neither
##   is dropped: fewer than the draw when the map holds too few, none at all when there is nothing
##   to show;
## - the watch takes one turn, as using any ability does, once it ends: nothing on the map moves
##   while the player picks. Taking a group on ends it too, and the turn is resolved before the
##   encounter opens;
## - the player cannot move for the watch (the transformation is immobile).
##
## - a group holding a Forlorn member is [member BalanceData.camouflage_forlorn_weight] times as
##   likely to be among those shown (the doc has Forlorn shapes "likelier than by default"), and
##   a Forlorn member is shown as such;
##
## Unknown groups. The doc: each group shown has "X % chances (Y % if this ability is used while
## next to or on litter) of including unknown species and variations (rare colours, Forlorn
## shape)". Our reading:
## - each place of the watch rolls [member BalanceData.camouflage_unknown_chance], or
##   [member BalanceData.camouflage_unknown_litter_chance] when unrecycled litter is on one of the
##   four tiles next to the player (or under them) as the watch begins;
## - a success shows a group that is NOT on the map ([UnseenGroup]): composed within the dungeon's
##   random-draw bounds, its first member a species the encyclopaedia has no information on, drawn
##   among [member DungeonConfig.possible_species] by their rarity; the others as in any draw;
## - its members are Forlorn with their usual chance ([method RivalSpawner.forlorn_chance_for])
##   times [member BalanceData.camouflage_forlorn_weight];
## - it is shown like any other, and exists only if taken on: it then appears on the nearest free
##   tile ([method _arrival_tile]) and from there on is an ordinary group of the map. Waited past,
##   it leaves nothing behind;
## - there is none in a dungeon that draws no group at random, once every one of its species is
##   known, when the spawn limit is reached, or with no tile for the group to appear on.
##
## TODO: the doc's "rare colours" are not built: no variety has one.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const ExplorationAction := preload("res://scripts/exploration/exploration_action.gd")
const RivalSpawner := preload("res://scripts/exploration/rival_spawner.gd")
const Litter := preload("res://scripts/exploration/mechanisms/litter.gd")

const MIN_GROUPS := 2
const MAX_GROUPS := 4

## How far, in walkable steps, an unknown group taken on may appear from the player.
const ARRIVAL_REACH := 32


## A group the watch shows although it is not on the map: nothing but its makeup.
class UnseenGroup:
	extends RefCounted
	## `rival_member.gd` instances, as on a group of the map.
	var members: Array = []


var active := false

var _dungeon
var _player
var _rng: RandomNumberGenerator
## What will be shown, in order: groups of the map and [UnseenGroup]s.
var _queue: Array = []
var _shown := 0
var _total := 0


func _init(dungeon) -> void:
	_dungeon = dungeon


## Starts the watch over `groups` (the rival groups on the map). Draws 2 to 4 places with `rng`,
## filled from them or with unknown groups. With nothing to show, says so and does not start.
## `player` is held still until the watch ends.
func begin(groups: Array, rng: RandomNumberGenerator, player = null) -> void:
	end()
	var pool: Array = []
	for g in groups:
		if is_instance_valid(g):
			pool.append(g)
	var wanted := rng.randi_range(MIN_GROUPS, MAX_GROUPS)
	_rng = rng
	_queue = []
	var spawner = _unknown_spawner(rng)
	var unknown: Array[StringName] = []
	if spawner != null:
		unknown = _unknown_species(spawner.config)
	var chance := 0.0 if unknown.is_empty() else unknown_chance()
	for place in wanted:
		if chance > 0.0 and rng.randf() < chance:
			_queue.append(_compose_unseen(spawner, unknown))
		elif not pool.is_empty():
			_queue.append(pool.pop_at(_draw_index(pool, rng)))
	_total = _queue.size()
	_shown = 0
	if _queue.is_empty():
		_dungeon.post_message(TranslationServer.translate("UI_SCOUT_NONE_LEFT"))
		return
	active = true
	_player = player
	if _player != null:
		_player.lock_input(&"scouting")
	_shown = 1


## The index of the next group shown: weighted, a group with a Forlorn member counting for
## [member BalanceData.camouflage_forlorn_weight].
func _draw_index(pool: Array, rng: RandomNumberGenerator) -> int:
	var forlorn_weight := maxi(1, BalanceData.current().camouflage_forlorn_weight)
	var weights: Array[int] = []
	var total := 0
	for g in pool:
		var w := forlorn_weight if has_forlorn(g) else 1
		weights.append(w)
		total += w
	var roll := rng.randi_range(1, total)
	for i in weights.size():
		roll -= weights[i]
		if roll <= 0:
			return i
	return pool.size() - 1


## The chance, for each place of a watch begun now, of showing an unknown group.
func unknown_chance() -> float:
	var balance := BalanceData.current()
	if by_litter():
		return balance.camouflage_unknown_litter_chance
	return balance.camouflage_unknown_chance


## Whether unrecycled litter is next to the player or under them. Litter is an obstacle until
## recycled, and ordinary floor afterwards.
func by_litter() -> bool:
	var at: Vector3i = _dungeon.player_tile()
	var tiles: Array[Vector3i] = [at]
	for delta in _dungeon.tile_search.NEIGHBOURS:
		tiles.append(at + delta)
	for tile in tiles:
		for m in _dungeon.mechanisms_at(tile):
			if m is Litter and not m.is_recycled():
				return true
	return false


## What composes an unknown group here, drawing from `rng`. Null where there can be none: no
## spawn rules or no random draw in them, the spawn limit reached, or no tile to appear on.
func _unknown_spawner(rng: RandomNumberGenerator):
	# `get`: a check that only reads groups stands in a dungeon with no configuration at all.
	var config = _dungeon.get("config")
	if config == null or config.group_size_max <= 0:
		return null
	var spawner = RivalSpawner.new(config, _dungeon)
	spawner.rng = rng
	if spawner.room_left() <= 0 or _arrival_tile() == null:
		return null
	return spawner


## The species a group of this dungeon can be drawn from that the encyclopaedia knows nothing of.
func _unknown_species(config: DungeonConfig) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in config.possible_species:
		if GameData.species(id) != null and not GameSession.knows_species(id):
			out.append(id)
	return out


func _compose_unseen(spawner, unknown: Array[StringName]) -> UnseenGroup:
	var balance := BalanceData.current()
	var group := UnseenGroup.new()
	group.members = spawner.compose_around(
		spawner.draw_among(unknown), balance.camouflage_forlorn_weight
	)
	return group


## Where an unknown group taken on appears: the free tile fewest steps from the player, with no
## mechanism on it and outside safe areas, which rivals keep out of. Null when there is none.
func _arrival_tile() -> Variant:
	var from: Vector3i = _dungeon.player_tile()
	# The distances come out in the order the walk reached them: the first fit is a nearest one.
	var steps: Dictionary = _dungeon.tile_search.walking_distances(from, ARRIVAL_REACH)
	for tile in steps:
		if tile == from or not _dungeon.mechanisms_at(tile).is_empty():
			continue
		if not _dungeon.safe_areas.has(tile):
			return tile
	return null


## Puts an unknown group on the map, and returns the group it has become. Null with nowhere to.
func _materialise(unseen: UnseenGroup) -> Node:
	var tile: Variant = _arrival_tile()
	if tile == null:
		return null
	var spawner = RivalSpawner.new(_dungeon.config, _dungeon)
	spawner.rng = _rng
	return spawner.spawn_group(unseen.members, tile)


## Whether a group holds a Forlorn member.
static func has_forlorn(group: Object) -> bool:
	for m in group.members:
		if m.forlorn:
			return true
	return false


## The group currently shown — one of the map's, or an [UnseenGroup] — or null.
func current() -> Object:
	if not active or _shown < 1 or _shown > _queue.size():
		return null
	return _queue[_shown - 1]


## What the player sees of the current group: its place in the watch, and its exact makeup.
func description() -> String:
	var group := current()
	if group == null:
		return ""
	# Keyed by species, then by shape, so that a Forlorn member is told apart from its kin.
	var counts: Dictionary = {}
	for m in group.members:
		var key := [m.species_id, m.forlorn]
		counts[key] = int(counts.get(key, 0)) + 1
	var parts: Array[String] = []
	for key in counts:
		var id: StringName = key[0]
		var name := String(id)
		var sp = GameData.species(id)
		if sp != null:
			name = String(TranslationServer.translate(sp.name_key()))
		var line := String(
			TranslationServer.translate("UI_SCOUT_MEMBER_FORLORN" if key[1] else "UI_SCOUT_MEMBER")
		)
		parts.append(line % [counts[key], name])
	var head := String(TranslationServer.translate("UI_SCOUT_GROUP"))
	return head % [_shown, _total, ", ".join(parts)]


## The choice offered while a group is shown. Empty outside a watch.
func actions() -> Array:
	if not active:
		return []
	return [
		ExplorationAction.new(&"scout_engage", "UI_ACTION_SCOUT_ENGAGE", Callable(self, "engage")),
		ExplorationAction.new(&"scout_wait", "UI_ACTION_SCOUT_WAIT", Callable(self, "wait")),
	]


## Takes the shown group on: the transformation is over, no other group is shown, and an
## encounter is requested. An unknown group appears on the map first.
func engage() -> void:
	var group := current()
	if group == null:
		return
	if group is UnseenGroup:
		group = _materialise(group)
	end()
	if group != null:
		_dungeon.request_encounter(group, false)


## Keeps waiting: the next group is shown, or the watch ends when that was the last. Returns
## whether it ended.
func wait() -> bool:
	if not active:
		return false
	_shown += 1
	if _shown > _queue.size():
		end()
		_dungeon.post_message(TranslationServer.translate("UI_SCOUT_NONE_LEFT"))
	return not active


## Ends the watch and lets the player move again.
func end() -> void:
	active = false
	_queue = []
	_shown = 0
	_total = 0
	if _player != null and is_instance_valid(_player):
		_player.unlock_input(&"scouting")
	_player = null
