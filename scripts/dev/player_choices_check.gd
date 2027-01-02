## Headless check of what the ability sheets leave to the ability's user: a weakness among a few, a
## place in next turn's order, two targets to trade, what to ask of a rival. The menu is the real
## one, pressed as a player would, on a hand-driven encounter; what it submits is then played.
##
## Run with: Godot --headless --path . res://scenes/dev/player_choices_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ActionMenu := preload("res://scripts/ui/encounter_action_menu.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const MenuPanel := preload("res://scripts/ui/encounter_menu_panel.gd")
const Recurring := preload("res://scripts/encounter/encounter_recurring.gd")

const NONE := GameEnums.Energy.NONE
const HEAT := GameEnums.Energy.HEAT
const FLUID := GameEnums.Energy.FLUID
const ARCANE := GameEnums.Energy.ARCANE
const CRYSTAL := GameEnums.Energy.CRYSTAL
const FOR_ENCOUNTER := EncounterIndividual.FOR_ENCOUNTER


## What the menu asks of the encounter screen.
class Screen:
	var submitted: EncounterAction = null

	func _submit(action: EncounterAction) -> void:
		submitted = action

	func _target_label(target) -> String:
		return target.display_name()

	func _highlight_target(_target) -> void:
		pass


var _screen := Screen.new()
var _prompt := Label.new()
var _description := Label.new()
var _list := VBoxContainer.new()
var _menu: ActionMenu


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_no_coal_vetch()
	var bar := HBoxContainer.new()
	var filters := HFlowContainer.new()
	for node in [_prompt, _description, _list, bar, filters]:
		add_child(node)
	_menu = ActionMenu.new(_screen, MenuPanel.new(_prompt, _description, bar, filters, _list))
	_check_own_weakness(&"black_soaking", 3)
	_check_own_weakness(&"retroflection", 3)
	_check_own_weakness(&"reappraisal", 2)
	_check_preselection()
	_check_social_capital()
	_check_cold_wave()
	_check_unseen_weakness()
	_check_sublimation()
	_check_keep_the_distance()
	_check_trades()
	_check_halo_effect()
	_check_docking()
	_check_gaslighting()
	_check_emotional_blackmail()
	_check_without_a_choice()
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## An encounter in its second round, in the order given, players first; nobody has a weakness. The
## first character is the one who chooses.
func _encounter(
	seed := 1, player_count := 2, rival_ids: Array = [&"ravbak", &"skorpis"]
) -> EncounterManager:
	var ids: Array = [&"kalilk", &"fliritus"].slice(0, player_count)
	var ps := ids.map(func(id): return EncounterManager.make_individual(id, true))
	var rs := rival_ids.map(func(id): return EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup(ps, rs, seed)
	m.timeline.order = ps + rs
	for f in ps + rs:
		f.override_weakness(NONE, f, FOR_ENCOUNTER)
	m._begin_round()
	_next_round(m)
	return m


func _next_round(m: EncounterManager) -> void:
	Recurring.end_round(m)
	m.timeline.apply_pending()
	m._begin_round()


func _done(m: EncounterManager) -> void:
	m._release_individuals()
	m.free()


func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))


func _ability(id: StringName) -> AbilityData:
	return load("res://data/abilities/%s.tres" % id)


func _name(id: StringName) -> String:
	return _tr(_ability(id).name_key())


func _energy(energy: GameEnums.Energy) -> String:
	return _tr(_menu._ENERGY_TERMS.get(energy, "TERM_ENERGY_NONE"))


## The first character picks the ability in the list. Returns the options that follow.
func _choose(m: EncounterManager, id: StringName) -> Array:
	_screen.submitted = null
	_prompt.text = ""
	_menu.panel.clear_options()
	_menu._on_ability_chosen(m.players[0], m, _ability(id))
	return _texts()


## What the list offers, Back left out.
func _texts() -> Array:
	return _list.get_children().map(func(b): return b.text).slice(0, -1)


## Presses an option by its rank; -1 is Back.
func _press(rank: int) -> void:
	if _list.get_child_count() == 0 or rank >= _texts().size():
		_check(false, "there is an option %d (%s)" % [rank + 1, _texts()])
		return
	_list.get_child(rank).pressed.emit()


## Plays what the menu submitted.
func _play(m: EncounterManager) -> void:
	if _screen.submitted == null:
		_check(false, "the menu submits the action")
		return
	m._resolve_ability(m.players[0], _screen.submitted)


func _weakness(m: EncounterManager, who) -> GameEnums.Energy:
	return m._weakness_now(who)


func _expose(who, energy: GameEnums.Energy) -> void:
	who.override_weakness(energy, who, FOR_ENCOUNTER)


## Whether the rivals cannot see its weakness.
func _hidden(m: EncounterManager, who) -> bool:
	return m.sight.hides_weakness(false, who, _weakness(m, who))


func _logged(m: EncounterManager, line: String) -> bool:
	return Array(m.encounter_log).any(func(l): return l.contains(line))


# --------------------------------------------------------------------------
# A weakness
# --------------------------------------------------------------------------


func _check_own_weakness(id: StringName, count: int) -> void:
	print("[%s: a new weakness among %d]" % [id, count])
	for rank in count:
		var m := _encounter()
		var who = m.players[0]
		_expose(who, FLUID)
		var offered := _choose(m, id)
		var unique := {}
		for text in offered:
			unique[text] = true
		if offered.size() != count or unique.size() != count:
			_check(false, "%d different weaknesses are offered (%s)" % [count, offered])
			_done(m)
			return
		if rank == 0:
			_check(
				not offered.has(_tr("UI_CHOICE_WEAKNESS") % _energy(FLUID)),
				"not the one it has (%s)" % [offered]
			)
			var icons := _list.get_children().slice(0, -1).map(func(b): return b.icon)
			_check(not icons.has(null), "each with its energy's icon")
			_check(_prompt.text.begins_with(_name(id)), "the question: %s" % _prompt.text)
		_press(rank)
		_play(m)
		_check(
			_tr("UI_CHOICE_WEAKNESS") % _energy(_weakness(m, who)) == offered[rank],
			"option %d gives that weakness" % (rank + 1)
		)
		_done(m)


func _check_preselection() -> void:
	print("['randomly preselected': once, whatever the player opens]")
	var m := _encounter(7)
	var dice := m.rng.state
	var first := _choose(m, &"black_soaking")
	_press(-1)
	_check(_prompt.text.begins_with(_tr("UI_ENCOUNTER_CHOOSE_ABILITY").get_slice("%", 0)), "Back")
	_choose(m, &"retroflection")
	_check(_choose(m, &"black_soaking") == first, "the same when the list is opened again")
	_check(m.rng.state == dice, "the encounter's dice have not moved")
	_done(m)
	m = _encounter(7)
	_check(_choose(m, &"black_soaking") == first, "the same when the encounter is replayed")
	var seen := {}
	for i in 12:
		seen[_choose(m, &"black_soaking")] = true
		_next_round(m)
	_check(seen.size() > 3, "another draw in another turn (%d in 12)" % seen.size())
	_done(m)


func _check_social_capital() -> void:
	print("[social capital: 'can pick (or not) among two new weakness for target']")
	for rank in 3:
		var m := _encounter()
		var mate = m.players[1]
		_expose(mate, HEAT)
		mate.lock_weakness(mate, FOR_ENCOUNTER)
		var offered := _choose(m, &"social_capital")
		if offered.size() != 3:
			_check(false, "keep it, or two others (%s)" % [offered])
			_done(m)
			return
		_press(rank)
		_play(m)
		var now := _weakness(m, mate)
		if rank == 0:
			_check(
				now == HEAT and offered[0] == _tr("UI_CHOICE_KEEP_WEAKNESS") % _energy(HEAT),
				"the first option leaves it as it is"
			)
		else:
			_check(
				now != HEAT and offered[rank] == _tr("UI_CHOICE_WEAKNESS") % _energy(now),
				"option %d changes it, even locked" % (rank + 1)
			)
		_check(mate.weakness_locked, "...and the lock goes on")
		_done(m)


func _check_cold_wave() -> void:
	print("[cold wave: 'their own next turn weakness among fluid, heat, and their current one']")
	for case in [
		[ARCANE, [FLUID, HEAT, ARCANE]], [HEAT, [FLUID, HEAT]], [NONE, [FLUID, HEAT, NONE]]
	]:
		for rank in case[1].size():
			var m := _encounter()
			var who = m.players[0]
			_expose(who, case[0])
			var offered := _choose(m, &"cold_wave")
			if offered.size() != case[1].size():
				_check(false, "%d options (%s)" % [case[1].size(), offered])
				_done(m)
				return
			_press(rank)
			_play(m)
			_check(_weakness(m, who) == case[0], "nothing this turn")
			_next_round(m)
			_check(_weakness(m, who) == case[1][rank], "%s next turn" % offered[rank])
			_done(m)


## Denial-Driven Fantasy hides the players' own weaknesses from them.
func _check_unseen_weakness() -> void:
	print("[a current weakness the players cannot see is not given away]")
	for case in [
		[&"black_soaking", 0], [&"reappraisal", 0], [&"social_capital", 1], [&"cold_wave", 0]
	]:
		var lists := {}
		for energy in GameEnums.ELEMENTS:
			var m := _encounter()
			m.sight.begin(m.EncounterSight.TURN_ORDER, m.players[0], ARCANE)
			_expose(m.players[case[1]], energy)
			lists[_choose(m, case[0])] = true
			if energy == HEAT and case[0] in [&"social_capital", &"cold_wave"]:
				_press(_texts().find(_tr("UI_CHOICE_KEEP_WEAKNESS_UNSEEN")))
				_play(m)
				if case[0] == &"cold_wave":
					_next_round(m)
				_check(_weakness(m, m.players[case[1]]) == HEAT, "%s: it can be kept" % case[0])
			_done(m)
		_check(
			lists.size() == 1 and not lists.keys()[0].is_empty(),
			"%s: one list whatever it is (%s)" % [case[0], lists.keys()]
		)


# --------------------------------------------------------------------------
# A place in the order
# --------------------------------------------------------------------------


func _check_sublimation() -> void:
	print("[sublimation: '1st, 2nd, or after all allies']")
	for case in [["first", 0], ["second", 1], ["after the last ally", 2]]:
		var m := _encounter()
		var who = m.players[0]
		m.timeline.order = [who, m.rivals[0], m.players[1], m.rivals[1]]
		var offered := _choose(m, &"sublimation")
		if offered.size() != 3:
			_check(false, "three places (%s)" % [offered])
			_done(m)
			return
		_press(case[1])
		_play(m)
		_next_round(m)
		_check(m.timeline.order.find(who) == case[1], "%s: %s" % [offered[case[1]], case[0]])
		_done(m)
	var alone := _encounter(1, 1)
	_check(_choose(alone, &"sublimation").size() == 2, "with no ally left, the first two only")
	_done(alone)


func _check_keep_the_distance() -> void:
	print("[keep the distance: 'either they're first, and target is last', or the reverse]")
	for rank in 2:
		var m := _encounter()
		var who = m.players[0]
		var target = m.rivals[0]
		_choose(m, &"keep_the_distance")
		_press(0)
		if _texts().size() != 2:
			_check(false, "two options once the target is picked (%s)" % [_texts()])
			_done(m)
			return
		if rank == 0:
			_press(-1)
			_check(
				_prompt.text == _tr("UI_ENCOUNTER_CHOOSE_TARGET") % _name(&"keep_the_distance"),
				"Back asks for the target again"
			)
			_press(0)
		var label: String = _texts()[rank]
		_press(rank)
		_play(m)
		_next_round(m)
		var ends := [m.timeline.order[0], m.timeline.order[-1]]
		_check(ends == ([who, target] if rank == 0 else [target, who]), label)
		_done(m)


# --------------------------------------------------------------------------
# Targets
# --------------------------------------------------------------------------


func _check_trades() -> void:
	for id in [&"dark_gambit", &"dark_caroussel"]:
		print("[%s: '2 targets exchange current weaknesses']" % id)
		var m := _encounter()
		_expose(m.players[1], HEAT)
		_expose(m.rivals[1], ARCANE)
		var everyone: Array = (m.players + m.rivals).map(func(f): return f.display_name())
		_check(_choose(m, id) == everyone, "anyone may be the first")
		_press(1)
		_check(_texts() == [everyone[0], everyone[2], everyone[3]], "...but not the second as well")
		_press(-1)
		_check(_texts() == everyone, "Back undoes the first")
		_press(1)
		_press(2)
		_play(m)
		_check(
			_weakness(m, m.players[1]) == ARCANE and _weakness(m, m.rivals[1]) == HEAT,
			"the two picked trade"
		)
		_done(m)
		m = _encounter(1, 1, [&"ravbak"])
		_expose(m.rivals[0], HEAT)
		_check(_choose(m, id).is_empty(), "two individuals left: nothing to ask")
		_play(m)
		_check(_weakness(m, m.players[0]) == HEAT, "...and they trade")
		_done(m)


func _check_halo_effect() -> void:
	print("[halo effect: 'user picks one such individual']")
	var m := _encounter()
	for f in [m.players[1], m.rivals[1]]:
		_expose(f, HEAT)
		m.history.record_turn(f, EncounterAction.of_kind(EncounterAction.Kind.MEDITATE), 0, HEAT)
	m.rivals[1].eth = 0
	_next_round(m)
	_check(
		_choose(m, &"halo_effect") == [m.players[1].display_name(), m.rivals[1].display_name()],
		"those who repeat themselves, and no other"
	)
	_press(1)
	_play(m)
	_check(m.rivals[1].eth > 0, "the one picked is examined")
	_done(m)


func _check_docking() -> void:
	print("[docking: 'if both are available, user picks one']")
	var m := _encounter()
	var who = m.players[0]
	var last = m.rivals[1]
	m.timeline.order = [m.rivals[0], who, last, m.players[1]]
	_expose(who, CRYSTAL)
	_check(_choose(m, &"docking").size() == 2, "a rival on both sides: a choice")
	_press(1)
	_play(m)
	_check(
		last.den < last.max_den and m.rivals[0].den == m.rivals[0].max_den, "the one picked is hit"
	)
	m.timeline.order = [m.rivals[0], m.players[1], who, last]
	_choose(m, &"docking")
	_check(
		_screen.submitted != null and _screen.submitted.targets == [last],
		"a single one: no question"
	)
	_done(m)


func _check_gaslighting() -> void:
	print("[gaslighting: 'a teammate and a rival', then 'a rival target']")
	var id := &"gaslighting"
	var m := _encounter()
	var rivals: Array = m.rivals
	_check(
		_choose(m, id) == rivals.map(func(f): return f.display_name()),
		"with one teammate, it starts with the rival"
	)
	_check(_prompt.text == _tr("UI_PICK_GASLIGHT_RIVAL") % _name(id), "to hide and change")
	_press(0)
	_check(_prompt.text == _tr("UI_PICK_GASLIGHT_TARGET") % _name(id), "then the one to damage")
	_press(-1)
	_check(_prompt.text == _tr("UI_PICK_GASLIGHT_RIVAL") % _name(id), "Back undoes one pick")
	_press(0)
	_press(1)
	_check(
		_screen.submitted != null and _screen.submitted.targets == [m.players[1]] + rivals,
		"three picks, the one undone forgotten"
	)
	_play(m)
	_check(
		_hidden(m, m.players[1]) and _hidden(m, rivals[0]) and not _hidden(m, rivals[1]),
		"the weaknesses hidden are the teammate's and the first rival's"
	)
	_check(
		rivals[0].den == rivals[0].max_den and rivals[1].den < rivals[1].max_den,
		"the damage is for the second"
	)
	_done(m)
	# An agent names one rival: the one it wants to hurt.
	for seed in 6:
		m = _encounter(seed)
		var aimed = m.rivals[1]
		m._resolve_ability(m.players[0], EncounterAction.use_ability(_ability(id), [aimed]))
		if aimed.den == aimed.max_den or m.rivals[0].den < m.rivals[0].max_den:
			_check(false, "a lone target is the one damaged (seed %d)" % seed)
		_done(m)


func _check_emotional_blackmail() -> void:
	print("[emotional blackmail: 'their next action between Talk and Give Object']")
	for case in [
		["UI_CHOICE_ASK_TALK", "LOG_REFUSES_TO_TALK"],
		["UI_CHOICE_ASK_OBJECT", "LOG_REFUSES_TO_GIVE"]
	]:
		var m := _encounter()
		var target = m.rivals[1]
		_choose(m, &"emotional_blackmail")
		_press(1)
		var rank := _texts().find(_tr(case[0]))
		if rank < 0:
			_check(false, "%s is offered (%s)" % [_tr(case[0]), _texts()])
		else:
			_press(rank)
			_play(m)
			_check(_logged(m, _tr(case[1]) % target.display_name()), _tr(case[0]))
			_check(target.den < target.max_den, "...refused as before: it takes the damage")
		_done(m)


# --------------------------------------------------------------------------
# Nobody asked
# --------------------------------------------------------------------------


## Rivals, agents and the other checks play these with no choice, and often no target.
func _check_without_a_choice() -> void:
	print("[played with no choice: one is taken, and replayed the same]")
	var taken := {}
	for id in [&"black_soaking", &"retroflection", &"reappraisal", &"social_capital", &"cold_wave"]:
		taken[id] = {}
		for seed in 30:
			var results: Array = []
			for run in 2:
				var m := _encounter(seed)
				_expose(m.players[0], ARCANE)
				_expose(m.players[1], ARCANE)
				m._resolve_ability(m.players[0], EncounterAction.use_ability(_ability(id), []))
				if id == &"cold_wave":
					_next_round(m)
				results.append(_weakness(m, m.players[1 if id == &"social_capital" else 0]))
				_done(m)
			if results[0] != results[1]:
				_check(false, "%s replays the same (seed %d)" % [id, seed])
			taken[id][results[0]] = true
	_check(taken[&"cold_wave"].size() == 3, "cold wave: each of the three comes up")
	_check(taken[&"social_capital"].has(ARCANE), "social capital: sometimes kept")
	for id in [&"black_soaking", &"retroflection", &"reappraisal"]:
		_check(taken[id].size() == 4 and not taken[id].has(ARCANE), "%s: always a new one" % id)
	for id in [&"sublimation", &"keep_the_distance"]:
		var m := _encounter()
		var who = m.rivals[0]
		m._resolve_ability(who, EncounterAction.use_ability(_ability(id), []))
		_next_round(m)
		_check(m.timeline.order[0] == who, "%s: a rival goes first" % id)
		_done(m)
