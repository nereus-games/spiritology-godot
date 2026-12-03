## Headless check of the encounter screen's menu, driven through its buttons as a player would:
## the action bar, a target list and its way back, abilities the character cannot afford, the
## object list, and Meditate refused to a poisoned duo above the fourth PSY rung.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_menu_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"

var _taken: Array = []


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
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
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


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


# --------------------------------------------------------------------------
# The checks
# --------------------------------------------------------------------------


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
