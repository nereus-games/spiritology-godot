## A secondary exit of a dungeon, as level design writes it: where, and what it unlocks.
##
## The design doc ("Exit + Reentry"): reaching the main exit unlocks the next dungeon on the main
## map, and some dungeons include secondary exits, which unlock "bonus" dungeons. The tile also has
## to be declared an exit of the layout. See [member DungeonConfig.side_exits].
class_name DungeonSideExit
extends Resource

## The exit tile.
@export var tile: Vector3i = Vector3i.ZERO

## The dungeons leaving by it unlocks.
@export var unlocks: Array[StringName] = []
