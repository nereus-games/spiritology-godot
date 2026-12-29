## Which dungeons exist: the real ones, and those a test scenario runs under.
##
## Reads data only, so that the world map lists dungeons without the test scenarios' code, which
## a release export may leave out.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const MapParser := preload("res://scripts/dungeon/dungeon_map_parser.gd")
const DevScenarios := preload("res://scripts/dungeon/dev_scenarios.gd")

const SCENARIO_DIR := "res://data/scenarios/"

## The scenario records, in the selection screen's order. The directory is read alphabetically,
## so [member ScenarioData.order] is what sets the intended progression.
static var _scenarios: Array = []


static func scenarios() -> Array:
	if not _scenarios.is_empty():
		return _scenarios
	var dir := DirAccess.open(SCENARIO_DIR)
	if dir == null:
		push_error("[DungeonCatalog] directory not found: %s" % SCENARIO_DIR)
		return _scenarios
	for f in dir.get_files():
		if f.ends_with(".tres"):
			var res := load(SCENARIO_DIR + f) as ScenarioData
			if res != null:
				_scenarios.append(res)
	_scenarios.sort_custom(func(a, b): return a.order < b.order)
	return _scenarios


## The scenario that builds the dungeon `dungeon_id` of the world map, or an empty name.
static func scenario_for(dungeon_id: StringName) -> StringName:
	for s in scenarios():
		if s.dungeon != null and s.dungeon.id == dungeon_id and s.dungeon.on_world_map:
			return s.id
	return &""


## The REAL dungeons: every [DungeonConfig] that no test scenario runs under. `dev_rivals` belongs
## to the "rivals" scenario, so it is a test fixture and stays out; whatever is left in
## `data/dungeons/` is a dungeon proper. Sorted by id so the list does not depend on the order the
## directory was read in.
static func real_dungeons() -> Array:
	var owned := {}
	for scenario in scenarios():
		if scenario.dungeon != null:
			owned[scenario.dungeon.id] = true
	var out: Array = []
	for config in GameData.all_dungeons():
		if not owned.has(config.id):
			out.append(config)
	out.sort_custom(func(a, b) -> bool: return String(a.id) < String(b.id))
	return out


## The ids of every real dungeon, from either source: a [DungeonConfig] no scenario runs under, or
## a folder of maps in `data/dungeons/`. A dungeon can be one, the other, or both. Sorted.
static func real_dungeon_ids() -> Array:
	var ids := {}
	for config in real_dungeons():
		ids[config.id] = true
	for slug in MapParser.slugs():
		ids[slug] = true
	var out: Array = ids.keys()
	out.sort_custom(func(a, b): return String(a) < String(b))
	return out


## The dungeons the world map may show, locked ones included: those test scenarios run under
## first, in the scenarios' order and only where their code is there to build them, then the real
## ones, by id.
static func on_world_map() -> Array:
	var candidates: Array = []
	if DevScenarios.available():
		for scenario in scenarios():
			if scenario.dungeon != null:
				candidates.append(scenario.dungeon)
	candidates.append_array(real_dungeons())
	var out: Array = []
	for config in candidates:
		if config.on_world_map and not out.has(config):
			out.append(config)
	return out
