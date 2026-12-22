## The Objects screen, from the pause menu while exploring (design doc, "User Interface"): the
## inventory, each object with its count and description, and Use on the ones exploration can use.
##
## The rules are `exploration_objects.gd`'s, the same the action menu goes through: which effects
## work in exploration, and the PSY ladder's refusal (above 40, poisoned: no object, with the
## warning). Under that refusal the screen is shut like the other views ([member poison_gated]):
## the doc forbids using objects, and the screen only exists to use them. An object exploration
## cannot use is listed with Use greyed, and why.
## Using an object is an action, and takes a turn: the screen closes, the pause it came from with
## it, and the turn passes on the map, which says what the object did.
##
## Every effect usable in exploration works on the duo as a whole (cure the poison, heal both,
## avoid pursuit), so Use asks for no character.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends "res://scripts/ui/menu_screen.gd"

const Objects := preload("res://scripts/exploration/exploration_objects.gd")
const ExplorationContext := preload("res://scripts/exploration/abilities/exploration_context.gd")

## What objects act through. Left unset, it is built on the dungeon and player on screen; a check
## gives its own.
var context

## The Use buttons, by object id, so a check can press them.
var use_buttons: Dictionary = {}

## The line saying what the last Use did: the effect, or the refusal.
var _status: Label
var _status_text := ""


func _init() -> void:
	title_key = "UI_OBJECTS_TITLE"
	poison_gated = true


func _ready() -> void:
	if context == null:
		context = ExplorationContext.new(
			get_tree().get_first_node_in_group("dungeon"),
			get_tree().get_first_node_in_group("player")
		)
	super()


## The inventory's object ids, in a stable order: by identifier.
func listed_ids() -> Array:
	var ids: Array = GameSession.inventory.keys()
	ids.sort_custom(func(a, b) -> bool: return String(a) < String(b))
	return ids


## Why exploration cannot use this object now, as a translation key, or "" when it can.
func reason_unusable(object_id: StringName) -> String:
	var data: ObjectData = GameData.object(object_id)
	if data == null or not Objects.usable_in_exploration(data.effect):
		return "UI_OBJECTS_NOT_HERE"
	# Static Camouflage's watch: its choice is all the action menu offers while it lasts.
	var dungeon = context.dungeon if context != null else null
	if dungeon != null and dungeon.get("scouting") != null and dungeon.scouting.active:
		return "UI_ABILITY_BUSY"
	return ""


func _build_body(box: VBoxContainer) -> void:
	use_buttons.clear()
	var ids := listed_ids()
	if ids.is_empty():
		box.add_child(label(tr("UI_OBJECTS_EMPTY")))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	# Room on the right for the scroll bar, which would otherwise cover the Use buttons.
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_right", 24)
	scroll.add_child(inset)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 12)
	inset.add_child(rows)
	for id in ids:
		rows.add_child(_row(id))
	_status = label(_status_text, 16, Color(0.95, 0.85, 0.45))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)
	var first := _first_enabled()
	if first != null:
		focus_later(first)


func _row(object_id: StringName) -> Control:
	var data: ObjectData = GameData.object(object_id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text)
	var name_text := tr(data.name_key()) if data != null else String(object_id)
	text.add_child(
		label(tr("UI_OBJECTS_COUNT") % [name_text, GameSession.object_count(object_id)], 18)
	)
	if data != null:
		var desc := label(_description(data), 14, Color(0.65, 0.68, 0.75))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text.add_child(desc)
	var reason := reason_unusable(object_id)
	if reason != "":
		text.add_child(label(tr(reason), 13, Color(0.55, 0.58, 0.65)))
	var use := Button.new()
	use.text = tr("UI_OBJECTS_USE")
	use.custom_minimum_size = Vector2(140, 36)
	use.disabled = reason != ""
	if use.disabled:
		use.focus_mode = Control.FOCUS_NONE
	use.pressed.connect(use_object.bind(object_id))
	row.add_child(use)
	use_buttons[object_id] = use
	return row


func _first_enabled() -> Button:
	for id in listed_ids():
		var b: Button = use_buttons.get(id)
		if b != null and not b.disabled:
			return b
	return null


## Uses one `object_id`, through the same rules as the action menu, and goes back to the map for
## the turn it takes. Not used, the screen stays and says why. Returns the outcome
## ([enum Objects.Outcome]).
func use_object(object_id: StringName) -> int:
	if reason_unusable(object_id) != "":
		return Objects.Outcome.FAILED
	var data: ObjectData = GameData.object(object_id)
	var log_size: int = context.log.size()
	var outcome := Objects.try_use(object_id, context)
	match outcome:
		Objects.Outcome.REFUSED:
			_status_text = tr("UI_PSY_POISON_FORBIDS")
		Objects.Outcome.USED:
			var effect: String = context.log.back() if context.log.size() > log_size else ""
			_status_text = tr("UI_OBJECTS_USED") % [tr(data.name_key()), effect]
			_back_to_the_map()
			return outcome
		_:
			_status_text = tr("UI_OBJECTS_FAILED")
	refresh()
	return outcome


## The map first, and only then the turn: a rival may open an encounter during it.
func _back_to_the_map() -> void:
	TransitionManager.close_screen()
	if context.dungeon != null:
		context.dungeon.post_message(_status_text)
	context.pass_turn()


func status_text() -> String:
	return _status_text


## What the object does and, for a costume, which variety flees it.
func _description(data: ObjectData) -> String:
	var text := tr(data.description_key())
	var worn: SpeciesData = GameData.species(data.species_id) if data.species_id != &"" else null
	if data.effect != GameEnums.ObjectEffect.DISGUISE or worn == null or worn.shunned_by == &"":
		return text
	var shunning: SpeciesData = GameData.species(worn.shunned_by)
	return "%s · %s" % [text, tr("UI_OBJECT_COSTUME_SHUNNED") % tr(shunning.name_key())]
