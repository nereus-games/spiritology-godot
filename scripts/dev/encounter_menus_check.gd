## Headless check of the encounter screen's menus: where the lists and the action bar sit around
## the LOG panel, the object a player character picks for Altruism, and the wording of the log
## lines for the effects the engine cannot express yet.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_menus_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const ABILITY_DIR := "res://data/abilities/"
## The widest a list of sub-choices may be, well short of the screen.
const LIST_WIDTH_MAX := 620.0
const BANNING_ABILITIES: Array[StringName] = [
	&"troublesome_secret", &"numbing_secret", &"litmus_test"
]


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1280, 720)
	GameSession.inventory.clear()
	GameSession.add_object(&"notice", 2)
	GameSession.add_object(&"spade", 1)
	await _check_layout()
	await _check_altruism_menu()
	_check_altruism_choice()
	_check_log_lines()
	_finish()


func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))


## An encounter on screen, waiting for the first choice of a character.
func _open(duo: Array) -> Node:
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin(duo, [&"ravbak", &"skorpis"], {}, [], 5)
	for i in 30:
		await get_tree().process_frame
		if ui._agent.pending_individual != null:
			break
	return ui


func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


# --------------------------------------------------------------------------
# The layout
# --------------------------------------------------------------------------


func _check_layout() -> void:
	var ui = await _open([&"fopin", &"kalilk"])
	var who: EncounterIndividual = ui._manager.players[0]
	var log_panel: Control = ui._log_panel
	var root: Control = ui.get_node("Root")
	var bottom: Control = ui.get_node("Root/Bottom")

	print("[the docked log]")
	ui._actions.show_actions(who, ui._manager)
	# A sixth action beside the five the screen shows.
	ui._menu.add_bar_action(_tr("UI_ENCOUNTER_ACTION_EXAMINE"), true, func(): pass)
	await _settle()
	_check(log_panel.visible, "the log is docked and open")
	_check(ui._action_bar.get_child_count() >= 6, "six actions on the bar")
	_check_left_of_log(ui._action_bar.get_children(), log_panel, "the action bar")
	_check(
		log_panel.get_global_rect().end.x <= root.size.x + 0.5,
		"the log stays on screen (ends at %.0f)" % log_panel.get_global_rect().end.x
	)
	ui._actions.show_abilities(who, ui._manager)
	ui._menu.set_description("a long description of an ability ".repeat(12))
	await _settle()
	_check_list(ui, log_panel, "abilities")
	_check_left_of_log([ui._description], log_panel, "the description")
	ui._actions.show_objects(who, ui._manager)
	await _settle()
	_check_list(ui, log_panel, "objects")
	ui._actions.show_targets(
		"", ui._manager.living_opponents(who), func(_t): return null, func(): pass
	)
	await _settle()
	_check_list(ui, log_panel, "targets")
	ui._toggle_log()
	await _settle()
	_check(absf(bottom.size.x - root.size.x) < 1.0, "with the log shut, the panel has the width")

	print("[the player's log]")
	ui._toggle_debug_view()
	ui._actions.show_actions(who, ui._manager)
	ui._toggle_log()
	await _settle()
	_check(log_panel.visible, "the log is open")
	_check_above_bottom(ui, log_panel, "the action bar")
	var resting := log_panel.offset_bottom
	ui._actions.show_abilities(who, ui._manager)
	for i in 5:
		ui._menu.add_option("…", func(): pass)
	await _settle()
	_check_above_bottom(ui, log_panel, "a long list")
	ui._actions.show_actions(who, ui._manager)
	await _settle()
	_check(
		absf(log_panel.offset_bottom - resting) < 1.0,
		"the log comes back down when the panel shrinks (%.0f)" % log_panel.offset_bottom
	)
	ui.queue_free()
	await _settle()


func _check_list(ui, log_panel: Control, label: String) -> void:
	var width: float = ui._options.size.x
	_check(
		ui._options.get_child_count() > 1 and width <= LIST_WIDTH_MAX,
		"the list of %s is no wider than it needs (%.0f px)" % [label, width]
	)
	_check_left_of_log(ui._options.get_children(), log_panel, "the list of %s" % label)


func _check_left_of_log(controls: Array, log_panel: Control, label: String) -> void:
	var edge := log_panel.get_global_rect().position.x
	var furthest := 0.0
	for c in controls:
		var control := c as Control
		if control != null and control.is_visible_in_tree():
			furthest = maxf(furthest, control.get_global_rect().end.x)
	_check(
		furthest > 0.0 and furthest <= edge,
		"%s ends left of the log (%.0f, log at %.0f)" % [label, furthest, edge]
	)


func _check_above_bottom(ui, log_panel: Control, label: String) -> void:
	var top: float = ui.get_node("Root/Bottom").get_global_rect().position.y
	var end := log_panel.get_global_rect().end.y
	_check(end <= top, "the log stops above %s (%.0f, panel at %.0f)" % [label, end, top])


# --------------------------------------------------------------------------
# Altruism
# --------------------------------------------------------------------------


func _button(box: Node, text: String) -> Button:
	for c in box.get_children():
		if c is Button and not c.is_queued_for_deletion() and c.text.begins_with(text):
			return c
	return null


func _press(box: Node, text: String) -> bool:
	var button := _button(box, text)
	if button == null or button.disabled:
		_check(false, "there is a button to press: %s" % text)
		return false
	button.pressed.emit()
	return true


func _check_altruism_menu() -> void:
	print("[altruism: the menu]")
	var ui = await _open([&"erdouss", &"erdouss"])
	var who: EncounterIndividual = ui._agent.pending_individual
	_check(who != null, "a character is choosing")
	if who != null:
		await _walk_altruism(ui, who)
	ui.queue_free()
	await _settle()


func _walk_altruism(ui, who: EncounterIndividual) -> void:
	if not who.ability_ids.has(&"altruism"):
		who.ability_ids.append(&"altruism")
	who.den = 40
	ui._actions.show_abilities(who, ui._manager)
	var altruism := _tr("ABILITY_ALTRUISM_NAME")
	if not _press(ui._options, altruism):
		return
	_check(
		ui._prompt.text == _tr("UI_ENCOUNTER_CHOOSE_SACRIFICE") % altruism,
		"it asks which object to destroy"
	)
	var listed := (
		_button(ui._options, _tr("OBJECT_NOTICE_NAME")) != null
		and _button(ui._options, _tr("OBJECT_SPADE_NAME")) != null
	)
	_check(listed, "...listing what the players own")
	if not _press(ui._options, _tr("UI_ENCOUNTER_BACK")):
		return
	_check(_button(ui._options, altruism) != null, "Back returns to the abilities")
	_check(GameSession.inventory.get(&"spade", 0) == 1, "...destroying nothing")
	# The spade is the smaller stack: the rule with no pick would take a notice.
	if not _press(ui._options, altruism) or not _press(ui._options, _tr("OBJECT_SPADE_NAME")):
		return
	await _settle()
	_check(GameSession.inventory.get(&"spade", 0) == 0, "the object picked is destroyed")
	_check(GameSession.inventory.get(&"notice", 0) == 2, "...and no other")
	_check(who.den > 40, "...and the character is healed (%d)" % who.den)


## The effect's side of the pick, without a screen.
func _check_altruism_choice() -> void:
	print("[altruism: the pick]")
	var ctx := _context(&"altruism", true)
	ctx.inventory_view = func() -> Dictionary: return {&"notice": 2, &"spade": 1}
	_check(ctx.destroy_object(true) == &"notice", "with no pick, the most plentiful stack")
	ctx.chosen_object = &"spade"
	_check(ctx.destroy_object(true) == &"spade", "with a pick, that object")
	ctx.chosen_object = &"tea_drop"
	_check(ctx.destroy_object() == &"", "a pick the players do not own destroys nothing")
	_check(ctx.destroyed_objects.is_empty(), "...not even another object")


# --------------------------------------------------------------------------
# The log
# --------------------------------------------------------------------------


## A context between two individuals, with no encounter around it.
func _context(ability_id: StringName, is_player: bool) -> EncounterContext:
	var ctx := EncounterContext.new()
	ctx.ability = load(ABILITY_DIR + "%s.tres" % ability_id)
	ctx.user = EncounterManager.make_individual(&"basipik", is_player)
	ctx.targets = [EncounterManager.make_individual(&"ravbak", not is_player)]
	ctx.all_individuals = [ctx.user, ctx.targets[0]]
	ctx.rng = RandomNumberGenerator.new()
	ctx.rng.seed = 1
	return ctx


func _check_log_lines() -> void:
	var before := TranslationServer.get_locale()
	for locale in ["en", "fr"]:
		print("[the log, %s]" % locale)
		TranslationServer.set_locale(locale)
		var ctx := _context(&"anomaly", true)
		var target = ctx.targets[0]
		ctx.limit_actions(target, 1)
		ctx.limit_actions(target, 2)
		ctx.recover_actions(target, 1)
		ctx.recover_actions(target, 2)
		ctx.recover_actions(target, ctx.ALL_ACTIONS)
		ctx.force_talk(target)
		ctx.restrict_to(target, ["UI_ENCOUNTER_ACTION_MEDITATE"])
		var lines: Array = Array(ctx.log_lines)
		for id in BANNING_ABILITIES:
			var banning := _context(id, true)
			EffectCatalog.script_for(banning.ability).execute(banning)
			lines.append_array(banning.log_lines)
		var drafts: Array = []
		for line in lines:
			var draft: bool = line.contains("[") or line.contains("LOG_") or line.contains("(s)")
			if draft or line.contains(" 99 "):
				drafts.append(line)
		_check(drafts.is_empty(), "no line reads as a draft %s" % [drafts])
		var banned := _context(&"troublesome_secret", true)
		EffectCatalog.script_for(banned.ability).execute(banned)
		var what := (
			"%s, %s" % [_tr("UI_ENCOUNTER_ACTION_EXAMINE"), _tr("UI_ENCOUNTER_ACTION_OBJECT")]
		)
		var expected := _tr("LOG_FORBIDDEN") % [banned.targets[0].display_name(), what]
		_check(banned.log_lines.has(expected), "a ban names what is banned (%s)" % expected)
	TranslationServer.set_locale(before)
