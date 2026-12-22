## A rival group whose composition level design decides, member by member.
##
## Two uses, both in [DungeonConfig]:
## - a SPECIAL composition, picked when a spawn does not draw its group at random. It appears on
##   one of the dungeon's spawn points, and [member tile] is ignored;
## - a FIXED group — a tutorial rival, a boss — which appears once, on [member tile], when the
##   dungeon is first entered.
class_name RivalGroupData
extends Resource

@export var members: Array[RivalMemberData] = []

## Where a fixed group appears. Ignored for a special composition.
@export var tile: Vector3i = Vector3i.ZERO

## Whether level design sets the starting mood of the group's members, instead of their species'
## default and what the dungeon and PSY make of it. An aggressive member keeps its own.
@export var imposes_mood := false
@export_range(-4, 4) var mood_listening: int = 0
@export_range(-4, 4) var mood_drive: int = 0

## Whether the group has an activity and a reaction of its own, instead of the dungeon's. The
## validator refuses a reaction its mood does not go with (`scripts/moods/reactions.gd`).
@export var sets_behaviour := false
@export var activity := GameEnums.RivalActivity.WANDERING
@export var reaction := GameEnums.RivalReaction.PURSUIT

## For a patrol: the tiles it walks between, in order, by the shortest way. A series of paths is a
## longer list. It starts over at the end, or walks back when [member patrol_loops] is off.
@export var patrol: Array[Vector3i] = []
@export var patrol_loops := true

## How far from its starting tile the area of a sedentary or guarding group goes. 0 means
## [member BalanceData.rival_area_radius].
@export var area_radius: int = 0
