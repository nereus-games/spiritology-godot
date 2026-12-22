## A rival speaking: who, to whom and what, in a frame above the bottom panel, and the player's
## answers in the panel's usual list. Knows how to show a `dialogue_step.gd`, nothing of what an
## answer does: the step does not say.
##
## No `class_name`, see CLAUDE.md: preloaded.
extends PanelContainer

const DialogueStep := preload("res://scripts/encounter/dialogue_step.gd")
const MenuPanel := preload("res://scripts/ui/encounter_menu_panel.gd")

const WIDTH := 640.0
## An answer takes the width of the list and wraps, rather than stretching it over the log.
const ANSWER_WIDTH := 600.0
const COLOR_BG := Color(0.06, 0.06, 0.08, 0.95)
const COLOR_FRAME := Color(0.5, 0.5, 0.56)
const COLOR_WHO := Color(0.98, 0.86, 0.45)

signal _answered(rank: int)

var _menu: MenuPanel
var _who: Label
var _text: Label


func _init(menu: MenuPanel) -> void:
	_menu = menu
	visible = false
	custom_minimum_size = Vector2(WIDTH, 0)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var frame := StyleBoxFlat.new()
	frame.bg_color = COLOR_BG
	frame.border_color = COLOR_FRAME
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(4)
	frame.set_content_margin_all(14)
	add_theme_stylebox_override("panel", frame)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	_who = Label.new()
	_who.add_theme_font_size_override("font_size", 14)
	_who.add_theme_color_override("font_color", COLOR_WHO)
	box.add_child(_who)
	_text = Label.new()
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 18)
	box.add_child(_text)


## Shows a line and waits for the player: the rank of the answer picked, 0 for a line only read.
## `named` adds the dialogue's format, for the debug view.
func play(step: DialogueStep, named: bool) -> int:
	_who.text = (tr("UI_DIALOGUE_WHO") % [step.rival.display_name(), step.character.display_name()])
	if named:
		_who.text += "  ·  " + tr(format_key(step.format))
	_text.text = step.text
	visible = true
	_menu.begin_submenu()
	_menu.set_description(step.hint)
	if step.kind == DialogueStep.Kind.CHOOSE:
		_menu.set_prompt(tr("UI_DIALOGUE_ANSWER") % step.character.display_name())
		for rank in step.options.size():
			_add_answer(step.options[rank], rank)
	else:
		_menu.set_prompt("")
		_add_answer(tr("UI_DIALOGUE_CONTINUE"), 0)
	_menu.focus_first_option()
	var rank: int = await _answered
	_menu.clear()
	return rank


func close() -> void:
	visible = false
	_menu.clear()


static func format_key(format: GameEnums.DialogueFormat) -> String:
	return "UI_DIALOGUE_FORMAT_%s" % GameEnums.DialogueFormat.keys()[format]


func _add_answer(text: String, rank: int) -> void:
	var button := _menu.add_option(text, func(): _answered.emit(rank))
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.x = ANSWER_WIDTH
