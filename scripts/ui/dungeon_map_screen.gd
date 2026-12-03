## The dungeon map, full screen, from the pause menu or its key while exploring: the mini-map's
## drawing (`exploration_minimap.gd`), at a size that fits the whole dungeon in the frame.
##
## It is the same drawing, so it follows the same rules: the storey the player is on, the ones
## below darkened, none above; in a dark dungeon only what is seen or lit; a trap only once it is
## revealed. Above PSY 40 a poisoned player cannot view the map (the doc's "User Interface"), so
## it opens on the warning.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends "res://scripts/ui/menu_screen.gd"

const Minimap := preload("res://scripts/ui/exploration_minimap.gd")

## The map drawn, or null when the view is refused.
var map: Control


func _init() -> void:
	title_key = "UI_MAP_TITLE"
	poison_gated = true
	close_action = &"open_map"


func _build_body(box: VBoxContainer) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		box.add_child(label(tr("UI_MAP_FLOOR") % player.tile.y, 18))
	map = Minimap.new()
	map.fit_to_frame = true
	map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(map)


func _show_refusal() -> void:
	map = null
	super()
