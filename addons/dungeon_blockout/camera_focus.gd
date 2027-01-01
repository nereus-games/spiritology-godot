@tool
## Moves the editor's 3D camera to a point of the level. The editor has no call for it, and puts its
## camera back if one moves it, so this uses what a person would: the Focus Selection entry of the
## view menu, on a node put there for the occasion, and the mouse wheel. Does nothing, silently, in
## a future Godot where either is no longer found.
extends RefCounted

const FOCUS := "spatial_editor/focus_selection"
## What one turn of the wheel multiplies the distance by, and turns enough to come as close as the
## editor allows, which is four times the camera's near plane.
const WHEEL_STEP := 1.08
const ALL_THE_WAY := 250
const CLOSEST_NEARS := 4.0


## Centres the view on `at`, a point of `level`, and stands `distance` metres from it.
static func go_to(level: Node3D, at: Vector3, distance: float) -> void:
	var port := _viewport_control()
	if port == null:
		return
	var selection := EditorInterface.get_selection()
	var kept := selection.get_selected_nodes()
	var spot := Node3D.new()
	level.add_child(spot, false, Node.INTERNAL_MODE_BACK)
	spot.position = at
	selection.clear()
	selection.add_node(spot)
	_press_focus()
	selection.clear()
	for node in kept:
		selection.add_node(node)
	level.remove_child(spot)
	spot.queue_free()
	# The distance cannot be read or set: come right up to the point, then count the turns back.
	for i in ALL_THE_WAY:
		_turn_wheel(port, MOUSE_BUTTON_WHEEL_UP)
	var closest := _camera().near * CLOSEST_NEARS
	for i in roundi(log(distance / closest) / log(WHEEL_STEP)):
		_turn_wheel(port, MOUSE_BUTTON_WHEEL_DOWN)


## Whether `box`, in the space of `level`, fills a fair part of the view already.
static func sees(level: Node3D, box: AABB) -> bool:
	var at := level.to_global(box.get_center())
	return (
		_camera().is_position_in_frustum(at)
		and _camera().global_position.distance_to(at) < box.size.length() * 2.0
	)


static func _camera() -> Camera3D:
	return EditorInterface.get_editor_viewport_3d(0).get_camera_3d()


static func _viewport_control() -> Control:
	var node: Node = EditorInterface.get_editor_viewport_3d(0)
	while node != null and node.get_class() != "Node3DEditorViewport":
		node = node.get_parent()
	return node as Control


static func _press_focus() -> void:
	var shortcut := EditorInterface.get_editor_settings().get_shortcut(FOCUS)
	var port := _viewport_control()
	for menu in port.find_children("*", "PopupMenu", true, false):
		for i in menu.item_count:
			if shortcut != null and menu.get_item_shortcut(i) == shortcut:
				menu.id_pressed.emit(menu.get_item_id(i))
				return


## The surface that hears the mouse is the last plain Control laid over the picture.
static func _turn_wheel(port: Control, way: MouseButton) -> void:
	for child in port.get_children():
		if child.get_class() == "Control" and child.focus_mode == Control.FOCUS_ALL:
			var event := InputEventMouseButton.new()
			event.button_index = way
			event.pressed = true
			event.factor = 1.0
			child.gui_input.emit(event)
			return
