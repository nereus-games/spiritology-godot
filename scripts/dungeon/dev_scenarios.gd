## The only way from the game to its test scenarios (`scripts/dev/scenario_catalog.gd`).
##
## The catalogue is loaded by path when it is asked for, never preloaded: nothing outside
## `scripts/dev/` and `scenes/dev/` needs those folders to load, so an export can leave them out.
## `dev_boundary_check` holds the rest of the project to it.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

const CATALOG := "res://scripts/dev/scenario_catalog.gd"


static func available() -> bool:
	return ResourceLoader.exists(CATALOG)


## Builds a scenario's dungeon for a visit from the world map, keeping the game's session. Returns
## the player's starting tile.
static func build(scenario: StringName, dm) -> Vector3i:
	return load(CATALOG).build(scenario, dm, true)


## Builds what the dev picker chose, a scenario or a real dungeon, in a session of its own.
## Returns the `start` tile and the `yaw` the player faces.
static func build_picked(dm) -> Dictionary:
	if not available():
		push_error("[DevScenarios] no dungeon to visit, and no test scenario in this build")
		return {"start": Vector3i.ZERO, "yaw": PI}
	return load(CATALOG).build_picked(dm)


## Puts the session in the state a test starts from. Nothing to do without the scenarios.
static func reset_session() -> void:
	if available():
		load(CATALOG).reset_session()
