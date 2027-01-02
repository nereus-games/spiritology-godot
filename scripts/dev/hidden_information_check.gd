## Headless check of what each side of an encounter sees (`encounter_sight.gd`): the abilities that
## trouble the players' screen (Tumult, Denial-Driven Fantasy, Anodyne Excess), and those that hide
## a weakness or a DEN from the other side, rivals deciding as if they did not know it.
##
## Run with: Godot --headless --path . res://scenes/dev/hidden_information_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const RivalTactics := preload("res://scripts/encounter/agents/rival_tactics.gd")
const TimelineEntry := preload("res://scripts/ui/encounter_timeline_entry.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const ABILITY_DIR := "res://data/abilities/"
## A long list, for the room it takes.
const MANY: Array[StringName] = [
	&"altruism",
	&"anti_stress",
	&"deflection",
	&"thermal_beam",
	&"hardening",
	&"caustic_wave",
	&"hyping_up",
	&"sad_song",
]

var _ui
var _m: EncounterManager


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1280, 720)
	_no_coal_vetch()
	await _check_tumult()
	await _check_tumult_ends()
	await _check_turn_order()
	await _check_turn_order_of_a_rival()
	await _check_rival_stats()
	await _check_rival_stats_of_a_rival()
	await _check_secret_marks()
	await _check_gaslit_by_a_rival()
	_check_log()
	_check_decisions()
	_check_sides()
	_check_durations()
	_check_counts()
	GameSession.reset()
	_finish()


# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------


## Anodyne Excess is given an energy: the doc has not chosen its own yet.
func _ability(id: StringName) -> AbilityData:
	var ability: AbilityData = load(ABILITY_DIR + "%s.tres" % id)
	if id == &"anodyne_excess":
		ability = ability.duplicate()
		ability.energy = GameEnums.Energy.TOXIC
	return ability


## An encounter on screen in the player's view, both rivals known, a character choosing.
func _open() -> void:
	GameSession.reset()
	GameSession.add_object(&"notice", 1)
	GameSession.add_ifp(&"kalilk", 10)
	GameSession.add_ifp(&"skorpis", 10)
	_ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(_ui)
	_ui.begin([&"ravbak", &"razel"], [&"kalilk", &"skorpis"], {}, [], 5)
	for i in 120:
		await get_tree().process_frame
		if _ui._acting_individual != null:
			break
	_m = _ui._manager
	_ui._debug_view = false
	_ui._apply_debug_view()
	_ui._refresh_timeline()
	await _settle()


func _close() -> void:
	_ui.queue_free()
	await _settle()


func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


## `who` plays the ability at once, outside its turn.
func _use(m: EncounterManager, who, id: StringName, targets: Array = []) -> void:
	m._resolve_ability(who, EncounterAction.use_ability(_ability(id), targets))


func _meditate(m: EncounterManager, who) -> void:
	m._resolve_action(who, EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [who]))


func _cells() -> Array:
	return _ui._timeline_row.get_children().filter(
		func(c): return c.has_meta("individual") and not c.is_queued_for_deletion()
	)


func _cell(who):
	for c in _cells():
		if c.get_meta("individual") == who:
			return c
	return null


func _row() -> Array:
	return _cells().map(func(c): return c.get_meta("individual"))


func _icon(who) -> String:
	return _cell(who)._weakness_icon.texture.resource_path


func _icon_of(energy: GameEnums.Energy) -> String:
	return TimelineEntry.WEAKNESS_ICONS[energy]


func _buttons(box: Node) -> Array:
	return box.get_children().filter(func(c): return c is Button and not c.is_queued_for_deletion())


func _on_screen(part: Control) -> bool:
	return Rect2(Vector2.ZERO, _ui.get_node("Root").size).grow(0.5).encloses(part.get_global_rect())


# --------------------------------------------------------------------------
# Tumult
# --------------------------------------------------------------------------


func _check_tumult() -> void:
	print("[Tumult: the screen upside down, and usable]")
	await _open()
	var who: EncounterIndividual = _ui._acting_individual
	who.ability_ids.assign(MANY)
	_ui._actions.show_actions(who, _m)
	var before: Array = _buttons(_ui._action_bar).map(func(b): return b.text)
	var middle: float = _ui.get_node("Root").size.y * 0.5
	_use(_m, who, &"tumult")
	_ui._actions.show_actions(who, _m)
	_ui._refresh_timeline()  # as the next turn does, in the same frame
	await _settle()
	var row: Rect2 = _ui._timeline_row.get_global_rect()
	_check(
		absf(row.get_center().x - _ui.get_node("Root").size.x * 0.5) < 1.0,
		"the turn order is still centred (%.0f)" % row.get_center().x
	)
	var bottom: Control = _ui.get_node("Root/Bottom")
	var corner: Control = _ui.get_node("Root/Corner")
	_check(bottom.get_global_rect().end.y < middle, "the choices are at the top")
	_check(_ui._timeline_row.global_position.y > middle, "the turn order is at the bottom")
	_check(corner.global_position.y > middle, "...with LOG and MENU")
	var after: Array = _buttons(_ui._action_bar).map(func(b): return b.text)
	before.reverse()
	_check(after == before, "the actions have traded places %s" % [after])
	_check_usable("the action bar", _buttons(_ui._action_bar))
	await _check_troubled_list(who)
	await _check_troubled_log(who)
	_ui._toggle_debug_view()
	_ui._actions.show_abilities(who, _m)
	await _settle()
	_check_usable("in the debug view, the abilities", _buttons(_ui._options))
	_check(
		_buttons(_ui._options).all(
			func(b): return b.get_global_rect().end.x <= _ui._log_panel.global_position.x
		),
		"...left of the docked log"
	)
	await _close()


func _check_usable(label: String, buttons: Array) -> void:
	_check(
		not buttons.is_empty() and buttons.all(func(b): return b.visible and _on_screen(b)),
		"%s: all on screen" % label
	)
	_check(_cells().all(func(c): return _on_screen(c)), "...and the portraits too")


func _check_troubled_list(who: EncounterIndividual) -> void:
	_ui._actions.show_abilities(who, _m)
	await _settle()
	_check_usable("a long list", _buttons(_ui._options) + _buttons(_ui._filters))
	var lowest: float = _buttons(_ui._options)[-1].get_global_rect().end.y
	var highest: float = _cells().map(func(c): return c.global_position.y).min()
	_check(lowest <= highest, "...clear of the portraits (%.0f, %.0f)" % [lowest, highest])
	var top: float = _ui._filters.global_position.y
	_ui._menu.set_description("a long description of an ability ".repeat(12))
	await _settle()
	_check(
		absf(_ui._filters.global_position.y - top) < 1.0,
		"a longer description moves nothing under the mouse"
	)
	var first: Button = _buttons(_ui._options)[0]
	first.grab_focus()
	await _press_key(KEY_DOWN)
	_check(
		get_viewport().gui_get_focus_owner() == _buttons(_ui._options)[1],
		"the keyboard goes down the list"
	)
	_check(_picked(first) == first, "the mouse finds what it points at")
	_ui._actions.show_actions(who, _m)
	await _settle()
	var meditate: Button = null
	for b in _buttons(_ui._action_bar):
		if b.text == tr("UI_ENCOUNTER_ACTION_MEDITATE").to_upper():
			meditate = b
	_check(_picked(meditate) == meditate, "...Meditate included, which ends it")


## What a click in the middle of `target` would reach.
func _picked(target: Control) -> Control:
	var motion := InputEventMouseMotion.new()
	motion.position = target.get_global_rect().get_center()
	motion.global_position = motion.position
	get_viewport().push_input(motion, true)
	return get_viewport().gui_get_hovered_control()


func _press_key(key: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.physical_keycode = key
		event.pressed = pressed
		get_viewport().push_input(event)
	await _settle()


func _check_troubled_log(who: EncounterIndividual) -> void:
	_ui._toggle_log()
	for list in [false, true]:
		if list:
			_ui._actions.show_abilities(who, _m)
		else:
			_ui._actions.show_actions(who, _m)
		await _settle()
		await _settle()
		var log_top: float = _ui._log_panel.global_position.y
		var end: float = _ui.get_node("Root/Bottom").get_global_rect().end.y
		_check(
			log_top >= end and _on_screen(_ui._log_panel),
			"the open log stays under the choices (%.0f, %.0f)" % [log_top, end]
		)
	_ui._toggle_log()


func _check_tumult_ends() -> void:
	print("[Tumult: until a player character Meditates]")
	await _open()
	var timeline_top: float = _ui._timeline_row.offset_top
	var order: Array = _ui.get_node("Root/Bottom").get_children()
	_use(_m, _m.rivals[0], &"tumult")
	_check(_ui._screen_troubled, "a rival's Tumult troubles the screen too: there is only one")
	_meditate(_m, _m.rivals[0])
	_check(_ui._screen_troubled, "its own Meditate does not end it")
	_meditate(_m, _m.players[1])
	_check(not _ui._screen_troubled, "either player character's does")
	_check(_ui._timeline_row.offset_top == timeline_top, "...and everything is back")
	_check(_ui.get_node("Root/Bottom").get_children() == order, "...in its order")
	_use(_m, _m.players[0], &"tumult")
	_m.ended.emit(&"victory")
	_check(not _ui._screen_troubled, "the encounter's end ends it")
	await _close()


# --------------------------------------------------------------------------
# Denial-Driven Fantasy
# --------------------------------------------------------------------------


func _check_turn_order() -> void:
	print("[Denial-Driven Fantasy: no turn order]")
	await _open()
	var who: EncounterIndividual = _m.players[0]
	var sides: Array = _m.all_players + _m.all_rivals
	_m.timeline.order.assign([sides[2], sides[1], sides[3], sides[0]])
	_ui._refresh_timeline()
	_check(_row() == _m.timeline.order, "the row is the turn order")
	who.override_weakness(GameEnums.Energy.CRYSTAL, null, EncounterIndividual.FOR_ENCOUNTER)
	_use(_m, who, &"denial_driven_fantasy")
	_check(_row() == sides, "then it is the duo and the rivals, as they came")
	# The row may slide from the order the players knew into the two groups; from then on, never.
	await get_tree().create_timer(1.0).timeout
	_m.timeline.order.reverse()
	_ui._refresh_timeline()
	_check(_row() == sides, "...whatever the order becomes")
	await _settle()
	_check(not _cells().any(func(c): return c.is_sliding()), "...and nothing slides to tell")
	_check(
		sides.all(func(i): return _icon(i) == TimelineEntry.ICON_UNKNOWN),
		"no weakness shows, which would tell the places"
	)
	for i in sides:
		var values := [_cell(i)._den_label.text, _cell(i)._eth_label.text]
		_check(values == [str(i.den), str(i.eth)], "%s: DEN and ETH still do" % i.display_name())
	who.ability_ids.assign([&"anti_stress"])
	_ui._actions.show_abilities(who, _m)
	var option: Button = _buttons(_ui._options)[0]
	option.grab_focus()
	_check(option.icon == null, "a Variable ability does not show its user's weakness")
	_check(not _ui._description.text.contains(tr("TERM_ENERGY_CRYSTAL")), "...nor say it")
	_ui._actions.show_actions(who, _m)
	_meditate(_m, _m.players[1])
	_check(_row() == sides, "the teammate's Meditate changes nothing")
	_meditate(_m, who)
	_check(_row() == _m.timeline.order, "the user's brings the order back")
	_check(_icon(who) == _icon_of(GameEnums.Energy.CRYSTAL), "...with the weaknesses")
	await _close()


func _check_turn_order_of_a_rival() -> void:
	print("[...used by a rival, which alone loses sight of it]")
	await _open()
	var rival: EncounterIndividual = _m.rivals[0]
	rival.override_weakness(GameEnums.Energy.CRYSTAL)
	_use(_m, rival, &"denial_driven_fantasy")
	_check(_row() == _m.timeline.order, "the players still see the turn order")
	_check(not _m.sight.sees_order(false), "the rivals do not")
	await _close()


# --------------------------------------------------------------------------
# Anodyne Excess
# --------------------------------------------------------------------------


func _check_rival_stats() -> void:
	print("[Anodyne Excess: no DEN nor ETH of the rivals]")
	await _open()
	var who: EncounterIndividual = _m.players[0]
	var struck: EncounterIndividual = _m.rivals[0]
	var spared: EncounterIndividual = _m.rivals[1]
	var always := EncounterIndividual.FOR_ENCOUNTER
	who.override_weakness(GameEnums.Energy.TOXIC, null, always)
	_check(_ui._target_label(struck).contains("DEN"), "a known rival's DEN is in the lists")
	_use(_m, who, &"anodyne_excess")
	struck.override_weakness(GameEnums.Energy.TOXIC, null, always)
	spared.override_weakness(GameEnums.Energy.HEAT, null, always)
	_ui._refresh_timeline()
	for rival in [struck, spared]:
		_check(
			_cell(rival)._den_label.text == "" and _cell(rival)._eth_label.text == "",
			"%s: neither shows" % rival.display_name()
		)
		_check(not _ui._target_label(rival).contains("DEN"), "...nor in the lists of targets")
	_check(_icon(struck) == _icon_of(GameEnums.Energy.TOXIC), "a weakness to its energy shows")
	_check(_icon(spared) == TimelineEntry.ICON_UNKNOWN, "another does not")
	spared.override_weakness(GameEnums.Energy.NONE, null, always)
	_ui._refresh_timeline()
	_check(_icon(spared) == TimelineEntry.ICON_UNKNOWN, "...nor does having none")
	_check(_cell(who)._den_label.text != "", "the duo's values still show")
	_check(_ui._target_label(who).contains("DEN"), "...in the lists too")
	spared.eth = 23
	_ui._log.clear()
	_meditate(_m, spared)
	_check(not _ui._log.get_parsed_text().contains("23"), "a rival's Meditate does not log its ETH")
	_check(_cell(struck)._den_label.text == "", "...nor end anything")
	_meditate(_m, who)
	_check(
		_cell(struck)._den_label.text == str(struck.den) and _cell(struck)._eth_label.text != "",
		"the user's Meditate ends it"
	)
	await _close()


func _check_rival_stats_of_a_rival() -> void:
	print("[...used by a rival, which alone loses sight of the duo's]")
	await _open()
	var rival: EncounterIndividual = _m.rivals[0]
	var who: EncounterIndividual = _m.players[0]
	_use(_m, rival, &"anodyne_excess")
	_check(
		_cell(rival)._den_label.text == str(rival.den) and _cell(who)._den_label.text != "",
		"the players see what they saw"
	)
	_check(not _m.sight.sees_den(false, who), "the rivals do not see the duo's DEN")
	_check(_cell(who)._den_mark.visible, "...and the duo's portraits say so")
	_check(not _cell(rival)._den_mark.visible, "...theirs carry no mark")
	await _close()


# --------------------------------------------------------------------------
# What is hidden from one side
# --------------------------------------------------------------------------


func _check_secret_marks() -> void:
	print("[what the rivals cannot see of the duo]")
	await _open()
	var who: EncounterIndividual = _m.players[0]
	var mate: EncounterIndividual = _m.players[1]
	who.override_weakness(GameEnums.Energy.HEAT, null, EncounterIndividual.FOR_ENCOUNTER)
	_ui._refresh_timeline()
	_check(
		not _cell(who)._den_mark.visible and not _cell(who)._weakness_mark.visible,
		"nothing is marked at first"
	)
	_use(_m, who, &"gray_gray")
	_check(_icon(who) == _icon_of(GameEnums.Energy.HEAT), "the players still see the weakness")
	_check(_cell(who)._den_label.text == str(who.den), "...and the DEN")
	_check(
		_cell(who)._den_mark.visible and _cell(who)._weakness_mark.visible,
		"...both marked as secret"
	)
	_check(not _cell(mate)._weakness_mark.visible, "the teammate's are not")
	var rival: EncounterIndividual = _m.rivals[0]
	_use(_m, mate, &"gaslighting", [rival])
	_check(
		_m.rivals.any(func(r): return r.concealed.has("weakness:rivals")),
		"a rival may not see its own side's weakness"
	)
	_check(
		_m.rivals.all(func(r): return not _cell(r)._weakness_mark.visible),
		"...and only the duo's cells carry the mark"
	)
	_use(_m, rival, &"gray_gray")
	_check(
		_icon(rival) == TimelineEntry.ICON_UNKNOWN and _cell(rival)._den_label.text == "",
		"a rival's Gray-Gray hides its own from the players"
	)
	_check(_cell(rival)._eth_label.text != "", "...not its ETH")
	_check(not _ui._target_label(rival).contains("DEN"), "...nor leaves the DEN in the lists")
	_check(not _cell(rival)._weakness_mark.visible, "...with no mark: the players just do not know")
	await _close()


func _check_gaslit_by_a_rival() -> void:
	print("[a rival's Gaslighting]")
	await _open()
	var rival: EncounterIndividual = _m.rivals[0]
	_use(_m, rival, &"gaslighting", [_m.players[0]])
	var gaslit: Array = _m.players.filter(func(p): return p.concealed.has("weakness:players"))
	_check(gaslit.size() == 1, "its rivals, the players, no longer see one of their own")
	if gaslit.size() == 1:
		_check(_icon(gaslit[0]) == TimelineEntry.ICON_UNKNOWN, "...on screen")
		_check(not _cell(gaslit[0])._weakness_mark.visible, "...which is no secret to the rivals")
	_check(_icon(_m.rivals[1]) == TimelineEntry.ICON_UNKNOWN, "nor its teammate's")
	await _close()


func _check_log() -> void:
	print("[the log does not tell either]")
	var m := _encounter()
	var rival: EncounterIndividual = m.rivals[0]
	var lines: Array = []
	m.turn_taken.connect(func(_w, _a, l): lines.append_array(Array(l)))
	# Both outcomes of its coin: no weakness, or its own back.
	for i in 12:
		_use(m, rival, &"r_ejection")
	var changed := tr("LOG_WEAKNESS_CHANGED") % rival.display_name()
	_check(lines.count(changed) == 12, "a hidden weakness changes, without a word on what")
	lines.clear()
	var who: EncounterIndividual = m.players[0]
	for i in 12:
		_use(m, who, &"r_ejection")
	_check(
		lines.has(tr("LOG_WEAKNESS_RESET") % who.display_name()),
		"a character's own is told in full"
	)
	m.object_provider = func(id): return load("res://data/objects/%s.tres" % id)
	var gift := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [rival])
	gift.object_id = &"rune_stone"
	for hidden in [false, true]:
		if hidden:
			rival.conceal("den", true)
		rival.den = 37
		lines.clear()
		m._resolve_action(who, gift)
		_check(
			not lines.is_empty() and "".join(lines).contains("37") != hidden,
			"a stone given to a rival %s its DEN" % ("does not tell" if hidden else "tells")
		)
	m.free()


## Two characters against two rivals, with no screen.
func _encounter() -> EncounterManager:
	var players: Array = [&"ravbak", &"razel"].map(
		func(id): return EncounterManager.make_individual(id, true)
	)
	var rivals: Array = [&"kalilk", &"skorpis"].map(
		func(id): return EncounterManager.make_individual(id, false)
	)
	var m := EncounterManager.new()
	m.setup(players, rivals, 5)
	m.timeline.order = players + rivals
	m.round_number = 2
	m.history.begin_round(2)  # some abilities are not for the first turn
	return m


func _check_decisions() -> void:
	print("[a rival decides without what it cannot see]")
	var always := EncounterIndividual.FOR_ENCOUNTER
	for hiding in ["gray_gray", "anodyne_excess", "denial_driven_fantasy"]:
		var m := _encounter()
		var rival: EncounterIndividual = m.rivals[0]
		var target: EncounterIndividual = m.players[0]
		var hit := _ability(&"thermal_beam")
		rival.override_weakness(GameEnums.Energy.ARCANE, null, always)
		target.override_weakness(GameEnums.Energy.CRYSTAL, null, always)
		var plain := RivalTactics.ability_score(rival, hit, target, m)
		target.override_weakness(hit.energy, null, always)
		var exposed := RivalTactics.ability_score(rival, hit, target, m)
		target.den = 1
		var finishing := RivalTactics.ability_score(rival, hit, target, m)
		_check(
			exposed > plain and finishing > exposed,
			"in sight, a weakness and a low DEN count (%.2f, %.2f)" % [exposed, finishing]
		)
		_use(m, target if hiding == "gray_gray" else rival, StringName(hiding))
		target.override_weakness(hit.energy, null, always)  # Anodyne Excess may have changed it
		target.den = target.max_den
		_check(
			is_equal_approx(RivalTactics.ability_score(rival, hit, target, m), plain),
			"%s: the weakness no longer does" % hiding
		)
		target.den = 1
		var low := RivalTactics.ability_score(rival, hit, target, m)
		var den_hidden: bool = hiding != "denial_driven_fantasy"
		_check(
			is_equal_approx(low, plain) == den_hidden,
			"...the DEN %s" % ("neither" if den_hidden else "still does")
		)
		m.free()


func _check_sides() -> void:
	print("[hidden from the user's rivals, whoever it is]")
	var m := _encounter()
	_use(m, m.players[0], &"emotional_blackmail", [m.rivals[0]])
	for p in m.players:
		var w: GameEnums.Energy = m._weakness_now(p)
		_check(
			m.sight.hides_weakness(false, p, w) and not m.sight.hides_weakness(true, p, w),
			"Emotional Blackmail: %s's, from the rivals alone" % p.display_name()
		)
	_use(m, m.players[0], &"gaslighting", [m.rivals[0]])
	var foes: Array = m.rivals.filter(func(r): return r.concealed.has("weakness:rivals"))
	_check(foes.size() == 1, "Gaslighting: a rival's own, from the rivals")
	_check(
		foes.all(func(r): return m.sight.sees_weakness(true, r, m._weakness_now(r))),
		"...and the players see it"
	)
	m.free()


func _check_durations() -> void:
	print("[how long]")
	var always := ["reappraisal", "r_ejection", "gray_gray"]
	for id in always + ["gaslighting", "emotional_blackmail"]:
		var m := _encounter()
		var who: EncounterIndividual = m.players[0]
		_use(m, who, StringName(id), [m.rivals[0]] if not always.has(id) else [])
		var hidden := func() -> bool:
			return (m.players + m.rivals).any(func(i): return not i.concealed.is_empty())
		_check(hidden.call(), "%s hides a weakness" % id)
		EncounterManager.Recurring.end_round(m)
		_check(hidden.call() == always.has(id), "...past the end of the round: %s" % hidden.call())
		for i in m.players + m.rivals:
			i.on_turn_start(who)
		_check(
			hidden.call() == (id == "gray_gray"), "...past the user's next turn: %s" % hidden.call()
		)
		m.free()


# --------------------------------------------------------------------------
# The abilities that count what is hidden
# --------------------------------------------------------------------------


func _check_counts() -> void:
	print("[what the abilities count as hidden]")
	var always := EncounterIndividual.FOR_ENCOUNTER
	var m := _encounter()
	var who: EncounterIndividual = m.players[0]
	var everyone: Array = m.players + m.rivals
	for i in everyone:
		i.override_weakness(GameEnums.Energy.HEAT, null, always)
	var gained := func() -> int:
		who.eth = 10
		_execute(m, who, &"denial_driven_fantasy")
		return who.eth - 10
	_check(gained.call() == 0, "Denial-Driven Fantasy: nothing, when all share one weakness")
	m.players[1].conceal("weakness", false, null, always)
	_check(gained.call() == 0, "...a teammate's, hidden from the rivals, is not hidden from it")
	m.rivals[0].conceal("weakness", true, null, always)
	var tier := BalanceData.current().damage(&"small")
	_check(gained.call() == tier, "...a rival's hidden from the players is")

	# Gaslighting hides two more: one from each side, chosen at random.
	for i in everyone:
		i.concealed.clear()
	var target: EncounterIndividual = m.rivals[1]
	target.max_den = 500
	target.den = 500
	var taken := func() -> int:
		for i in everyone:
			i.concealed.erase("weakness:rivals")
		target.den = 500
		_execute(m, who, &"gaslighting", [target])
		return 500 - target.den
	m.rng.seed = 3
	var two: int = taken.call()
	for i in everyone:
		i.conceal("weakness", true, null, always)
	m.rng.seed = 3
	_check(two > 0 and taken.call() == two, "Gaslighting: what the players cannot see adds nothing")
	m.free()

	m = _encounter()
	who = m.players[0]
	who.override_weakness(GameEnums.Energy.HEAT, null, always)
	var restored := func() -> int:
		who.eth = 10
		_execute(m, who, &"shadow_work")
		return who.eth - 10
	_check(restored.call() == 0, "Shadow Work: no ETH for a weakness in sight")
	who.conceal("weakness", true, null, always)
	_check(restored.call() == 0, "...nor for one hidden from the players")
	who.conceal("weakness", false, null, always)
	_check(restored.call() > 0, "...but for one hidden from the rivals")
	m.free()


## The effect alone: no cost, no log, no spent use.
func _execute(m: EncounterManager, who, id: StringName, targets: Array = []) -> void:
	var ctx: EncounterContext = m._make_context(who, _ability(id), targets)
	EffectCatalog.script_for(_ability(id)).execute(ctx)
