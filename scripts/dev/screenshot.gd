## Screenshot of an exploration scenario without going through the editor — a quick visual check
## on scale, walls and gateways from the command line.
##
## Run with:
##   Godot --path . res://scenes/dev/screenshot.tscn -- <scenario> <path.png> [view] [teammate]
## `scenario` is a test scenario, or `dungeon:<id>` for a dungeon built from its maps.
## `view` is optional:
##   - `top`        : an overhead camera instead of the first-person view;
##   - `x,y,z@yaw`  : first place the player on that tile, turned `yaw` degrees (0 faces -z),
##                    then capture their first-person view;
##   - `menu:<name>`: open a screen over the dungeon first — `pause`, `objects`, `settings`,
##                    `team` or `map` — and capture it. `objects` lends the duo a few objects.
## `teammate` is optional too: the species to give the duo, to see what its talent shows. Pass "" as
## the view to keep the first-person one.
## No --headless: a rendering context is needed, so a window opens briefly.
extends Node

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const StartingDuo := preload("res://scripts/exploration/starting_duo.gd")


func _ready() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var id: StringName = StringName(args[0]) if args.size() > 0 else &"gates"
	var out: String = args[1] if args.size() > 1 else "/tmp/shot.png"
	if String(id).begins_with("dungeon:"):
		ScenarioCatalog.selected_dungeon = StringName(String(id).trim_prefix("dungeon:"))
	else:
		ScenarioCatalog.selected_id = id
	if args.size() > 3:
		StartingDuo.teammate_species = StringName(args[3])
	await get_tree().process_frame  # let the root finish installing its children
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	for i in range(30):
		await get_tree().process_frame
	var pl = scene.get_node("Player")
	var view: String = args[2] if args.size() > 2 else ""
	if "@" in view:
		var parts := view.split("@")
		var xyz := parts[0].split(",")
		pl.teleport_to(Vector3i(int(xyz[0]), int(xyz[1]), int(xyz[2])))
		pl.set_start_yaw(deg_to_rad(float(parts[1])))
		await get_tree().process_frame
	var cam: Camera3D = pl.get_node("CameraRig/Camera3D")
	print(
		(
			"[shot] player %s tile=%s yaw=%.0f deg | camera %s looking at %s | current=%s fov=%.0f"
			% [
				pl.global_position,
				pl.tile,
				rad_to_deg(pl.rotation.y),
				cam.global_position,
				-cam.global_transform.basis.z,
				cam.current,
				cam.fov
			]
		)
	)
	if view.begins_with("menu:"):
		await _open_menu(view.trim_prefix("menu:"), scene)
	if view == "top":
		var top := Camera3D.new()
		scene.add_child(top)
		top.global_position = pl.global_position + Vector3(0.0, 8.0, 4.0)
		# Aim at the player rather than at the point straight below the camera: a vertical aim is
		# collinear with the up vector, and lets `look_at` pick an arbitrary rotation around Z.
		top.look_at(pl.global_position, Vector3.UP)
		top.current = true
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out)
	print("[shot] %s -> %s" % [id, out])
	get_tree().quit()


## Opens the screen `name` over the dungeon, through [TransitionManager] as the game does, and
## lets it settle.
func _open_menu(name: String, scene: Node) -> void:
	# The screens open over the dungeon only when it is the current scene, as it is in the game.
	get_tree().current_scene = scene
	match name:
		"pause":
			TransitionManager.open_pause()
		"objects":
			GameSession.add_object(&"rune_stone", 2)
			GameSession.add_object(&"tea_drop", 1)
			GameSession.add_object(&"notice", 1)
			TransitionManager.open_objects()
		"settings":
			TransitionManager.open_settings()
		"team":
			TransitionManager.open_team()
		"map":
			TransitionManager.open_map()
	for i in 10:
		await get_tree().process_frame
