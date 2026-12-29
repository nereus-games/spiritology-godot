## Makes rival groups appear in a dungeon, following its [DungeonConfig].
##
## The rule, from level design:
## - the dungeon has S spawn points, tiles where a group may appear;
## - P groups appear on first entering it ([method populate]), then N more every T turns
##   ([method on_turn]);
## - each group is composed at random X % of the time — varieties from a list, a number of
##   individuals, a maximum DEN and ETH each, all drawn within bounds — and otherwise picked from
##   a list of special compositions ([method roll_composition]);
## - outside that system, fixed groups appear once, on their own tile, on first entry.
##
## A spawn point is never the player's tile nor next to it: a group that appears in contact would
## open an encounter nobody saw coming. Free points go first; when every one is occupied the new
## group appears anyway, and the occupant is pushed to an adjacent tile, by the same rule as a
## Teleport Gate's arrival ([method TileSearch.push_group_aside]). Nothing spawns past
## [member DungeonConfig.rival_limit] groups on the map.
##
## Varieties of a random group are weighted by their rarity in the dungeon: rare 1, normal and
## common by [BalanceData].
##
## Forlorn: each member of a composed group (drawn or picked from a special composition, not a
## fixed group) is its species' Forlorn variant with the chance [member BalanceData.forlorn_chance],
## about 1 %, raised by the doc's modifiers ([method forlorn_chance_for]), rolled once as the group
## is composed ([method roll_forlorn]).
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const DuoLook := preload("res://scripts/moods/duo_look.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const RivalConduct := preload("res://scripts/exploration/rival_conduct.gd")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")

var config: DungeonConfig
var rng := RandomNumberGenerator.new()
## The special composition the last [method roll_composition] picked, null when it drew the group:
## what [method spawn_group] takes the group's behaviour from.
var composed: RivalGroupData = null
var _dungeon


## A negative `seed` draws a random one; a fixed one makes every composition reproducible.
func _init(p_config: DungeonConfig, dungeon, seed: int = -1) -> void:
	config = p_config
	_dungeon = dungeon
	if seed < 0:
		rng.randomize()
	else:
		rng.seed = seed


## First entry: the fixed groups on their tiles, then [member DungeonConfig.initial_spawns]
## groups on spawn points. Returns the groups that appeared.
func populate() -> Array:
	var spawned: Array = []
	for group in config.fixed_groups:
		var members := _members_of(group)
		if members.is_empty():
			continue
		spawned.append(spawn_group(members, _dungeon.tile_search.free_tile_near(group.tile), group))
	spawned.append_array(spawn_groups(config.initial_spawns))
	return spawned


## Called on every exploration turn: every [member DungeonConfig.spawn_interval_turns] turns,
## [member DungeonConfig.spawns_per_wave] more groups. Returns the groups that appeared.
func on_turn(turn: int) -> Array:
	var interval := config.spawn_interval_turns
	if interval <= 0 or turn <= 0 or turn % interval != 0:
		return []
	return spawn_groups(wave_size())


## Groups in the next wave: [member DungeonConfig.spawns_per_wave], widened by
## [member BalanceData.wave_psy_extra_groups] above [member BalanceData.wave_psy_threshold] PSY.
## The doc has waves "grow wider first", and the interval shrink only if that is not enough.
func wave_size() -> int:
	var balance := BalanceData.current()
	if GameSession.psy_score > balance.wave_psy_threshold:
		return config.spawns_per_wave + balance.wave_psy_extra_groups
	return config.spawns_per_wave


## How many more groups the dungeon's spawn limit allows right now. Large when there is none.
func room_left() -> int:
	if config.rival_limit <= 0:
		return 1 << 30
	return maxi(0, config.rival_limit - _dungeon.rivals().size())


## Up to `count` groups, on spawn points and within the spawn limit. Free points are used first,
## each once; when none is left, a group takes an occupied point and pushes its occupant aside.
func spawn_groups(count: int) -> Array:
	var spawned: Array = []
	var free := free_spawn_points()
	var occupied := occupied_spawn_points()
	while spawned.size() < count and room_left() > 0:
		var members := roll_composition()
		if members.is_empty():
			break  # nothing to compose a group from
		var group = null
		if not free.is_empty():
			var index := rng.randi_range(0, free.size() - 1)
			group = spawn_group(members, free[index], composed)
			free.remove_at(index)
		else:
			group = _spawn_pushing(members, occupied)
		if group == null:
			break  # no point left, free or pushable
		spawned.append(group)
	return spawned


## Up to `count` groups on free tiles within `radius` of `origin`, never on the player's tile, and
## within the spawn limit. Composed by the normal rules. For spawns that do not come from the
## dungeon's own points: examined decor, a dig.
func spawn_groups_near(origin: Vector3i, count: int, radius: int) -> Array:
	var spawned: Array = []
	for tile in _dungeon.tile_search.free_tiles_for_rivals_near(origin, radius):
		if spawned.size() >= count or room_left() <= 0:
			break
		var members := roll_composition()
		if members.is_empty():
			break
		spawned.append(spawn_group(members, tile, composed))
	return spawned


## The doc's "interaction with examinable decors (or crumbly grounds)" at a high PSY: above
## [member BalanceData.decor_psy_threshold], a [member BalanceData.decor_spawn_chance] chance (the
## doc: PSY 20, 45 %) of one or more groups near `origin`, never on the player's tile, composed by
## the dungeon's normal spawning rules and held to its spawn limit. A room with no such rules (no
## [DungeonConfig]) spawns nothing. Returns whether any came; the caller tells the player.
static func stir(dungeon, origin: Vector3i) -> bool:
	var balance := BalanceData.current()
	if dungeon == null or dungeon.config == null:
		return false
	if GameSession.psy_score <= balance.decor_psy_threshold:
		return false
	if randf() >= balance.decor_spawn_chance:
		return false
	var spawner := new(dungeon.config, dungeon)
	var count := randi_range(1, balance.decor_spawn_groups_max)
	return not spawner.spawn_groups_near(origin, count, balance.decor_spawn_radius).is_empty()


## Spawns on a random occupied point, pushing its occupant aside. A point whose occupant cannot
## be moved is dropped from `occupied` and another is tried. Null when none works.
func _spawn_pushing(members: Array, occupied: Array[Vector3i]) -> Node:
	while not occupied.is_empty():
		var index := rng.randi_range(0, occupied.size() - 1)
		var point := occupied[index]
		var there: Node = _dungeon.occupant_at(point)
		if there == null or _dungeon.tile_search.push_group_aside(there):
			return spawn_group(members, point, composed)
		occupied.remove_at(index)
	return null


## The spawn points a group may appear on right now: on the floor, unoccupied, outside any safe
## area, and neither on the player's tile nor next to it.
func free_spawn_points() -> Array[Vector3i]:
	return _spawn_points(false)


## The same, but occupied by a rival group: where a new group may still appear, pushing it aside.
func occupied_spawn_points() -> Array[Vector3i]:
	return _spawn_points(true)


func _spawn_points(occupied: bool) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var player: Vector3i = _dungeon.player_tile()
	for point in config.spawn_points:
		if not _dungeon.is_floor(point) or _dungeon.safe_areas.has(point):
			continue
		if _dungeon.is_blocked_by_mechanism(point):
			continue
		if (_dungeon.occupant_at(point) != null) != occupied:
			continue
		var d: Vector3i = (point - player).abs()
		if point.y == player.y and d.x + d.z <= 1:
			continue
		out.append(point)
	return out


## The members of one new group, as `rival_member.gd` instances: drawn at random with the
## chance [member DungeonConfig.random_composition_chance], a special composition otherwise.
## Falls back on whichever of the two the dungeon actually provides; empty when it provides
## neither.
func roll_composition() -> Array:
	var can_draw := not config.possible_species.is_empty() and config.group_size_max > 0
	var can_pick := not config.special_compositions.is_empty()
	var draw := can_draw and (not can_pick or rng.randf() < config.random_composition_chance)
	var members: Array = []
	composed = null
	if draw:
		members = _draw_members()
	elif can_pick:
		var index := rng.randi_range(0, config.special_compositions.size() - 1)
		composed = config.special_compositions[index]
		members = _members_of(composed)
	roll_forlorn(members)
	return members


## A drawn group whose first member is of `lead`, each member Forlorn with its usual chance
## ([method forlorn_chance_for]) times `forlorn_factor`. For the groups Static Camouflage shows
## that are not on the map.
func compose_around(lead: StringName, forlorn_factor: float = 1.0) -> Array:
	var members := _draw_members(lead)
	roll_forlorn(members, -1.0, forlorn_factor)
	return members


## Makes each of `members` Forlorn with `chance`, by default (a negative one) its own
## [method forlorn_chance_for], times `factor`, capped at 1. Returns how many became so.
func roll_forlorn(members: Array, chance := -1.0, factor := 1.0) -> int:
	var made := 0
	for m in members:
		var p := chance if chance >= 0.0 else forlorn_chance_for(m.species_id)
		if rng.randf() < minf(1.0, p * factor):
			m.make_forlorn()
			made += 1
	return made


## The chance that a new rival of `species` is Forlorn: [member BalanceData.forlorn_chance] plus
## the doc's modifiers ("Rival Spawning"), each added when it holds: the main character, and the
## teammate, of the species' Spiricosm of origin; the species' main encyclopaedia page complete;
## every other species' main page complete. The doc's rows for a preferred region, a costume and
## the late game are not read: nothing in the data says them yet.
func forlorn_chance_for(species: StringName) -> float:
	var balance := BalanceData.current()
	var chance := balance.forlorn_chance
	var data: SpeciesData = GameData.species(species)
	if data == null:
		return chance
	if _same_origin(GameSession.main_character, data.spiricosm):
		chance += balance.forlorn_bonus_main_origin
	if _same_origin(GameSession.teammate, data.spiricosm):
		chance += balance.forlorn_bonus_teammate_origin
	if GameSession.is_page_complete(species):
		chance += balance.forlorn_bonus_page_complete
	if _all_other_pages_complete(species):
		chance += balance.forlorn_bonus_all_pages_complete
	return chance


func _same_origin(character: StringName, spiricosm: GameEnums.Spiricosm) -> bool:
	if character == &"":
		return false
	var data: SpeciesData = GameData.species(character)
	return data != null and data.spiricosm == spiricosm


func _all_other_pages_complete(species: StringName) -> bool:
	var others := 0
	for data in GameData.all_species():
		if data.id == species:
			continue
		if not GameSession.is_page_complete(data.id):
			return false
		others += 1
	return others > 0


## The weight of a variety in a random draw: its rarity here, rare 1, normal and common from
## [BalanceData].
func species_weight(species: StringName) -> int:
	var balance := BalanceData.current()
	if config.rare_species.has(species):
		return 1
	if config.common_species.has(species):
		return maxi(1, balance.spawn_weight_common)
	return maxi(1, balance.spawn_weight_normal)


## One of `pool`, weighted by rarity ([method species_weight]). `pool` must not be empty.
func draw_among(pool: Array[StringName]) -> StringName:
	var total := 0
	for species in pool:
		total += species_weight(species)
	var roll := rng.randi_range(1, total)
	for species in pool:
		roll -= species_weight(species)
		if roll <= 0:
			return species
	return pool[0]


## A group drawn within the configuration's bounds. A `lead` species, when given, is that of its
## first member.
func _draw_members(lead := &"") -> Array:
	var members: Array = []
	var size := rng.randi_range(config.group_size_min, config.group_size_max)
	for i in size:
		var species: StringName = lead
		if i > 0 or lead == &"":
			species = draw_among(config.possible_species)
		var max_den := rng.randi_range(config.member_max_den_min, config.member_max_den_max)
		var max_eth := rng.randi_range(config.member_max_eth_min, config.member_max_eth_max)
		var member := RivalMember.new(species, max_den, max_eth)
		member.objects = roll_objects(species)
		member.mood = _starting_mood(member)
		members.append(member)
	return members


func _members_of(group: RivalGroupData) -> Array:
	var members: Array = []
	if group == null:
		return members
	for m in group.members:
		if m != null:
			var member := RivalMember.new(m.species_id, m.max_den, m.max_eth)
			member.objects = roll_objects(m.species_id)
			if m.aggressive:
				member.mood = Mood.aggressive()
			elif group.imposes_mood:
				member.mood = Mood.new(group.mood_listening, group.mood_drive)
			else:
				member.mood = _starting_mood(member)
			members.append(member)
	return members


## The mood a new rival starts from here: its species', the dungeon's, and what PSY makes of it.
func _starting_mood(member: RivalMember) -> Mood:
	return Mood.starting(
		member.species(), Vector2i(config.mood_listening, config.mood_drive), GameSession.psy_score
	)


## The objects a new rival of this variety carries: each one the variety may drop (`loot` in its
## data) with the chance [member BalanceData.rival_object_chance]. Rolled once, here, so what a
## rival carries is fixed from its first appearance and an Examine only reveals it.
func roll_objects(species: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var path := "res://data/species/%s.tres" % species
	if not ResourceLoader.exists(path):
		return out
	var data: SpeciesData = load(path)
	var chance := BalanceData.current().rival_object_chance
	for id in data.loot:
		if rng.randf() < chance:
			out.append(id)
	return out


## Puts a group of `members` on `tile`. It registers itself with the dungeon once in the tree. It
## behaves as `placed` says, when level design set that, and as the dungeon does otherwise.
func spawn_group(members: Array, tile: Vector3i, placed: RivalGroupData = null) -> Node:
	var group = RIVAL_SCENE.instantiate()
	group.members = members
	var own := placed != null and placed.sets_behaviour
	group.conduct = RivalConduct.of(placed if own else config)
	for m in members:
		DuoLook.show_to(m)
	group.position = _dungeon.tile_to_world(tile)
	_dungeon.add_child(group)
	return group
