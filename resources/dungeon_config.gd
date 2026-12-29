## What a dungeon can contain.
##
## Exists so the right heavy assets can be preloaded on entry. The rule: light data is
## loaded wholesale at boot, heavy assets (sprites, audio) per dungeon, through
## ResourceLoader.load_threaded_request during the entry fade. The dungeon itself is a
## separate Godot 3D scene ([member scene_path]).
class_name DungeonConfig
extends Resource

## Slug, and the base of this dungeon's translation keys.
@export var id: StringName

## The 3D scene exploration loads for this dungeon.
@export_file("*.tscn") var scene_path: String = ""

## The varieties a randomly composed rival group is drawn from. Their sprites are preloaded on
## entry, along with those of the special compositions and fixed groups
## ([method all_rival_species]).
@export var possible_species: Array[StringName] = []

## Of [member possible_species], those that are COMMON here and those that are RARE; the rest
## are normal. A species is weighted by its rarity when a random group is drawn: see
## [member BalanceData.spawn_weight_common] and [member BalanceData.spawn_weight_normal].
@export var common_species: Array[StringName] = []
@export var rare_species: Array[StringName] = []

## Is this dungeon dark? Sight is then limited and rivals are heard rather than seen; see
## [DungeonSight]. A PSY above the fourth rung makes any dungeon dark, whatever this says.
@export var dark := false

## The dungeon's mood, added to the starting mood of every rival that spawns here: a tense dungeon
## gives listening -1. See `scripts/moods/mood.gd`.
@export_range(-4, 4) var mood_listening: int = 0
@export_range(-4, 4) var mood_drive: int = 0

## Added to the Talker chance of every rival met here, in points: 0.10 where they talk more, -0.10
## where they talk less. A species that does not talk at all still does not.
@export_range(-1.0, 1.0) var talker_chance_bonus := 0.0

## What the groups generated here do, before and after noticing the duo. A placed group can have its
## own ([member RivalGroupData.sets_behaviour]); a mood can override the reaction.
@export var activity := GameEnums.RivalActivity.WANDERING
@export var reaction := GameEnums.RivalReaction.PURSUIT

## Ambient music, loaded with the rest of the dungeon's assets.
@export_file("*.ogg", "*.wav") var ambient_music: String = ""

@export_group("World map")

## Whether the world map lists this dungeon.
@export var on_world_map := false

## Whether it can be entered from the start of a game, before any exit has unlocked it.
@export var open_from_start := false

## A "bonus" dungeon, reached through a secondary exit: hidden from the world map until unlocked.
@export var bonus := false

## The dungeons the MAIN exit unlocks. Every exit of the layout is a main one, except the entrance
## and the tiles listed in [member side_exits].
@export var unlocks: Array[StringName] = []

## The secondary exits, each with what it unlocks.
@export var side_exits: Array[DungeonSideExit] = []

## Where a new examinable decor may be placed on a later visit, in place of one that was examined.
@export var decor_spots: Array[Vector3i] = []

@export_group("Rival spawns")

## S: the tiles where a rival group may appear. How many there are is the dungeon's S.
@export var spawn_points: Array[Vector3i] = []

## The spawn limit: the most rival groups on the map at once, past which nothing spawns. 0 means
## no limit. The doc says "rivals"; counting groups rather than individuals is our reading.
@export var rival_limit: int = 0

## P: groups that appear on first entering the dungeon.
@export var initial_spawns: int = 0

## N: groups that appear every [member spawn_interval_turns] turns.
@export var spawns_per_wave: int = 0

## T: turns between two waves of [member spawns_per_wave] groups. 0 means no waves.
@export var spawn_interval_turns: int = 0

## X: the chance a spawned group is composed at random, from [member possible_species] and the
## bounds below; otherwise it is one of [member special_compositions]. The design doc keeps it
## between 50 % and 100 %, which is to say preset compositions in 0 to 50 % of spawns.
@export_range(0.5, 1.0) var random_composition_chance: float = 1.0

## How many individuals a randomly composed group holds.
@export var group_size_min: int = 1
@export var group_size_max: int = 1

## The maximum DEN each individual of a random group is given, drawn in this range.
@export var member_max_den_min: int = 50
@export var member_max_den_max: int = 50

## The maximum ETH each individual of a random group is given, drawn in this range.
@export var member_max_eth_min: int = 50
@export var member_max_eth_max: int = 50

## The predefined compositions a spawn picks from when it is not drawn at random.
@export var special_compositions: Array[RivalGroupData] = []

## Groups whose composition AND position level design sets outside the spawn system — a tutorial
## rival, a boss. Each appears once, on its own [member RivalGroupData.tile], on first entry.
@export var fixed_groups: Array[RivalGroupData] = []

@export_group("Coal Vetch")

## Agents of the Coal Vetch who arrive if the player stays too long: each one at its own arrival
## point on its own turn of the visit, and then on the shortest path to the player. Empty means
## the Coal Vetch never comes to this dungeon.
@export var coal_vetch_arrivals: Array[CoalVetchArrival] = []

## Whether one agent can be corrupted: standing on [member corruptible_agent_tile], it delays every
## agent still to arrive, for a price in objects that rises each time.
@export var has_corruptible_agent: bool = false
@export var corruptible_agent_tile: Vector3i = Vector3i.ZERO


## Every variety a rival group can be made of here — random, special or fixed. What has to be
## preloaded on entry.
func all_rival_species() -> Array[StringName]:
	var out: Array[StringName] = possible_species.duplicate()
	for group in special_compositions + fixed_groups:
		for member in group.members:
			if member != null and not out.has(member.species_id):
				out.append(member.species_id)
	return out


## What leaving by `tile` unlocks, `entrance` being the dungeon's entry tile: nothing there, a side
## exit's own list on a side exit, and the main exit's anywhere else.
func unlocked_by_exit(tile: Vector3i, entrance: Vector3i) -> Array[StringName]:
	if tile == entrance:
		return []
	for side in side_exits:
		if side != null and side.tile == tile:
			return side.unlocks
	return unlocks


## Translation key of the displayed name: DUNGEON_<ID>_NAME.
func name_key() -> String:
	return "DUNGEON_%s_NAME" % GameEnums.key_token(id)
