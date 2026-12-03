## Headless check that the encyclopaedia stays shut until the duo holds it: no screen on the I
## key, and no entry for it in the map's action menu, the pause menu or the encounter's corner.
##
## Run with: Godot --headless --path . res://scenes/dev/encyclopaedia_lock_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_map()
	await _check_pause_menu()
	_finish()


func _set_owned(owned: bool) -> void:
	GameSession.key_items.clear()
	if owned:
		GameSession.give_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA)


## The action menu's entry ids, as the HUD rebuilds them while the player is at rest.
func _action_ids(hud) -> Array:
	var ids: Array = []
	for action in hud._action_menu._actions:
		ids.append(action.id)
	return ids


func _check_map() -> void:
	print("[on the map: neither the key nor the action menu opens it before it is given]")
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	await get_tree().process_frame
	var hud = scene.get_node("HudExploration")

	_set_owned(false)
	for i in 3:
		await get_tree().process_frame
	_check(
		not GameSession.has_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA),
		"a duo without it does not own it"
	)
	_check(TransitionManager.open_encyclopaedia() == null, "the I key opens nothing")
	_check(not _action_ids(hud).has(&"encyclopaedia"), "the action menu lists no entry")

	_set_owned(true)
	for i in 3:
		await get_tree().process_frame
	_check(_action_ids(hud).has(&"encyclopaedia"), "once given, the action menu lists it")
	var screen := TransitionManager.open_encyclopaedia()
	_check(screen != null, "and it opens")
	TransitionManager.close_encyclopaedia()
	await get_tree().process_frame

	get_tree().current_scene = null
	scene.queue_free()
	await get_tree().process_frame


func _check_pause_menu() -> void:
	print("[the pause menu and the encounter's corner list it only once it is held]")
	for owned in [false, true]:
		_set_owned(owned)
		for in_encounter in [false, true]:
			var menu = PauseMenu.new()
			menu.in_encounter = in_encounter
			add_child(menu)
			await get_tree().process_frame
			_check(
				menu.buttons.has(&"encyclopaedia") == owned,
				(
					"%s pause, %s: %s"
					% [
						"encounter" if in_encounter else "map",
						"held" if owned else "not held",
						"listed" if owned else "not listed"
					]
				)
			)
			menu.queue_free()
	_set_owned(true)
