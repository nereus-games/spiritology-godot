## Headless check of what abilities do to the actions an individual may take (`action_rules.gd`):
## restrictions and bans enforced and timed, the automatic choice never picking what they forbid,
## a forbidden action refused, the menu greying it and offering "…" when nothing is left, actions
## lost and regained, a forced Talk, the examined rival's reaction, disarray turning an action into
## Use Object, and the info bonus of two sources running out each on its own.
##
## Run with: Godot --headless --path . res://scenes/dev/action_rules_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const AfflictionState := preload("res://scripts/exploration/mechanisms/affliction_state.gd")
const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const ABILITY_DIR := "res://data/abilities/"
const SEED := 20261203

const K := EncounterAction.Kind


## Plays queued actions, then passes; counts how often it was asked.
class Scripted:
	extends "res://scripts/encounter/agents/encounter_agent.gd"
	var queued: Array = []
	var asked := 0

	func decide(individual: EncounterIndividual, _manager: EncounterManager) -> EncounterAction:
		asked += 1
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	GameSession.reset()
	await _check_restriction_timed_and_obeyed()
	await _check_refused()
	await _check_ban_until_meditate()
	await _check_nothing_left()
	await _check_lost_and_regained()
	await _check_forced_talk()
	await _check_examine_reaction()
	await _check_disarray_object()
	_check_examine_bonus_sources()
	_check_durations()
	await _check_menu()
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## Two player characters, scripted, and one rival, kalilk, ravbak and fliritus in that order.
## The rival keeps the AutoAgent unless the caller scripts it. The caller frees the manager.
func _field(seed := SEED) -> Dictionary:
	var p1 := EncounterManager.make_individual(&"kalilk", true)
	var p2 := EncounterManager.make_individual(&"fliritus", true)
	var r := EncounterManager.make_individual(&"ravbak", false)
	var m := EncounterManager.new()
	m.setup([p1, p2], [r], seed)
	m.timeline.order = [p1, p2, r]
	var a1 := Scripted.new()
	var a2 := Scripted.new()
	m.set_agent(p1, a1)
	m.set_agent(p2, a2)
	return {"m": m, "p1": p1, "p2": p2, "r": r, "a1": a1, "a2": a2}


func _ability(id: StringName) -> AbilityData:
	return load(ABILITY_DIR + "%s.tres" % id)


## `user` uses ability `id` on `targets` outside any turn, as an effect would; returns the context.
func _apply(m: EncounterManager, user, id: StringName, targets: Array) -> EncounterContext:
	var ctx: EncounterContext = m._make_context(user, _ability(id), targets)
	EffectCatalog.script_for(ctx.ability).execute(ctx)
	return ctx


## Every action resolved, as [who, action, lines].
func _record(m: EncounterManager) -> Array:
	var out: Array = []
	m.turn_taken.connect(func(who, action, lines): out.append([who, action, Array(lines)]))
	return out


func _of(turns: Array, who) -> Array:
	var out: Array = []
	for t in turns:
		if t[0] == who:
			out.append(t[1])
	return out


## Whether the log holds a line of `key`, recognised by the longest piece of its text between
## two placeholders.
func _logged(m: EncounterManager, key: String) -> bool:
	var pieces := _tr(key).split("%")
	var longest := pieces[0]
	for i in range(1, pieces.size()):
		var piece := pieces[i].substr(1)
		if piece.length() > longest.length():
			longest = piece
	for line in m.encounter_log:
		if line.contains(longest):
			return true
	return false


func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))


# --------------------------------------------------------------------------
# Restrictions and bans
# --------------------------------------------------------------------------


## Prohibition: "can only use Meditate next turn" — the rival Meditates on its next turn, and is
## free again on the one after.
func _check_restriction_timed_and_obeyed() -> void:
	print("[a restriction, for the target's next turn]")
	var f := _field()
	var m: EncounterManager = f.m
	_apply(m, f.p1, &"prohibition", [f.r])
	_check(
		not ActionRules.allows(f.r, K.TALK) and ActionRules.allows(f.r, K.MEDITATE),
		"the rival may only Meditate"
	)
	var turns := _record(m)
	await m.run(1)
	var played := _of(turns, f.r)
	_check(
		played.size() == 1 and played[0].kind == K.MEDITATE,
		"its automatic choice is Meditate (%s)" % [played.map(func(a): return a.label())]
	)
	_check(not f.r.action_rules.is_empty(), "...the rule lasts through that turn")
	m._start_turn_of(f.r)
	_check(f.r.action_rules.is_empty(), "...and runs out as its next turn begins")
	m.free()

	# Spirit Searching: Talk, Examine and Meditate only, for the rest of the encounter. Ten rounds
	# and never an ability.
	f = _field()
	m = f.m
	_apply(m, f.p1, &"spirit_searching", [f.r])
	turns = _record(m)
	await m.run(10)
	var abilities := _of(turns, f.r).filter(func(a): return a.kind == K.ABILITY)
	_check(
		_of(turns, f.r).size() == 10 and abilities.is_empty(),
		"Spirit Searching: no ability in ten rounds (%d)" % abilities.size()
	)
	_check(not f.r.action_rules.is_empty(), "...and the rule is still there")
	m.free()


## An action submitted against a rule is refused, and the turn is lost.
func _check_refused() -> void:
	print("[a forbidden action is refused]")
	var f := _field()
	var m: EncounterManager = f.m
	m.set_agent(f.r, Scripted.new())
	_apply(m, f.r, &"prohibition", [f.p1])
	f.a1.queued = [EncounterAction.of_kind(K.TALK, [f.r])]
	var turns := _record(m)
	await m.run(1)
	var mine: Array = turns.filter(func(t): return t[0] == f.p1)
	var refused := _tr("LOG_ACTION_REFUSED") % _tr("UI_ENCOUNTER_ACTION_TALK")
	_check(
		mine.size() == 1 and mine[0][1].kind == K.PASS and mine[0][2].has(refused),
		"Talk under 'only Meditate' becomes a lost turn, and the log says why"
	)
	_check(not m.action_allowed(f.p1, EncounterAction.of_kind(K.TALK, [f.r])), "...as asked")
	m.free()


## Numbing Secret: no Talk and no Heat ability, until the rival Meditates.
func _check_ban_until_meditate() -> void:
	print("[a ban, until the target Meditates]")
	var f := _field()
	var m: EncounterManager = f.m
	var rival_agent := Scripted.new()
	m.set_agent(f.r, rival_agent)
	_apply(m, f.p1, &"numbing_secret", [f.r])
	_check(
		not ActionRules.allows(f.r, K.TALK) and ActionRules.allows(f.r, K.MEDITATE),
		"Talk is banned, Meditate is not"
	)
	var heat: Array = m.usable_abilities(f.r).filter(
		func(a): return m.ability_energy(a) == GameEnums.Energy.HEAT
	)
	_check(heat.is_empty(), "no Heat ability is playable")
	m._start_turn_of(f.r)
	m._start_turn_of(f.r)
	_check(not ActionRules.allows(f.r, K.TALK), "turns go by and the ban stays")
	rival_agent.queued = [EncounterAction.of_kind(K.MEDITATE, [f.r])]
	await m.run(1)
	_check(ActionRules.allows(f.r, K.TALK) and f.r.action_rules.is_empty(), "Meditating lifts it")
	_check(_logged(m, "LOG_BANS_LIFTED_BY_MEDITATE"), "...and the log says so")
	m.free()


## Every action forbidden: the automatic choice is the "…".
func _check_nothing_left() -> void:
	print("[nothing left: the '…']")
	var f := _field()
	var m: EncounterManager = f.m
	var rule := ActionRules.Rule.new()
	rule.ban = true
	rule.kinds = [K.ABILITY, K.TALK, K.EXAMINE, K.MEDITATE, K.USE_OBJECT]
	ActionRules.add(f.r, rule, null, EncounterIndividual.FOR_ENCOUNTER)
	var turns := _record(m)
	await m.run(2)
	var played := _of(turns, f.r)
	_check(
		played.size() == 2 and played.all(func(a): return a.kind == K.PASS),
		"the rival passes, turn after turn"
	)
	# A player character played headless as well.
	var p := _field()
	p.m._agents.erase(p.p1)
	ActionRules.add(p.p1, rule, null, EncounterIndividual.FOR_ENCOUNTER)
	var action: EncounterAction = p.m.default_agent.decide(p.p1, p.m)
	_check(action.kind == K.PASS, "...and so does a player character played automatically")
	m.free()
	p.m.free()


# --------------------------------------------------------------------------
# Losing and regaining actions
# --------------------------------------------------------------------------


func _check_lost_and_regained() -> void:
	print("[losing and regaining actions]")
	var f := _field()
	var m: EncounterManager = f.m
	m.set_agent(f.r, Scripted.new())
	var ctx := _apply(m, f.p1, &"hypnotize", [f.r])
	_check(f.r.pending_lost_actions == 1, "Hypnotize: one action to lose")
	_check(
		Array(ctx.log_lines).has(_tr("LOG_ACTION_LOST") % f.r.display_name()),
		"...announced as what will happen"
	)
	m._start_turn_of(f.r)
	var lost: Array = []
	for rule in f.r.action_rules.values():
		if rule.lost:
			lost.append_array(rule.kinds)
	_check(lost.size() == 1 and f.r.pending_lost_actions == 0, "drawn as its turn begins: one kind")
	_check(lost.size() == 1 and not ActionRules.allows_kind(f.r, lost[0]), "...forbidden this turn")
	_check(_logged(m, "LOG_ACTIONS_LOST_NOW"), "...and the log names it")
	m._start_turn_of(f.r)
	_check(f.r.action_rules.is_empty(), "back the turn after")

	# Regaining: a pending loss first, then everything with Placebo Sprinkle's "all".
	_apply(m, f.p1, &"overthrow", [f.r])
	ctx = m._make_context(f.r, _ability(&"anomaly"), [])
	ctx.recover_actions(f.r, 1)
	_check(f.r.pending_lost_actions == 0, "regaining one action cancels the one to lose")
	_apply(m, f.p1, &"spirit_searching", [f.r])
	ctx.recover_actions(f.r, 1)
	_check(not f.r.action_rules.is_empty(), "...but one action does not lift a restriction")
	ctx.recover_actions(f.r, ctx.ALL_ACTIONS)
	_check(f.r.action_rules.is_empty(), "all of them lifts every rule")
	ctx.recover_actions(f.r, 1)
	_check(
		Array(ctx.log_lines).has(_tr("LOG_NO_ACTION_TO_REGAIN") % f.r.display_name()),
		"nothing to regain is said as such"
	)
	m.free()


# --------------------------------------------------------------------------
# Forced Talk
# --------------------------------------------------------------------------


func _check_forced_talk() -> void:
	print("[forced to Talk]")
	# Role Model on a rival played automatically: it Talks to the user.
	var f := _field()
	var m: EncounterManager = f.m
	_apply(m, f.p2, &"role_model", [])
	var turns := _record(m)
	await m.run(1)
	var played := _of(turns, f.r)
	_check(
		played.size() == 1 and played[0].kind == K.TALK and played[0].targets == [f.p2],
		"the rival's next action is a Talk to whoever forced it"
	)
	_check(_logged(m, "LOG_TALK_FORCED"), "...announced")
	_check(not f.r.forced_talk, "...and spent")
	m.free()

	# A player character is not even asked, and Talks even where a rule forbids it (Giving the
	# Floor restricts everyone to Fluid abilities and forces a Talk at once).
	f = _field()
	m = f.m
	m.set_agent(f.r, Scripted.new())
	_apply(m, f.r, &"giving_the_floor", [f.p1])
	f.a1.queued = [EncounterAction.of_kind(K.MEDITATE, [f.p1])]
	turns = _record(m)
	await m.run(1)
	played = _of(turns, f.p1)
	_check(
		played.size() == 1 and played[0].kind == K.TALK and played[0].targets == [f.r],
		"a player character Talks to the rival that forced it"
	)
	_check(f.a1.asked == 0, "...without its agent being asked")
	m.free()


# --------------------------------------------------------------------------
# The examined rival's reaction
# --------------------------------------------------------------------------


func _check_examine_reaction() -> void:
	print("[the examined rival reacts]")
	var balance := BalanceData.current()
	var own := balance.examine_reaction_chance
	balance.examine_reaction_chance = 1.0
	var reactions := 0
	var aimed := true
	var in_place := true
	for i in 8:
		var f := _field(SEED + i)
		var m: EncounterManager = f.m
		f.a1.queued = [EncounterAction.of_kind(K.EXAMINE, [f.r])]
		var turns := _record(m)
		await m.run(1)
		var played := _of(turns, f.r)
		if _logged(m, "LOG_EXAMINE_REACTION"):
			reactions += 1
			aimed = aimed and played[0].targets == [f.p1]
			aimed = aimed and played[0].kind in [K.TALK, K.ABILITY]
			in_place = in_place and played.size() == 1
		m.free()
	_check(reactions == 8, "at a chance of 1, the rival always reacts (%d/8)" % reactions)
	_check(aimed, "...with a Talk or an ability on the examiner")
	_check(in_place, "...on its own turn, in place of its action: no turn more")

	# A rival whose turn came before the Examine reacts on its turn of the next round.
	var f := _field()
	f.m.timeline.order = [f.r, f.p1, f.p2]
	f.a1.queued = [EncounterAction.of_kind(K.EXAMINE, [f.r])]
	var turns := _record(f.m)
	var reacted_in := []
	f.m.line_noted.connect(
		func(line):
			if line.contains(_tr("LOG_EXAMINE_REACTION").split("%")[1].substr(1)):
				reacted_in.append(f.m.round_number)
	)
	await f.m.run(2)
	var played := _of(turns, f.r)
	_check(
		reacted_in == [2] and played.size() == 2,
		(
			"a rival that had already played reacts on its next turn, one turn a round (%s)"
			% [reacted_in]
		)
	)
	_check(played.size() == 2 and played[1].targets == [f.p1], "...aimed at the examiner")
	f.m.free()

	balance.examine_reaction_chance = 0.0
	f = _field()
	f.a1.queued = [EncounterAction.of_kind(K.EXAMINE, [f.r])]
	turns = _record(f.m)
	await f.m.run(1)
	_check(
		not _logged(f.m, "LOG_EXAMINE_REACTION") and _of(turns, f.r).size() == 1,
		"at a chance of 0, never"
	)
	f.m.free()

	# A rival examining a player character draws no reaction.
	balance.examine_reaction_chance = 1.0
	f = _field()
	var rival_agent := Scripted.new()
	rival_agent.queued = [EncounterAction.of_kind(K.EXAMINE, [f.p1])]
	f.m.set_agent(f.r, rival_agent)
	await f.m.run(1)
	_check(not _logged(f.m, "LOG_EXAMINE_REACTION"), "only a player character's Examine")
	f.m.free()
	balance.examine_reaction_chance = own


# --------------------------------------------------------------------------
# Disarray: Use Object among the swaps
# --------------------------------------------------------------------------


func _check_disarray_object() -> void:
	print("[disarray may turn an action into Use Object]")
	var used: Array = []
	var bad := 0
	for i in 24:
		var f := _field(SEED + i)
		var m: EncounterManager = f.m
		m.set_agent(f.r, Scripted.new())
		m.inventory_view = func() -> Dictionary: return {&"smoke_bomb": 2, &"rune_stone": 1}
		m.object_provider = func(id): return GameData.object(id)
		var aff := AfflictionState.new(1)
		var queue: Array[bool] = [true]
		aff._disarray_queue = queue
		f.p1.affliction = aff
		f.a1.queued = [EncounterAction.of_kind(K.MEDITATE, [f.p1])]
		var turns := _record(m)
		await m.run(1)
		for a in _of(turns, f.p1):
			if a.kind == K.USE_OBJECT:
				used.append(a)
				if a.object_id != &"rune_stone" or not (a.targets[0] in [f.p1, f.p2]):
					bad += 1
		m.free()
	_check(not used.is_empty(), "some stumbles end in Use Object (%d/24)" % used.size())
	_check(bad == 0, "...of an object the players own, on their own side, never a smoke bomb")

	# No inventory to read: never.
	var none := 0
	for i in 24:
		var f := _field(SEED + i)
		f.m.set_agent(f.r, Scripted.new())
		var aff := AfflictionState.new(1)
		var queue: Array[bool] = [true]
		aff._disarray_queue = queue
		f.p1.affliction = aff
		f.a1.queued = [EncounterAction.of_kind(K.MEDITATE, [f.p1])]
		var turns := _record(f.m)
		await f.m.run(1)
		none += _of(turns, f.p1).filter(func(a): return a.kind == K.USE_OBJECT).size()
		f.m.free()
	_check(none == 0, "without an inventory, never")

	# A stumble never lands on a forbidden action.
	var forbidden := 0
	for i in 24:
		var f := _field(SEED + i)
		f.m.set_agent(f.r, Scripted.new())
		var rule := ActionRules.Rule.new()
		rule.ban = true
		rule.kinds = [K.ABILITY, K.TALK, K.EXAMINE, K.USE_OBJECT]
		ActionRules.add(f.p1, rule, null, EncounterIndividual.FOR_ENCOUNTER)
		var aff := AfflictionState.new(1)
		var queue: Array[bool] = [true]
		aff._disarray_queue = queue
		f.p1.affliction = aff
		f.a1.queued = [EncounterAction.of_kind(K.MEDITATE, [f.p1])]
		var turns := _record(f.m)
		await f.m.run(1)
		forbidden += _of(turns, f.p1).filter(func(a): return a.kind != K.MEDITATE).size()
		f.m.free()
	_check(forbidden == 0, "...nor on a forbidden action (%d)" % forbidden)


# --------------------------------------------------------------------------
# Timers
# --------------------------------------------------------------------------


## Two sources of info bonus, two timers.
func _check_examine_bonus_sources() -> void:
	print("[two info bonus sources expire on their own]")
	var a := EncounterManager.make_individual(&"kalilk", true)
	var b := EncounterManager.make_individual(&"ravbak", false)
	var c := EncounterManager.make_individual(&"fliritus", true)
	c.grant_examine_bonus_points(2, a)
	c.grant_examine_bonus_points(3, b, 2)
	_check(c.examine_bonus_points == 5, "they add up (%d)" % c.examine_bonus_points)
	c.on_turn_start(a)
	_check(c.examine_bonus_points == 3, "the first runs out alone (%d)" % c.examine_bonus_points)
	c.on_turn_start(b)
	_check(c.examine_bonus_points == 3, "the second is still there after one turn of its anchor")
	c.on_turn_start(b)
	_check(c.examine_bonus_points == 0, "...and runs out after two")


## How long each kind of rule lasts.
func _check_durations() -> void:
	print("[durations]")
	var f := _field()
	var m: EncounterManager = f.m
	# Dark Gambit: "this turn" — until the user's next turn.
	_apply(m, f.p1, &"dark_gambit", [f.r])
	_check(
		not ActionRules.allows(f.p2, K.TALK) and ActionRules.allows(f.p2, K.EXAMINE),
		"Dark Gambit: Examine, not Talk"
	)
	m._start_turn_of(f.p2)
	m._start_turn_of(f.r)
	_check(not ActionRules.allows(f.p2, K.TALK), "...still so on the teammate's own turn")
	m._start_turn_of(f.p1)
	_check(ActionRules.allows(f.p2, K.TALK), "...over once the user's next turn begins")

	# Parasiting: a quarter of the abilities, rounded up, for the encounter, not cumulative.
	var pool: Array = m._make_context(f.p1, null, []).encounter_ability_ids(f.r)
	_apply(m, f.p1, &"parasiting", [f.r])
	_apply(m, f.p1, &"parasiting", [f.r])
	_check(
		f.r.action_rules.size() == 1, "Parasiting twice: one rule (%d)" % f.r.action_rules.size()
	)
	var kept: Array = f.r.action_rules.values()[0].ability_ids
	_check(
		kept.size() == ceili(pool.size() / 4.0),
		"...keeping %d of %d abilities" % [kept.size(), pool.size()]
	)
	var playable := 0
	for aid in pool:
		if ActionRules.allows(f.r, K.ABILITY, _ability(aid), _ability(aid).energy):
			playable += 1
	_check(playable == kept.size(), "...and only those are allowed")
	_check(
		ActionRules.allows(f.r, K.TALK) and ActionRules.allows(f.r, K.MEDITATE),
		"...base actions untouched"
	)
	f.r.action_rules.clear()

	# Litmus Test: the last two abilities used, banned for good.
	var hyping := EncounterAction.use_ability(_ability(&"hyping_up"), [f.r])
	var squall := EncounterAction.use_ability(_ability(&"squall"), [f.p1])
	m.history.record_turn(f.r, hyping, 0, GameEnums.Energy.NONE)
	m.history.record_turn(f.r, squall, 0, GameEnums.Energy.NONE)
	_apply(m, f.p1, &"litmus_test", [f.r])
	_check(
		(
			not ActionRules.allows(f.r, K.ABILITY, hyping.ability, hyping.ability.energy)
			and not ActionRules.allows(f.r, K.ABILITY, squall.ability, squall.ability.energy)
		),
		"Litmus Test bans the two last abilities"
	)
	for _i in 5:
		m._start_turn_of(f.r)
	_check(not f.r.action_rules.is_empty(), "...for the rest of the encounter")
	m.free()


# --------------------------------------------------------------------------
# The menu
# --------------------------------------------------------------------------


func _check_menu() -> void:
	print("[the menu greys what is forbidden]")
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin([&"ravbak", &"razel"], [&"kalilk", &"skorpis"], {}, [], 5)
	var who: EncounterIndividual = null
	for i in 120:
		if ui._acting_individual != null and ui._action_bar.visible:
			who = ui._acting_individual
			break
		await get_tree().process_frame
	_check(who != null, "a player character is asked to choose")
	if who == null:
		ui.queue_free()
		return
	var manager: EncounterManager = ui._manager
	var only := ActionRules.from_keys(["UI_ENCOUNTER_ACTION_MEDITATE"], false)
	var key := ActionRules.add(who, only, null, EncounterIndividual.FOR_ENCOUNTER)
	ui._actions.show_actions(who, manager)
	var talk := _bar_button(ui, "UI_ENCOUNTER_ACTION_TALK")
	var meditate := _bar_button(ui, "UI_ENCOUNTER_ACTION_MEDITATE")
	_check(talk != null and talk.disabled, "'only Meditate': Talk is greyed, not hidden")
	_check(meditate != null and not meditate.disabled, "...Meditate is not")
	_check(_bar_button(ui, "UI_ENCOUNTER_ACTION_PASS") == null, "...and there is no '…'")
	var ban := ActionRules.Rule.new()
	ban.ban = true
	ban.kinds = [K.MEDITATE]
	ActionRules.add(who, ban, null, EncounterIndividual.FOR_ENCOUNTER)
	ui._actions.show_actions(who, manager)
	var bar := _buttons(ui._action_bar)
	var pass_btn := _bar_button(ui, "UI_ENCOUNTER_ACTION_PASS")
	_check(
		pass_btn != null and not bar.is_empty() and bar[0] == pass_btn,
		"nothing left: the '…' is on top"
	)
	_check(
		_bar_button(ui, "UI_ENCOUNTER_ACTION_MEDITATE") != null,
		"...and Meditate stays visible, greyed"
	)
	who.action_rules.erase(key)
	ui.queue_free()
	await get_tree().process_frame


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
