## Headless check of the encounter screen's menus: where the lists and the action bar sit around
## the LOG panel, the object a player character picks for Altruism, the wording of the log lines
## for the effects the engine cannot express yet, and the menu's flow pressed as a player would.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_menus_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const AfflictionState := preload("res://scripts/exploration/mechanisms/affliction_state.gd")
const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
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

## Every action the menu-flow section saw played, as [individual, action].
var _taken: Array = []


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
	await _check_menu_flow()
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
	GameSession.add_ifp(&"skorpis", 47)
	_check(
		ui._manager.page_percent.call(&"skorpis") == GameSession.page_ifp(&"skorpis"),
		"the encounter reads the encyclopaedia's percentages as they stand"
	)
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
	# Then whom to heal: the character itself or its teammate.
	_check(
		ui._prompt.text == _tr("UI_ENCOUNTER_CHOOSE_TARGET") % altruism,
		"...then asks whom to heal, on the team"
	)
	var picks := _buttons(ui._options)
	_check(picks.size() == 3, "...the character, its teammate, and Back")
	if picks.is_empty():
		return
	# Read at the moment Altruism is played: the rivals act right after, and may hurt it again.
	var healed := {"den": -1}
	ui._manager.turn_taken.connect(
		func(actor, action, _lines):
			if actor == who and action.kind == EncounterAction.Kind.ABILITY:
				healed["den"] = who.den
	)
	picks[0].pressed.emit()
	await _settle()
	_check(GameSession.inventory.get(&"spade", 0) == 0, "the object picked is destroyed")
	_check(GameSession.inventory.get(&"notice", 0) == 2, "...and no other")
	_check(healed["den"] > 40, "...and the character is healed (%d)" % healed["den"])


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
		var expected := (
			_tr("LOG_FORBIDDEN")
			% [banned.targets[0].display_name(), what, _tr("LOG_LASTING_UNTIL_MEDITATE")]
		)
		_check(banned.log_lines.has(expected), "a ban names what is banned (%s)" % expected)
	TranslationServer.set_locale(before)


# --------------------------------------------------------------------------
# The menu's flow, pressed as a player would: the bar, a target list and Back, abilities greyed
# exactly when they cannot be played, Use and Give, and Meditate refused while poisoned above
# PSY 40.
# --------------------------------------------------------------------------


func _check_menu_flow() -> void:
	GameSession.reset()
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin([&"ravbak", &"razel"], [&"kalilk", &"skorpis"], {}, [], 5)
	ui._manager.turn_taken.connect(func(who, action, _l): _taken.append([who, action]))
	await _check_bar(ui)
	await _check_talk_targets(ui)
	await _check_abilities(ui)
	await _check_objects(ui)
	await _check_poisoned_meditate(ui)
	ui.queue_free()
	GameSession.reset()


## Waits until a player character is asked to choose. Rivals before it play on their own.
func _await_choice(ui) -> EncounterIndividual:
	for i in 120:
		if ui._acting_individual != null and ui._action_bar.visible:
			return ui._acting_individual
		await get_tree().process_frame
	return null


func _buttons(container: Node) -> Array:
	var out := []
	for c in container.get_children():
		if c is Button and not c.is_queued_for_deletion():
			out.append(c)
	return out


func _bar_button(ui, key: String) -> Button:
	for b in _buttons(ui._action_bar):
		if b.text == tr(key).to_upper():
			return b
	return null


func _option(ui, text: String) -> Button:
	for b in _buttons(ui._options):
		if b.text == text:
			return b
	return null


func _check_bar(ui) -> void:
	print("[the action bar]")
	var who := await _await_choice(ui)
	_check(who != null and who.is_player, "a player character is asked to choose")
	for key in [
		"UI_ENCOUNTER_ACTION_MEDITATE",
		"UI_ENCOUNTER_ACTION_ABILITY",
		"UI_ENCOUNTER_ACTION_TALK",
		"UI_ENCOUNTER_ACTION_EXAMINE",
		"UI_ENCOUNTER_ACTION_OBJECT",
	]:
		_check(_bar_button(ui, key) != null, "%s is on the bar" % key)
	var objects := _bar_button(ui, "UI_ENCOUNTER_ACTION_OBJECT")
	_check(objects != null and objects.disabled, "no object held: Objects is greyed, not hidden")
	_check(
		_bar_button(ui, "UI_ENCOUNTER_ACTION_PASS") == null, "no '…' while something is playable"
	)


func _check_talk_targets(ui) -> void:
	print("[Talk: a target list, and a way back]")
	var who: EncounterIndividual = await _await_choice(ui)
	_bar_button(ui, "UI_ENCOUNTER_ACTION_TALK").pressed.emit()
	var options := _buttons(ui._options)
	_check(not ui._action_bar.visible, "the bar gives way to a list")
	_check(options.size() == 3, "two rivals and Back (%d options)" % options.size())
	_option(ui, tr("UI_ENCOUNTER_BACK")).pressed.emit()
	_check(ui._action_bar.visible, "Back returns to the bar")
	_bar_button(ui, "UI_ENCOUNTER_ACTION_TALK").pressed.emit()
	var rival: EncounterIndividual = ui._manager.rivals[1]
	_option(ui, ui._target_label(rival)).pressed.emit()
	await get_tree().process_frame
	var played: Array = _taken.filter(func(e): return e[0] == who)
	_check(
		(
			not played.is_empty()
			and played[0][1].kind == EncounterAction.Kind.TALK
			and played[0][1].targets == [rival]
		),
		"the rival picked is the one talked to"
	)


func _check_abilities(ui) -> void:
	print("[abilities the character cannot afford stay listed, greyed]")
	var who: EncounterIndividual = await _await_choice(ui)
	var m: EncounterManager = ui._manager
	# A repertoire of several costs, taken from the data: a player's own may hold a single one.
	var own_ids := who.ability_ids.duplicate()
	var by_cost := {}
	for path in DirAccess.get_files_at("res://data/abilities/"):
		var a = load("res://data/abilities/" + path)
		if a is AbilityData and a.type == GameEnums.AbilityType.ENCOUNTER and a.eth_cost() > 0:
			by_cost[a.eth_cost()] = a.id
	who.ability_ids.assign(by_cost.values())
	# Just enough ETH for the cheapest ability that costs any: the dearer ones are out of reach.
	var costs: Array = []
	for a in m.encounter_abilities(who):
		if a.eth_cost() > 0:
			costs.append(a.eth_cost())
	costs.sort()
	_check(
		costs.size() >= 2 and costs[0] < costs[-1], "abilities of different costs (%s)" % [costs]
	)
	who.eth = costs[0]
	ui._actions.show_actions(who, m)
	_bar_button(ui, "UI_ENCOUNTER_ACTION_ABILITY").pressed.emit()
	var listed := _buttons(ui._options)
	var greyed := 0
	var mismatched := 0
	for a in m.encounter_abilities(who):
		for b in listed:
			if b.text == ui._actions.ability_label(a):
				if b.disabled:
					greyed += 1
				if b.disabled == m.can_play(who, a):
					mismatched += 1
	_check(greyed > 0, "some abilities are greyed (%d)" % greyed)
	_check(mismatched == 0, "exactly the ones that cannot be played (%d wrong)" % mismatched)
	_option(ui, tr("UI_ENCOUNTER_BACK")).pressed.emit()
	who.eth = who.max_eth
	who.ability_ids = own_ids


func _check_objects(ui) -> void:
	print("[the object list]")
	var who: EncounterIndividual = await _await_choice(ui)
	GameSession.add_object(&"tea_drop", 2)
	ui._actions.show_actions(who, ui._manager)
	var objects := _bar_button(ui, "UI_ENCOUNTER_ACTION_OBJECT")
	_check(not objects.disabled, "holding an object makes Objects available")
	objects.pressed.emit()
	var tea := GameData.object(&"tea_drop")
	var entry := _option(ui, "%s ×%d" % [tr(tea.name_key()), 2])
	_check(entry != null, "the object is listed with its count")
	if entry != null:
		entry.pressed.emit()
		var use_on := tr("UI_ENCOUNTER_USE_ON") % ui._target_label(who)
		var give_to := tr("UI_ENCOUNTER_GIVE_TO") % ui._target_label(ui._manager.rivals[0])
		_check(_option(ui, use_on) != null, "it can be used on the character itself")
		_check(_option(ui, give_to) != null, "or given to a rival")
		_check(_option(ui, use_on).disabled, "a tea drop cures nothing without poison")
		_check(not _option(ui, give_to).disabled, "...but may be given to a rival")
		var affliction_before = who.affliction
		who.affliction = AfflictionState.new(1)
		who.affliction.add_poison(2, 5)
		ui._actions._show_object_targets(who, ui._manager, tea)
		_check(not _option(ui, use_on).disabled, "...and may be used by a poisoned character")
		who.affliction = affliction_before
		var stone := GameData.object(&"rune_stone")
		for missing in [0, 1]:
			who.den = who.max_den - missing
			ui._actions._show_object_targets(who, ui._manager, stone)
			use_on = tr("UI_ENCOUNTER_USE_ON") % ui._target_label(who)
			var greyed: bool = _option(ui, use_on).disabled
			_check(greyed == (missing == 0), "a rune stone, %d DEN missing" % missing)
			_check(not _option(ui, give_to).disabled, "...may be given to a rival")
		who.den = who.max_den
	ui._actions.show_actions(who, ui._manager)


func _check_poisoned_meditate(ui) -> void:
	print("[Meditate refused to a poisoned duo above PSY 40]")
	var who: EncounterIndividual = await _await_choice(ui)
	GameSession.psy_score = 45
	ui.player_poisoned = true
	var before := _taken.size()
	_bar_button(ui, "UI_ENCOUNTER_ACTION_MEDITATE").pressed.emit()
	await get_tree().process_frame
	_check(_taken.size() == before, "the turn is not played")
	_check(ui._acting_individual == who, "the menu stays open")
	_check(ui._description.text == tr("UI_PSY_POISON_FORBIDS"), "and says why")
	ui.player_poisoned = false
	GameSession.psy_score = 0
