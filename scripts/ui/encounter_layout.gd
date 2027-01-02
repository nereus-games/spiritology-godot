## Where the encounter screen's parts go: around its LOG panel, so that the log never lies on the
## action bar or on a list of sub-choices, and upside down while Tumult troubles the screen.
##
## Docked (the debug view), the log takes a strip down the right edge: the turn order, the rivals
## and the bottom panel are centred in what is left. Opened by the player, it is a panel over the
## middle of the screen, which stops short of the bottom panel however tall that has grown.
##
## Troubled, each part is where another should be: the panel of choices at the top, growing down,
## the turn order and the corner's buttons at the bottom. The same mirror applies to the log.
##
## No `class_name`, see CLAUDE.md: preloaded.
extends RefCounted

## The edges of the player's log from the middle of the screen: the one on the side of the turn
## order, and the lowest the other goes when nothing pushes it back.
const OPEN_LOG_TOP := 240.0
const OPEN_LOG_BOTTOM := 200.0
## Room left between the player's log and the panel of choices.
const GAP := 8.0

## The height each part is laid out in, as [from, to] from the edge of the screen it is against.
const TIMELINE := [14.0, 150.0]
const CORNER := [16.0, 90.0]
const BOTTOM := [10.0, 220.0]
## The rivals' artwork, from the middle of the screen: a little above, away from the choices.
const RIVALS := [-190.0, 130.0]


## `root` is the encounter scene's Root. `reserved` is the width the docked log takes off the right
## edge, 0 when it is not docked; `docked` says which of the two logs is in use.
static func apply(root: Control, docked: bool, reserved: float, troubled := false) -> void:
	var bottom: Control = root.get_node("Bottom")
	_hang(root.get_node("Timeline"), TIMELINE, not troubled)
	_hang(root.get_node("Corner"), CORNER, not troubled)
	_hang(bottom, BOTTOM, troubled)
	_order_choices(bottom, troubled)
	var art: Control = root.get_node("Rivals")
	art.offset_top = -RIVALS[1] if troubled else RIVALS[0]
	art.offset_bottom = -RIVALS[0] if troubled else RIVALS[1]
	bottom.offset_right = -reserved
	for path in ["Timeline", "Rivals"]:
		var part: Control = root.get_node(path)
		var width := part.offset_right - part.offset_left
		part.offset_left = -(reserved + width) * 0.5
		part.offset_right = -(reserved - width) * 0.5
	if docked:
		return
	var log_panel: Control = root.get_node("LogPanel")
	if troubled:
		var room := bottom.position.y + bottom.size.y - root.size.y * 0.5 + GAP
		log_panel.offset_top = maxf(-OPEN_LOG_BOTTOM, room)
		log_panel.offset_bottom = OPEN_LOG_TOP
	else:
		var room := bottom.position.y - root.size.y * 0.5 - GAP
		log_panel.offset_top = -OPEN_LOG_TOP
		log_panel.offset_bottom = minf(OPEN_LOG_BOTTOM, room)


## Puts a part against the top or the bottom of the screen; it grows away from that edge.
static func _hang(part: Control, span: Array, from_top: bool) -> void:
	var edge := 0.0 if from_top else 1.0
	part.anchor_top = edge
	part.anchor_bottom = edge
	part.offset_top = span[0] if from_top else -span[1]
	part.offset_bottom = span[1] if from_top else -span[0]
	part.grow_vertical = Control.GROW_DIRECTION_END if from_top else Control.GROW_DIRECTION_BEGIN


## The description changes height with every option. It goes on the far side of the list from the
## edge the panel hangs from, so that the list does not move under the mouse.
static func _order_choices(bottom: Control, troubled: bool) -> void:
	var description: Control = bottom.get_node("Description")
	var place := bottom.get_child_count() - 1
	if not troubled:
		place = bottom.get_node("ActionBar").get_index()
		if description.get_index() < place:
			place -= 1
	if description.get_index() != place:
		bottom.move_child(description, place)
