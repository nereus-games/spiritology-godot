## Where the encounter screen's parts go around its LOG panel, so that the log never lies on the
## action bar or on a list of sub-choices.
##
## Docked (the debug view), the log takes a strip down the right edge: the turn order, the rivals
## and the bottom panel are centred in what is left. Opened by the player, it is a panel over the
## middle of the screen, which stops above the bottom panel however tall that has grown.
##
## No `class_name`, see CLAUDE.md: preloaded.
extends RefCounted

## Lowest edge of the player's log below the middle of the screen, when nothing pushes it up.
const OPEN_LOG_BOTTOM := 200.0
## Room left between the player's log and the bottom panel.
const GAP := 8.0


## `root` is the encounter scene's Root. `reserved` is the width the docked log takes off the right
## edge, 0 when it is not docked; `docked` says which of the two logs is in use.
static func apply(root: Control, docked: bool, reserved: float) -> void:
	var bottom: Control = root.get_node("Bottom")
	bottom.offset_right = -reserved
	for path in ["Timeline", "Rivals"]:
		var part: Control = root.get_node(path)
		var width := part.offset_right - part.offset_left
		part.offset_left = -(reserved + width) * 0.5
		part.offset_right = -(reserved - width) * 0.5
	if docked:
		return
	var log_panel: Control = root.get_node("LogPanel")
	var room := bottom.position.y - root.size.y * 0.5 - GAP
	log_panel.offset_bottom = minf(OPEN_LOG_BOTTOM, room)
