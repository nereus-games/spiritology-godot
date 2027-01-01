@tool
## Dungeon Blockout: a dungeon's blockout, in 3D, in the Godot editor.
##
## Opening a dungeon opens its level scene (`data/dungeons/<slug>/level.tscn`, made on first use)
## and shows the blockout built from its 2D maps underneath. What one adds under `Art` is saved and
## appears in the game; the blockout is not saved, and is built again whenever the maps change, by
## the 2D editor or otherwise. See docs/dungeon-tooling.md.
extends EditorPlugin

const Dock := preload("res://addons/dungeon_blockout/dock.gd")
const View := preload("res://addons/dungeon_blockout/blockout_view.gd")
const Process := preload("res://addons/dungeon_blockout/blockout_process.gd")
const CameraFocus := preload("res://addons/dungeon_blockout/camera_focus.gd")
const Texts := preload("res://addons/dungeon_blockout/texts.gd")
const Level := preload("res://scripts/dungeon/dungeon_level.gd")

const MAP_EDITOR := "res://scenes/dev/dungeon_editor.tscn"
const PLAY := "res://scenes/dev/dungeon_play.tscn"
const DUNGEONS := "res://data/dungeons/"
## Seconds between two looks at the map files and at the process building the blockout.
const WATCH_EVERY := 0.5
## How far the camera stands from a tile the validator points at, in metres.
const ISSUE_DISTANCE := 9.0

var _view := View.new()
var _process := Process.new()
var _panel: Dock
var _dock: EditorDock
var _level: Node3D
## The files the blockout on screen was built from; see [method Process.fingerprint].
var _built_from := ""
var _building_from := ""
var _building_for: Node3D
var _stale := false
## Whether the camera is still to be brought to the level just opened.
var _to_frame := false


func _enter_tree() -> void:
	_panel = Dock.new(_view)
	_panel.open_requested.connect(open_dungeon)
	_panel.map_requested.connect(_launch.bind(MAP_EDITOR))
	_panel.play_requested.connect(_on_play_requested)
	_panel.rebuild_requested.connect(func(): _stale = true)
	_panel.view_changed.connect(_view.refresh)
	_panel.picking_toggled.connect(_on_picking_toggled)
	_panel.hide_requested.connect(_on_hide_requested)
	_panel.copy_requested.connect(_on_copy_requested)
	_panel.restore_requested.connect(_on_restore_requested)
	_panel.issue_pressed.connect(_on_issue_pressed)
	_panel.dungeon_list.button_down.connect(_list_dungeons)  # one may have been made meanwhile
	_dock = EditorDock.new()
	_dock.title = Texts.t("UI_DEV_3D_TITLE")
	_dock.layout_key = "dungeon_blockout"
	_dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	_dock.add_child(_panel)
	add_dock(_dock)
	_list_dungeons()
	_panel.say("UI_DEV_3D_HELLO")
	scene_changed.connect(_on_scene_changed)
	set_input_event_forwarding_always_enabled()
	var watch := Timer.new()
	watch.wait_time = WATCH_EVERY
	watch.autostart = true
	watch.timeout.connect(_watch)
	add_child(watch)
	_on_scene_changed.call_deferred(EditorInterface.get_edited_scene_root())


func _exit_tree() -> void:
	_leave_level()
	remove_dock(_dock)
	_dock.queue_free()


## Opens the level scene of `slug`, which it makes first when there is none.
func open_dungeon(slug: StringName) -> void:
	if slug == &"":
		return
	var path := Level.path_of(slug)
	if not ResourceLoader.exists(path):
		var error := ResourceSaver.save(Level.create(slug), path)
		if error != OK:
			_panel.say("UI_DEV_3D_CANNOT_WRITE", [path])
			return
		EditorInterface.get_resource_filesystem().update_file(path)
	EditorInterface.open_scene_from_path(path)
	EditorInterface.set_main_screen_editor("3D")


## The dungeons with map files.
func _list_dungeons() -> void:
	var slugs: Array = []
	for folder in DirAccess.get_directories_at(DUNGEONS):
		for file in DirAccess.get_files_at(DUNGEONS + folder):
			if file.ends_with(".map"):
				slugs.append(StringName(folder))
				break
	_panel.list_dungeons(slugs)


# --------------------------------------------------------------------------
# The level being edited, and its blockout
# --------------------------------------------------------------------------


func _on_scene_changed(root: Node) -> void:
	_list_dungeons()
	if root != null and root == _level:
		return
	_leave_level()
	if root == null or root.get_script() != Level:
		return
	_level = root
	_level.settings_changed.connect(_view.refresh)
	_panel.select(_level.slug)
	_stale = true
	_to_frame = true


func _leave_level() -> void:
	if is_instance_valid(_level) and _level.settings_changed.is_connected(_view.refresh):
		_level.settings_changed.disconnect(_view.refresh)
	_level = null
	_view.clear()
	_panel.update_level()


## Builds the blockout again when it was asked for or when the maps have changed, one process at a
## time, and shows the result once it is there.
func _watch() -> void:
	if _process.has_ended():
		_show_result(_process.take_result())
	if not is_instance_valid(_level) or _process.is_running():
		return
	var now := Process.fingerprint(_level.slug)
	if not _stale and now == _built_from:
		return
	_stale = false
	_built_from = now
	_building_for = _level
	if _process.start(_level.slug, Texts.locale()):
		_panel.say("UI_DEV_3D_BUILDING")
	else:
		_panel.say("UI_DEV_3D_NO_PROCESS")


func _show_result(blockout: Node3D) -> void:
	if not is_instance_valid(_level) or _building_for != _level:
		if blockout != null:
			blockout.free()
		_stale = true  # another level was opened meanwhile
		return
	if blockout == null:
		_panel.say("UI_DEV_3D_FAILED", [Process.log_of(_level.slug)])
		push_warning(FileAccess.get_file_as_string(Process.log_of(_level.slug)))
		return
	_view.show_blockout(_level, blockout)
	_panel.update_level()
	_panel.say("UI_DEV_3D_READY")
	# The editor remembers where the camera was; a dungeon never opened before is out of its sight.
	if _to_frame and not CameraFocus.sees(_level, _view.bounds()):
		CameraFocus.go_to(_level, _view.bounds().get_center(), _view.bounds().size.length() * 0.7)
	_to_frame = false


# --------------------------------------------------------------------------
# The tools on blocks
# --------------------------------------------------------------------------


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if not _view.is_shown() or not _panel.pick_button.button_pressed:
		return AFTER_GUI_INPUT_PASS
	var click := event as InputEventMouseButton
	if click == null or click.button_index != MOUSE_BUTTON_LEFT or click.alt_pressed:
		return AFTER_GUI_INPUT_PASS
	if click.pressed:
		var key := _view.pick(
			camera.project_ray_origin(click.position),
			camera.project_ray_normal(click.position),
			click.shift_pressed
		)
		_panel.update_picked(key)
	return AFTER_GUI_INPUT_STOP


func _on_picking_toggled(on: bool) -> void:
	if not on:
		_view.picked = []
		_view.refresh()
	_panel.update_picked("")


func _on_hide_requested() -> void:
	var undo := get_undo_redo()
	undo.create_action(Texts.t("UI_DEV_3D_HIDE"), UndoRedo.MERGE_DISABLE, _level)
	_change_replaced(undo, _with_picked())
	undo.commit_action()
	_forget_picked()


## The picked pieces become models of the level, editable like any other.
func _on_copy_requested() -> void:
	var into: Node3D = _level.art()
	if into == null:
		_panel.say("UI_DEV_3D_NO_ART")
		return
	var undo := get_undo_redo()
	undo.create_action(Texts.t("UI_DEV_3D_COPY"), UndoRedo.MERGE_DISABLE, _level)
	var copies: Array[Node3D] = []
	for key in _view.picked:
		var copy := _view.copy_of(key)
		copies.append(copy)
		undo.add_do_method(into, "add_child", copy, true)
		undo.add_do_property(copy, "owner", _level)
		for part in copy.get_children():
			undo.add_do_property(part, "owner", _level)
		undo.add_do_reference(copy)
		undo.add_undo_method(into, "remove_child", copy)
	_change_replaced(undo, _with_picked())
	undo.commit_action()
	_forget_picked()
	_panel.pick_button.button_pressed = false
	var selection := EditorInterface.get_selection()
	selection.clear()
	for copy in copies:
		selection.add_node(copy)


func _on_restore_requested() -> void:
	var kept := PackedStringArray()
	for key in _level.replaced:
		if not _view.picked.has(key):
			kept.append(key)
	var undo := get_undo_redo()
	undo.create_action(Texts.t("UI_DEV_3D_RESTORE"), UndoRedo.MERGE_DISABLE, _level)
	_change_replaced(undo, kept)
	undo.commit_action()
	_forget_picked()


func _change_replaced(undo: EditorUndoRedoManager, to: PackedStringArray) -> void:
	undo.add_do_property(_level, "replaced", to)
	undo.add_undo_property(_level, "replaced", _level.replaced)


func _with_picked() -> PackedStringArray:
	var out: PackedStringArray = _level.replaced.duplicate()
	for key in _view.picked:
		if not out.has(key):
			out.append(key)
	return out


func _forget_picked() -> void:
	_view.picked = []
	_view.refresh()
	_panel.update_picked("")


# --------------------------------------------------------------------------
# Going elsewhere
# --------------------------------------------------------------------------


func _on_play_requested(slug: StringName) -> void:
	EditorInterface.save_all_scenes()
	_launch(slug, PLAY)


func _launch(slug: StringName, scene: String) -> void:
	if slug != &"" and Process.launch(scene, [String(slug)]) <= 0:
		_panel.say("UI_DEV_3D_NO_PROCESS")


func _on_issue_pressed(tile) -> void:
	if tile == null or not _view.is_shown():
		return
	_view.point_at(tile)
	_panel.update_level.call_deferred()  # its storey may have been hidden
	CameraFocus.go_to(_level, Vector3(tile), ISSUE_DISTANCE)
