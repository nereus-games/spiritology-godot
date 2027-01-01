## Scene changes and fades (autoload `TransitionManager`).
##
## Architecturally the point to know: an encounter is NOT a scene change. It loads as an
## additive OVERLAY on top of exploration, which stays loaded and paused behind it — see
## [method open_encounter].
extends CanvasLayer

const DevKeys := preload("res://scripts/ui/dev_keys.gd")

const FADE_TIME := 0.35

## DEV: `godot --path . -- --no-mouse-capture` keeps the cursor free wherever the game would
## capture it, so that a window can be driven by automation tools, whose clicks and cursor moves
## would otherwise swing the camera. Mouse look acts only on a captured cursor, so it is off:
## turn with the keys. A debug build only, like F1 to F4.
const NO_CAPTURE_ARG := "--no-mouse-capture"

## Whether [constant NO_CAPTURE_ARG] was given (and the dev tools are enabled). A check may set it.
var mouse_capture_disabled := false

var _fade: ColorRect


func _ready() -> void:
	mouse_capture_disabled = (DevKeys.enabled() and NO_CAPTURE_ARG in OS.get_cmdline_user_args())
	# Built in code when the scene does not provide one.
	_fade = get_node_or_null("Fade")
	if _fade == null:
		_fade = ColorRect.new()
		_fade.color = Color.BLACK
		_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_fade)
	_fade.modulate.a = 0.0


## Whether a scene change is under way. Nothing opens over the scene being left: a pause menu or
## an encyclopaedia added then would outlive it, over whatever comes next.
var changing_scene := false


## Fade to black, swap the main scene, fade back in.
func change_scene(scene_path: String) -> void:
	changing_scene = true
	await fade_out()
	close_pause()
	close_screen()
	lift_flood(0.0)
	get_tree().change_scene_to_file(scene_path)
	await fade_in()
	changing_scene = false


func fade_out() -> Signal:
	var tween := create_tween()
	tween.tween_property(_fade, "modulate:a", 1.0, FADE_TIME)
	return tween.finished


func fade_in() -> Signal:
	var tween := create_tween()
	tween.tween_property(_fade, "modulate:a", 0.0, FADE_TIME)
	return tween.finished


## Above the map's HUD and the encounter, below the pause menu and the full screens.
const FLOOD_LAYER := 30

## The black a rival floods the screen with as it reaches the duo ([method flood]), or null.
var _flood: CanvasLayer


## Covers the map and its HUD with black, `amount` of the way (1 is opaque). It stays until
## [method lift_flood]: the encounter opens beneath it.
func flood(amount: float) -> void:
	if _flood == null:
		_flood = CanvasLayer.new()
		_flood.layer = FLOOD_LAYER
		var black := ColorRect.new()
		black.color = Color.BLACK
		black.set_anchors_preset(Control.PRESET_FULL_RECT)
		black.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_flood.add_child(black)
		add_child(_flood)
	_flood.get_child(0).modulate.a = clampf(amount, 0.0, 1.0)


## How much of the screen's light the flood takes: 0 when there is none.
func flood_amount() -> float:
	return _flood.get_child(0).modulate.a if _flood != null else 0.0


## Lets the black go, in `time` seconds, over whatever has opened beneath it.
func lift_flood(time := FADE_TIME) -> void:
	if _flood == null:
		return
	var lifted := _flood
	_flood = null
	var tween := create_tween()
	tween.tween_property(lifted.get_child(0), "modulate:a", 0.0, time)
	tween.tween_callback(lifted.queue_free)


const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
## DEV: the test-scenario picker, reached from the title screen in a debug build, and where a test
## scenario, which is on no world map, leads back. Every way to it starts from here.
const SCENARIO_PICKER := "res://scenes/dev/scenario_select.tscn"

## `rivals` is [method EncounterManager.rival_report], parallel to the `rival_ids` given to
## [method open_encounter].
signal encounter_finished(result: StringName, rivals: Array)

var _encounter: CanvasLayer
## The mouse mode the map had when the encounter opened, given back when it closes.
var _mouse_mode_before_encounter := Input.MOUSE_MODE_CAPTURED
## The mouse mode this manager last asked for. A headless run ignores [member Input.mouse_mode],
## so this is what a check can read.
var requested_mouse_mode := Input.MOUSE_MODE_CAPTURED

## Exploration CanvasLayers hidden for the duration of an encounter, to restore after.
var _hidden_hud: Array[CanvasLayer] = []


## Opens an encounter as an additive overlay, without unloading exploration: the
## exploration scene is paused (process_mode = DISABLED) and stays visible behind the 2D UI.
##
## `rival_states` runs parallel to `rival_ids` and carries each rival's state on the map,
## as `{"den": int, "max_den": int, "eth": int, "max_eth": int}`. The maximums are LEVEL
## DESIGN settings, tuned per dungeon; the current values carry over what happened before —
## a fall, an earlier encounter.
## A missing or empty entry means the rival starts on its own defaults.
##
## `map_reveal` is the narrow handle on the dungeon the encounter was entered from: a Callable
## that reveals one hidden thing on the map and returns whether it did. Trick to Reveal is its
## only caller. Left invalid, nothing can be revealed.
##
## `talker_chance_bonus` is what that dungeon adds to its rivals' Talker chance
## ([member DungeonConfig.talker_chance_bonus]).
func open_encounter(
	player_ids: Array,
	rival_ids: Array,
	completed: Dictionary = {},
	rival_states: Array = [],
	map_reveal: Callable = Callable(),
	talker_chance_bonus := 0.0
) -> void:
	if _encounter != null:
		return  # one is already open
	var exploration := get_tree().current_scene
	if exploration:
		exploration.process_mode = Node.PROCESS_MODE_DISABLED
		_hide_scene_hud(exploration)

	# The map captures the mouse for free look; the encounter is a menu with a scrollable log.
	_mouse_mode_before_encounter = requested_mouse_mode
	request_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_encounter = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(_encounter)
	_encounter.finished.connect(_on_encounter_finished.bind(exploration))
	_encounter.map_reveal = map_reveal
	_encounter.talker_chance_bonus = talker_chance_bonus
	_encounter.begin(player_ids, rival_ids, completed, rival_states)


func _on_encounter_finished(result: StringName, rivals: Array, exploration: Node) -> void:
	if is_instance_valid(_encounter):
		_encounter.queue_free()
	_encounter = null
	request_mouse_mode(_mouse_mode_before_encounter)
	if is_instance_valid(exploration):
		exploration.process_mode = Node.PROCESS_MODE_INHERIT
		_restore_scene_hud()
	encounter_finished.emit(result, rivals)


## The one way anything sets the mouse mode. Whatever opens over a screen saves
## [member requested_mouse_mode] to give it back, which works only if every screen asks here
## rather than writing [member Input.mouse_mode] itself.
func request_mouse_mode(mode: Input.MouseMode) -> void:
	requested_mouse_mode = mode
	Input.mouse_mode = effective_mouse_mode(mode, mouse_capture_disabled)


## The mode actually applied for a requested one: a capture stays a free cursor when capture is
## disabled ([constant NO_CAPTURE_ARG]). [member requested_mouse_mode] keeps what was asked, so
## the screens that give a mode back give back the right one.
static func effective_mouse_mode(mode: Input.MouseMode, capture_disabled: bool) -> Input.MouseMode:
	if capture_disabled and mode == Input.MOUSE_MODE_CAPTURED:
		return Input.MOUSE_MODE_VISIBLE
	return mode


## DEV: drops the open encounter without finishing it and goes to `scene_path`, taking the
## exploration behind it away too. Nothing is reported: there is no map left to report to.
## The encounter's debug view uses it to get back to the scenario picker.
func abandon_encounter(scene_path: String) -> void:
	close_screen()
	if is_instance_valid(_encounter):
		_encounter.queue_free()
	_encounter = null
	_hidden_hud.clear()
	change_scene(scene_path)


const ENCYCLOPAEDIA_SCENE := "res://scenes/ui/encyclopaedia.tscn"
## Above the map's HUD and the encounter overlay: the encyclopaedia and the other full screens.
const ENCYCLOPAEDIA_LAYER := 50

const ObjectsScreen := preload("res://scripts/ui/objects_screen.gd")
const SettingsScreen := preload("res://scripts/ui/settings_screen.gd")
const TeamScreen := preload("res://scripts/ui/team_screen.gd")
const DungeonMapScreen := preload("res://scripts/ui/dungeon_map_screen.gd")

## The layer of the full screen open over the game — the encyclopaedia, objects, settings, team or
## map — or null. One at a time.
var _screen_layer: CanvasLayer
## What the open screen paused, each with the process mode to give back.
var _paused_beneath: Dictionary = {}
var _mouse_mode_before_screen := Input.MOUSE_MODE_CAPTURED
## What held the keyboard focus beneath — an encounter's action — given back on closing.
var _focus_before_screen: Control
## The pause entry the open screen was chosen from, to go back to it on closing; empty otherwise.
var _back_to_pause := &""


## The encyclopaedia can be opened from anywhere, on its own key; the team and the map while
## exploring, on theirs; the pause menu, over the map or an encounter, on its own.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("open_encyclopaedia") and open_encyclopaedia() != null:
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("open_map") and open_map() != null:
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("open_team") and open_team() != null:
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("pause") and toggle_pause():
		get_viewport().set_input_as_handled()


## Opens the encyclopaedia over whatever is on screen, which is paused until it is closed: the
## map, an encounter. Returns the screen, or null when there is nothing to do because it is
## already open, or is the scene itself, or the pause menu is open, or the duo does not hold it
## yet ([constant GameSession.KEY_ITEM_ENCYCLOPAEDIA]). The screen refuses a poisoned player
## above PSY 40.
func open_encyclopaedia() -> Control:
	if not GameSession.has_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA):
		return null
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == ENCYCLOPAEDIA_SCENE:
		return null
	if not _can_open_screen() or _balancing_forbids_views():
		return null
	return open_screen(load(ENCYCLOPAEDIA_SCENE).instantiate())


func close_encyclopaedia() -> void:
	close_screen()


## The Objects screen, while exploring only: an encounter has its own Objects action.
func open_objects() -> Control:
	return open_screen(ObjectsScreen.new()) if _may_view_map_screens() else null


## The Settings screen, over anything: the title screen, the map, an encounter.
func open_settings() -> Control:
	return open_screen(SettingsScreen.new()) if get_tree().current_scene != null else null


## The team view, while exploring.
func open_team() -> Control:
	return open_screen(TeamScreen.new()) if _may_view_map_screens() else null


## The full-screen dungeon map, while exploring.
func open_map() -> Control:
	return open_screen(DungeonMapScreen.new()) if _may_view_map_screens() else null


## Whether the duo is on the map, with no encounter over it.
func _exploring() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.has_node("DungeonManager") and _encounter == null


## Whether the screens of the map (objects, team, dungeon map) may open.
func _may_view_map_screens() -> bool:
	return _exploring() and not _balancing_forbids_views()


## What the player is told while keeping their balance on a narrow bridge, as a translation key,
## or "" ([method PlayerController.balancing_notice]).
func _balancing_notice() -> String:
	var player := get_tree().current_scene.get_node_or_null("Player") if _exploring() else null
	return player.balancing_notice() if player != null else ""


## Someone keeping their balance looks at nothing else: true on a narrow bridge, where the HUD
## banner says why. The pause and its settings stay: they are the person's, not the character's.
func _balancing_forbids_views() -> bool:
	var notice := _balancing_notice()
	if notice == "":
		return false
	if _can_open_screen():
		get_tree().current_scene.get_node("DungeonManager").post_message(tr(notice))
	return true


## Nothing opens during a scene change, over another screen or over the pause menu, whose own
## entries are the way: they close the pause first.
func _can_open_screen() -> bool:
	return _screen_layer == null and not changing_scene and _pause == null


## Opens `screen` full screen over whatever is on screen, which is paused until it closes; the
## screen says so with a `closed` signal. Returns the screen, or null (and frees it) when nothing
## may open now ([method _can_open_screen]).
func open_screen(screen: Control) -> Control:
	if not _can_open_screen():
		screen.free()
		return null
	var scene := get_tree().current_scene
	_mouse_mode_before_screen = requested_mouse_mode
	_focus_before_screen = get_viewport().gui_get_focus_owner()
	_paused_beneath.clear()
	for node in [scene, _encounter]:
		if node != null:
			_paused_beneath[node] = node.process_mode
			node.process_mode = Node.PROCESS_MODE_DISABLED
	_screen_layer = CanvasLayer.new()
	_screen_layer.layer = ENCYCLOPAEDIA_LAYER
	get_tree().root.add_child(_screen_layer)
	screen.closed.connect(_on_screen_closed)
	_screen_layer.add_child(screen)
	request_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	return screen


## The screen says it is done. One opened from a pause entry goes back to the pause, the cursor
## on that entry; any other goes back to what was beneath.
func _on_screen_closed() -> void:
	var entry := _back_to_pause
	close_screen()
	if entry != &"":
		var menu := open_pause()
		if menu != null and menu.buttons.has(entry):
			menu.buttons[entry].grab_focus.call_deferred()


## Is a full screen (the encyclopaedia or another) open over the game?
func is_screen_open() -> bool:
	return _screen_layer != null


func close_screen() -> void:
	_back_to_pause = &""
	if _screen_layer == null:
		return
	_screen_layer.queue_free()
	_screen_layer = null
	for node in _paused_beneath:
		if is_instance_valid(node):
			node.process_mode = _paused_beneath[node]
	_paused_beneath.clear()
	request_mouse_mode(_mouse_mode_before_screen)
	if is_instance_valid(_focus_before_screen) and _focus_before_screen.is_visible_in_tree():
		_focus_before_screen.grab_focus()
	_focus_before_screen = null


## Hides the exploration scene's CanvasLayers for the duration of an encounter.
##
## Exploration stays loaded and visible behind the overlay, but its HUD must not be: a
## CanvasLayer is not affected by pausing the scene, so the HUD would sit on top of the
## encounter UI, which shows none. Only the layers that were actually visible are
## remembered, so that returning does not switch on a HUD that was already hidden.
func _hide_scene_hud(scene: Node) -> void:
	_hidden_hud.clear()
	for node in scene.find_children("*", "CanvasLayer", true, false):
		var layer := node as CanvasLayer
		if layer.visible:
			layer.visible = false
			_hidden_hud.append(layer)


func _restore_scene_hud() -> void:
	for layer in _hidden_hud:
		if is_instance_valid(layer):
			layer.visible = true
	_hidden_hud.clear()


# --------------------------------------------------------------------------
# The pause menu
# --------------------------------------------------------------------------

const TITLE_SCENE := "res://scenes/ui/title_screen.tscn"
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")
## Above the map's HUD and the encounter overlay, below the encyclopaedia.
const PAUSE_LAYER := 40

var _pause: CanvasLayer
var _pause_paused: Dictionary = {}
var _mouse_mode_before_pause := Input.MOUSE_MODE_CAPTURED
## What held the keyboard focus beneath — an encounter's action — given back on closing.
var _focus_before_pause: Control


## Opens the pause menu, or closes it when it is open. "Unpause is the same button as pause"
## (design doc, "User Interface"). Only the map and an encounter pause. True when it did something.
func toggle_pause() -> bool:
	if _pause != null:
		close_pause()
		return true
	return open_pause() != null


func is_paused() -> bool:
	return _pause != null


## The pause menu over the map, or over the encounter when one is open: what is beneath stops
## until it closes. Null where there is nothing to pause, or a full screen is open.
func open_pause() -> Control:
	var scene := get_tree().current_scene
	if _pause != null or _screen_layer != null or scene == null or changing_scene:
		return null
	if _encounter == null and not scene.has_node("DungeonManager"):
		return null
	_mouse_mode_before_pause = requested_mouse_mode
	_focus_before_pause = get_viewport().gui_get_focus_owner()
	_pause_paused.clear()
	for node in [scene, _encounter]:
		if node != null:
			_pause_paused[node] = node.process_mode
			node.process_mode = Node.PROCESS_MODE_DISABLED
	var menu: Control = PauseMenu.new()
	menu.in_encounter = _encounter != null
	menu.notice = _balancing_notice()
	_pause = CanvasLayer.new()
	_pause.layer = PAUSE_LAYER
	get_tree().root.add_child(_pause)
	_pause.add_child(menu)
	menu.resumed.connect(close_pause)
	menu.encyclopaedia_chosen.connect(
		func() -> void:
			close_pause()
			open_encyclopaedia()
	)
	menu.screen_chosen.connect(_open_from_pause)
	menu.leave_chosen.connect(leave_the_gloom)
	request_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	return menu


## A pause entry that leads to a screen: the pause closes, the screen opens in its place, and
## closing the screen comes back to the pause ([method _on_screen_closed]).
func _open_from_pause(id: StringName) -> void:
	close_pause()
	var screen: Control = null
	match id:
		&"objects":
			screen = open_objects()
		&"settings":
			screen = open_settings()
		&"team":
			screen = open_team()
		&"map":
			screen = open_map()
	if screen != null:
		_back_to_pause = id


func close_pause() -> void:
	if _pause == null:
		return
	_pause.queue_free()
	_pause = null
	for node in _pause_paused:
		if is_instance_valid(node):
			node.process_mode = _pause_paused[node]
	_pause_paused.clear()
	request_mouse_mode(_mouse_mode_before_pause)
	if is_instance_valid(_focus_before_pause) and _focus_before_pause.is_visible_in_tree():
		_focus_before_pause.grab_focus()
	_focus_before_pause = null


## "Leave The Gloom": back to the title screen, from the map or an encounter. The game was saved
## when the duo last left a dungeon; what happened since, in this visit, is not kept.
func leave_the_gloom() -> void:
	_pause_paused.clear()  # the scene goes, nothing to give back
	if _pause != null:
		_pause.queue_free()
		_pause = null
	GameSession.current_dungeon = &""
	# The playthrough in memory is the abandoned one: nothing may resume it, only the save.
	GameSession.world_run = false
	if _encounter != null:
		abandon_encounter(TITLE_SCENE)
	else:
		change_scene(TITLE_SCENE)
