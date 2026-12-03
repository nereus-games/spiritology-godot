## The main map, where a dungeon is picked. The design doc's draft calls it "mostly a menu", showing
## an actual map with paths between dungeons; this is the menu, with each path written under the
## dungeon it leaves from. A dungeon still locked is greyed, and a bonus one is hidden until a
## secondary exit unlocks it.
##
## Built in code, like the other screens that have no art yet. Reached from the title screen, and
## from the scenario picker for a dev run; its last button goes back to the title.
extends Control

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := "res://scenes/exploration/exploration.tscn"
const TITLE := "res://scenes/ui/title_screen.tscn"

const PATH_COLOR := Color(0.68, 0.70, 0.76)

## The dungeon buttons, by dungeon id.
var buttons: Dictionary = {}


func _ready() -> void:
	TransitionManager.request_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

	var title := Label.new()
	title.text = tr("UI_WORLD_MAP_TITLE")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var first: Button = null
	for config in dungeons():
		var open := GameSession.is_dungeon_unlocked(config)
		var button := Button.new()
		button.text = tr(config.name_key()) if open else tr("UI_WORLD_MAP_LOCKED")
		button.disabled = not open
		button.custom_minimum_size = Vector2(460, 38)
		button.pressed.connect(enter.bind(config.id))
		box.add_child(button)
		buttons[config.id] = button
		if open and first == null:
			first = button
		if open:
			_add_paths(box, config)

	var back := Button.new()
	back.text = tr("UI_WORLD_MAP_BACK")
	back.pressed.connect(func() -> void: TransitionManager.change_scene(TITLE))
	box.add_child(back)
	if first != null:
		first.grab_focus.call_deferred()


## The dungeons the map shows: all of them, except the bonus ones still locked. Those a test
## scenario runs under come first, in the scenarios' order, then the real dungeons, built from their
## map files, by id.
func dungeons() -> Array:
	var candidates: Array = []
	for scenario in ScenarioCatalog.list():
		if scenario.dungeon != null:
			candidates.append(scenario.dungeon)
	candidates.append_array(ScenarioCatalog.real_dungeons())
	var out: Array = []
	for config in candidates:
		if config == null or not config.on_world_map or out.has(config):
			continue
		if config.bonus and not GameSession.is_dungeon_unlocked(config):
			continue
		out.append(config)
	return out


## The paths out of `config` that have been opened: where its exits lead.
func _add_paths(box: VBoxContainer, config: DungeonConfig) -> void:
	var targets: Array[StringName] = config.unlocks.duplicate()
	for side in config.side_exits:
		if side != null:
			targets.append_array(side.unlocks)
	for id in targets:
		var target: DungeonConfig = GameData.dungeon(id)
		if target == null or not GameSession.is_dungeon_unlocked(target):
			continue
		var label := Label.new()
		label.text = tr("UI_WORLD_MAP_PATH") % tr(target.name_key())
		label.add_theme_font_size_override("font_size", 12)
		label.add_theme_color_override("font_color", PATH_COLOR)
		box.add_child(label)


## Enters a dungeon of the map.
func enter(dungeon_id: StringName) -> void:
	GameSession.current_dungeon = dungeon_id
	TransitionManager.change_scene(EXPLORATION)
