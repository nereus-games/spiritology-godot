## Examinable decor.
##
## From the design doc ("Walls + Decors"). 10-15% of encyclopaedia infos come not from encounters
## but from Examining dedicated pieces of decor, which hand out a random info about a
## spirimonster from a pool specific to the decor's TYPE. Examinable once per visit. (Litter and
## Crumbly Grounds have mechanisms of their own; this covers Gooey Marks, Posters and Scratch
## Marks.) Gooey Marks and Posters may also hold a costume, and at a high PSY score the interaction
## has a chance of spawning rivals nearby.
##
## Decor HANGS ON A WALL ([member wall_dir]): it sits on the floor tile in front of the wall, which
## stays walkable, is drawn on the wall's face, and is examined from that tile while facing the
## wall. Placing it ON the wall tile instead would stop the wall from being drawn — a tile that
## carries a mechanism draws itself — which is what Néd saw on the frozen lake. Without a wall
## ([member wall_dir] zero, as in the code-built scenarios), it stands on its tile and is examined
## from a neighbouring one, as before.
##
## No `class_name`: `extends` by path. References the GameSession autoload.
extends "res://scripts/exploration/mechanisms/dungeon_mechanism.gd"

const ExplorationAction := preload("res://scripts/exploration/exploration_action.gd")
const RivalSpawner := preload("res://scripts/exploration/rival_spawner.gd")

enum DecorType { GOOEY_MARKS, POSTERS, SCRATCH_MARKS }

## Spirimonster pools per decor type ("Walls + Decors").
##
## TODO: the design doc also lists "mazir" among the gooey marks, but that species has no
## page, and therefore no `data/species/mazir.tres`. It was drawn without ever giving anything.
## Put it back once the species exists.
const POOLS := {
	DecorType.GOOEY_MARKS:
	[
		&"kurkab",
		&"malcouli",
		&"senskor",
		&"spodra",
		&"sadakbia",
		&"kalilk",
		&"sopiark",
	],
	DecorType.POSTERS:
	[
		&"jezal",
		&"zuk",
		&"fopin",
		&"oleni",
		&"erzelak",
		&"ravbak",
		&"gelmi",
		&"niyat",
	],
	DecorType.SCRATCH_MARKS:
	[
		&"yadol",
		&"gaiaz",
		&"draka",
		&"kalilk",
		&"razel",
		&"erdouss",
		&"vernal",
	],
}

## The costume a decor type may hold ("Walls + Decors": 5 % each). Scratch marks hold none.
const COSTUMES := {
	DecorType.GOOEY_MARKS: &"malcouli_costume",
	DecorType.POSTERS: &"niyat_costume",
}

@export var decor_type: DecorType = DecorType.POSTERS
## The side of its tile the wall it hangs on lies on, a horizontal unit step; zero for a piece
## that stands on its tile.
@export var wall_dir := Vector3i.ZERO

var _examined := false


func has_been_examined() -> bool:
	return _examined


## Decor already examined: nothing more to get out of it this visit.
func is_spent() -> bool:
	return _examined


## Examine, from an adjacent tile, once per visit — for a piece standing on its tile.
func on_adjacent_actions(who: Node, _facing: Vector3i) -> Array:
	if _examined or wall_dir != Vector3i.ZERO:
		return []
	return [_examine_action(who)]


## Examine, from this very tile while facing the wall, once per visit — for a piece on a wall.
func on_facing_actions(who: Node, facing: Vector3i) -> Array:
	if _examined or wall_dir == Vector3i.ZERO or facing != wall_dir:
		return []
	return [_examine_action(who)]


func _examine_action(who: Node) -> ExplorationAction:
	return ExplorationAction.new(
		&"examine", "UI_ACTION_EXAMINE", Callable(self, "examine").bind(who)
	)


## Examine: hands out an encyclopaedia info about a spirimonster from this decor type's pool.
func examine(who: Node) -> void:
	if _examined:
		return
	_examined = true
	await _look_at_it(who)
	# Decor that has been read is greyed out but not flattened: it is a wall element, and
	# squashing it to the floor would make no sense.
	_grey_marker()
	var pool: Array = POOLS[decor_type]
	if not pool.is_empty():
		GameSession.award_ifp(pool[randi() % pool.size()], GameEnums.IfpAction.EXAMINE_DECOR)
	# One message for both: the banner shows only the last one posted.
	var lines := PackedStringArray()
	var found := _find_costume()
	if found != "":
		lines.append(found)
	if RivalSpawner.stir(_dungeon, who.tile if who != null and "tile" in who else tile):
		lines.append(tr("UI_DECOR_RIVALS"))
	if not lines.is_empty() and _dungeon != null:
		_dungeon.post_message(" ".join(lines))


## A costume this decor type may hold ([constant COSTUMES]), on a
## [member BalanceData.decor_costume_chance] roll: it goes to the inventory. Returns the line that
## says so, empty when there is none.
func _find_costume() -> String:
	var costume: StringName = COSTUMES.get(decor_type, &"")
	if costume == &"" or randf() >= BalanceData.current().decor_costume_chance:
		return ""
	GameSession.add_object(costume, 1)
	return tr("UI_DECOR_COSTUME") % tr(GameData.object(costume).name_key())


func _spawn_visual() -> void:
	if wall_dir == Vector3i.ZERO:
		_add_marker(Color(0.7, 0.3, 0.7), 0.65, 0.3)  # thin magenta decor: a poster or a mark
		return
	# A thin magenta panel flat against the wall's face, at eye height.
	var across := Vector3(absf(wall_dir.z), 0.0, absf(wall_dir.x))
	var depth := Vector3(absf(wall_dir.x), 0.0, absf(wall_dir.z))
	var half := _DungeonManager.TILE_SIZE * 0.5
	_add_marker_box(
		Color(0.7, 0.3, 0.7),
		across * 0.55 + depth * 0.03 + Vector3(0.0, 0.45, 0.0),
		Vector3(wall_dir) * (half - 0.02) + Vector3(0.0, 0.2, 0.0)
	)
