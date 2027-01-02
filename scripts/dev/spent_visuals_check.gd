## Headless check on the cross-cutting "spent mechanism" rule: anything you can no longer
## interact with must stop presenting itself as ACTIVE — a greyed 3D marker (or a removed one,
## when the mechanism leaves nothing behind), `is_spent()` true (which is what the mini-map reads
## to dim the tile), and a return to the active state when it rearms between visits.
##
## Run with: Godot --headless --path . res://scenes/dev/spent_visuals_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Trap := preload("res://scripts/exploration/mechanisms/trap.gd")
const DungeonMechanism := preload("res://scripts/exploration/mechanisms/dungeon_mechanism.gd")


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_grounds()
	await _check_crystal()
	await _check_trap()
	await _check_decor()
	_finish()


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------


func _setup(scenario: StringName) -> Dictionary:
	ScenarioCatalog.selected_id = scenario
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	return {
		"scene": scene, "dm": scene.get_node("DungeonManager"), "player": scene.get_node("Player")
	}


func _teardown(ctx: Dictionary) -> void:
	ctx.scene.queue_free()
	await get_tree().process_frame


## The first mechanism on a tile exposing `prop`; each type has state of its own.
func _mech_at(dm, tile: Vector3i, prop: String) -> Node:
	for m in dm.mechanisms_at(tile):
		if prop in m:
			return m
	return null


func _is_greyed(m: Node) -> bool:
	var marker: MeshInstance3D = m._marker
	if marker == null or marker.material_override == null:
		return false
	return marker.material_override.albedo_color.is_equal_approx(DungeonMechanism.SPENT_COLOR)


func _is_active_looking(m: Node) -> bool:
	return m._marker != null and not _is_greyed(m)


# --------------------------------------------------------------------------
# Special grounds: dug crumbly ground (greyed, rearmed between visits) and recycled litter
# (marker REMOVED, since the tile has become ordinary floor)
# --------------------------------------------------------------------------


func _check_grounds() -> void:
	print("[crumbly ground dug · litter recycled]")
	var ctx := await _setup(&"grounds")
	var ground := _mech_at(ctx.dm, Vector3i(1, 0, 1), "info_chance")
	var litter := _mech_at(ctx.dm, Vector3i(1, 0, 3), "loot_max")
	_check(ground != null and litter != null, "crumbly ground and litter in place")
	_check(
		_is_active_looking(ground) and not ground.is_spent(),
		"before: the crumbly ground looks active"
	)
	ctx.player.teleport_to(Vector3i(1, 0, 1))
	ground.dig(ctx.player)
	_check(
		ground.is_spent(),
		'dug: is_spent(), so the map dims the tile — the doc\'s "an icon is shown"'
	)
	_check(_is_greyed(ground), "dug: marker greyed out")
	ground.reset_between_visits()
	_check(
		not ground.is_spent() and _is_active_looking(ground),
		"next visit: diggable again AND coloured again"
	)

	_check(_is_active_looking(litter) and not litter.is_spent(), "before: the litter looks active")
	litter.recycle(ctx.player)
	_check(litter.is_spent(), "recycled: is_spent()")
	_check(litter._marker == null, "recycled: marker REMOVED, the tile is ordinary floor")
	_check(not litter.blocks_walk(), "recycled: you walk over it, matching the visual")
	await _teardown(ctx)


# --------------------------------------------------------------------------
# Refresh crystal: greyed but NOT flattened, since it is still an obstacle
# --------------------------------------------------------------------------


func _check_crystal() -> void:
	print("[refresh crystal used]")
	var ctx := await _setup(&"chests")
	var crystal := _mech_at(ctx.dm, Vector3i(0, 0, 2), "_used")
	_check(crystal != null and _is_active_looking(crystal), "before: the crystal looks active")
	crystal.refresh()
	_check(crystal.is_spent(), "used: is_spent()")
	_check(_is_greyed(crystal), "used: marker greyed out")
	_check(
		is_equal_approx(crystal._marker.scale.y, 1.0),
		"used: NOT flattened, since it is still an impassable obstacle"
	)
	_check(crystal.blocks_walk(), "used: still blocks the passage")
	crystal.reset_between_visits()
	_check(not crystal.is_spent() and _is_active_looking(crystal), "next visit: crystal rearmed")
	await _teardown(ctx)


# --------------------------------------------------------------------------
# Trap: already conformant before this pass — this locks the behaviour in
# --------------------------------------------------------------------------


func _check_trap() -> void:
	print("[trap sprung]")
	var ctx := await _setup(&"traps")
	var trap := _mech_at(ctx.dm, Vector3i(1, 0, 2), "kind")
	_check(trap != null and not trap.is_spent(), "before: trap armed")
	trap.reactivates = true
	trap.on_enter(ctx.player)
	_check(trap.is_spent(), "sprung: is_spent()")
	_check(_is_greyed(trap), "sprung: marker greyed out")
	trap.reset_between_visits()
	_check(
		not trap.is_spent() and _is_active_looking(trap),
		"rearming version: armed again AND coloured again"
	)
	_check_trap_versions(ctx.dm)
	await _teardown(ctx)


## The doc: the two versions of a trap "can be visually differentiated by the player". The rearming
## one carries a ring, which shows, greys and hides with the trap itself.
func _check_trap_versions(dm) -> void:
	var once := _mech_at(dm, Vector3i(1, 0, 4), "kind")
	var rearming := _mech_at(dm, Vector3i(2, 0, 2), "kind")
	_check(once._marker.get_child_count() == 0, "a trap that works once: a bare plate")
	var ring: MeshInstance3D = rearming._ring
	_check(ring != null and ring.is_visible_in_tree(), "a rearming trap: a ring on its plate")
	_check(ring.mesh.get_class() != once._marker.mesh.get_class(), "...told by its shape")
	rearming.revealed = false
	_check(not ring.is_visible_in_tree(), "hidden, its ring is hidden too")
	rearming.revealed = true
	var armed: Color = ring.material_override.albedo_color
	rearming._active = false
	rearming._mark_spent()
	var spent: Color = ring.material_override.albedo_color
	_check(ring.is_visible_in_tree() and spent.s < 0.2, "spent, it keeps its ring, greyed")
	_check(not spent.is_equal_approx(armed), "...which is no longer the armed one")
	rearming.reset_between_visits()
	_check(
		rearming._ring != null and rearming._ring.material_override.albedo_color == armed,
		"rearmed, its ring is back as it was"
	)
	# Built hidden, as level design places them.
	var hidden := Trap.new()
	hidden.reactivates = true
	hidden.position = dm.tile_to_world(Vector3i(0, 0, 4))
	dm.add_child(hidden)
	_check(not hidden._ring.is_visible_in_tree(), "a rearming trap not yet found shows nothing")


# --------------------------------------------------------------------------
# Examinable decor: greyed, not flattened, since it is a wall element
# --------------------------------------------------------------------------


func _check_decor() -> void:
	print("[decor examined]")
	var ctx := await _setup(&"walls")
	var decor := _mech_at(ctx.dm, Vector3i(0, 0, 1), "decor_type")
	_check(decor != null and _is_active_looking(decor), "before: the decor looks active")
	decor.examine(ctx.player)
	_check(decor.is_spent(), "examined: is_spent()")
	_check(_is_greyed(decor), "examined: marker greyed out")
	_check(is_equal_approx(decor._marker.scale.y, 1.0), "examined: NOT flattened, a wall element")
	await _teardown(ctx)
