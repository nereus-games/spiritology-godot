## Headless check of rules the ability sheets of the design doc state and that used to be read
## loosely: how long and how often an effect bites, whom it counts, what it rounds. One short case
## per ability, its effect run on a hand-driven encounter; the phrases quoted are the sheets'.
##
## Run with: Godot --headless --path . res://scenes/dev/ability_rules_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const BaseActions := preload("res://scripts/encounter/encounter_base_actions.gd")
const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterEvent := preload("res://scripts/encounter/encounter_event.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const EncyclopaediaModel := preload("res://scripts/encyclopaedia/encyclopaedia_model.gd")
const Recurring := preload("res://scripts/encounter/encounter_recurring.gd")

const HEAT := GameEnums.Energy.HEAT
const FLUID := GameEnums.Energy.FLUID
const ARCANE := GameEnums.Energy.ARCANE
const TOXIC := GameEnums.Energy.TOXIC
const NONE := GameEnums.Energy.NONE


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_no_coal_vetch()
	_check_homeostasis()
	_check_shuffle()
	_check_redirections()
	_check_barrier()
	_check_critical_mass()
	_check_dodge_blur()
	_check_commendation()
	_check_anodyne_excess()
	_check_self_denial()
	_check_glorification()
	_check_tiresome_listing()
	_check_social_capital()
	_check_saving_face()
	_check_cold_wave()
	_check_placebo_sprinkle()
	_check_reflux()
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## An encounter in its first round, in the order given: players, then rivals. Nobody has a weakness
## when `bare`. The caller hands it back to [method _done].
func _encounter(
	seed := 1,
	player_ids: Array = [&"kalilk", &"fliritus"],
	rival_ids: Array = [&"ravbak", &"skorpis"],
	bare := true
) -> EncounterManager:
	var ps := player_ids.map(func(id): return EncounterManager.make_individual(id, true))
	var rs := rival_ids.map(func(id): return EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup(ps, rs, seed)
	m.timeline.order = ps + rs
	for f in ps + rs:
		if bare:
			f.override_weakness(NONE, f, EncounterIndividual.FOR_ENCOUNTER)
	m._begin_round()
	return m


func _done(m: EncounterManager) -> void:
	m._release_individuals()
	m.free()


func _ability(id: StringName) -> AbilityData:
	return load("res://data/abilities/%s.tres" % id)


## `user` uses the ability, which is recorded as its turn.
func _cast(m: EncounterManager, user, ability: AbilityData, target = null) -> void:
	var targets := [target] if target != null else []
	var ctx := m._make_context(user, ability, targets)
	EffectCatalog.script_for(ability).execute(ctx)
	m.history.record_turn(user, EncounterAction.use_ability(ability, targets), 0, NONE)


## `from` deals 9 damage of `energy`, before modifiers, to `to`. Returns what each lost, in the
## order of the turn, and gives everyone its DEN back.
func _strike(m: EncounterManager, from, to, energy: GameEnums.Energy, amount := 9) -> Array:
	var everyone: Array = m.timeline.order
	for f in everyone:
		f.den = f.max_den
	var a := AbilityData.new()
	a.id = &"test_hit"
	a.energy = energy
	m._make_context(from, a, [to]).deal_damage(to, amount)
	var lost := everyone.map(func(f): return f.max_den - f.den)
	for f in everyone:
		f.den = f.max_den
	return lost


func _next_round(m: EncounterManager) -> void:
	Recurring.end_round(m)
	m.timeline.apply_pending()
	m._begin_round()


## Everyone's turn begins, in order; nobody does anything.
func _play_out(m: EncounterManager) -> void:
	for f in m.timeline.order.duplicate():
		m._start_turn_of(f)


# --------------------------------------------------------------------------
# The turn order
# --------------------------------------------------------------------------


func _check_homeostasis() -> void:
	print("[homeostasis: 'maintains their current position in turn order for the next turn']")
	var kept := true
	for seed in 12:
		var m := _encounter(seed)
		var user = m.players[1]
		var ctx := m._make_context(m.rivals[0], _ability(&"homeostasis"), [])
		if seed % 2 == 0:
			ctx.change_turn_order()
		_cast(m, user, _ability(&"homeostasis"))
		if seed % 3 == 0:
			_cast(m, m.players[0], _ability(&"shuffle"))
		elif seed % 3 == 1:
			ctx.move_to_last(user)
		else:
			ctx.move_to_first(m.rivals[1])
		_next_round(m)
		kept = kept and m.timeline.order.find(user) == 1 and m.timeline.order.size() == 4
		_done(m)
	_check(kept, "whoever moves whatever, before or after, the user keeps its place")
	var m := _encounter()
	_cast(m, m.players[1], _ability(&"homeostasis"))
	m._make_context(m.players[0], null, []).move_to_first(m.rivals[1])
	_next_round(m)
	_check(
		m.timeline.order == [m.rivals[1], m.players[1], m.players[0], m.rivals[0]],
		"...while the others do move"
	)
	m._make_context(m.players[0], null, []).move_to_last(m.players[1])
	_next_round(m)
	_check(m.timeline.order.back() == m.players[1], "...and the turn after, it can be moved")
	_done(m)


func _check_shuffle() -> void:
	print("[shuffle: 'each individual's place in turn must be different']")
	var moved := true
	var orders := {}
	for seed in 40:
		var m := _encounter(seed)
		var before: Array = m.timeline.order.duplicate()
		_cast(m, m.players[0], _ability(&"shuffle"))
		_next_round(m)
		for i in 4:
			moved = moved and m.timeline.order[i] != before[i]
		orders[str(m.timeline.order.map(func(f): return before.find(f)))] = true
		_done(m)
	_check(moved, "nobody stays in place")
	_check(orders.size() == 9, "...and all 9 such orders of 4 come up (%d)" % orders.size())
	var m := _encounter(3, [&"kalilk"], [&"ravbak"])
	_cast(m, m.players[0], _ability(&"shuffle"))
	_next_round(m)
	_check(m.timeline.order == [m.rivals[0], m.players[0]], "two individuals trade places")
	m.players[0].den = 0
	_cast(m, m.rivals[0], _ability(&"shuffle"))
	_next_round(m)
	_check(m.timeline.order[0] == m.rivals[0], "one alone has nowhere to go")
	_done(m)


# --------------------------------------------------------------------------
# Damage taken
# --------------------------------------------------------------------------


func _check_redirections() -> void:
	print("[unavailability, victimism: 'any damage', 'all other damages']")
	var m := _encounter()
	var p0 = m.players[0]
	_cast(m, p0, _ability(&"unavailability"))
	var hits := [0, 0, 0, 0]
	for i in 40:
		var lost := _strike(m, m.rivals[0], p0, HEAT)
		for j in 4:
			hits[j] += 1 if lost[j] > 0 else 0
	_check(hits[0] == 0, "unavailability: not one of 40 hits lands on the user (%s)" % [hits])
	_check(hits.slice(1).min() > 0, "...each is drawn among all the others")
	_next_round(m)
	_check(_strike(m, m.rivals[0], p0, HEAT)[0] == 0, "...still, before the user's next turn")
	m._start_turn_of(p0)
	_check(_strike(m, m.rivals[0], p0, HEAT)[0] > 0, "...and no longer once it begins")
	_done(m)

	m = _encounter(1, [&"kalilk", &"fliritus", &"korig"])
	p0 = m.players[0]
	_cast(m, p0, _ability(&"victimism"))
	hits = [0, 0, 0, 0, 0]
	for i in 40:
		var lost := _strike(m, m.rivals[0], p0, HEAT)
		for j in 5:
			hits[j] += 1 if lost[j] > 0 else 0
	_check(hits[0] == 0 and hits[3] + hits[4] == 0, "victimism: teammates only (%s)" % [hits])
	_check(hits[1] > 0 and hits[2] > 0, "...one or the other, drawn for each hit")
	_next_round(m)
	_check(_strike(m, m.rivals[0], p0, HEAT)[0] > 0, "...until the turn ends")
	_done(m)


func _check_barrier() -> void:
	print("[barrier: 'the next damage ... from a fluid, toxic, or crystal Ability is halved']")
	var m := _encounter()
	var p0 = m.players[0]
	var full: int = _strike(m, m.rivals[0], p0, TOXIC)[0]
	_cast(m, p0, _ability(&"barrier"), p0)
	_play_out(m)
	_next_round(m)
	_play_out(m)
	_check(_strike(m, m.rivals[0], p0, HEAT)[0] == full, "a Heat hit is whole, and spends nothing")
	_check(
		_strike(m, m.rivals[0], p0, TOXIC)[0] == ceili(full / 2.0),
		"the next Toxic one is halved, however late it comes"
	)
	_check(_strike(m, m.rivals[0], p0, TOXIC)[0] == full, "...and only that one")
	_check(_strike(m, m.rivals[0], p0, FLUID)[0] == full, "...whichever the energy of the second")
	_done(m)


func _check_critical_mass() -> void:
	print("[critical mass: 'for every completed turn']")
	var gain := BalanceData.current().damage(&"small")
	var m := _encounter()
	var mass := _ability(&"critical_mass")
	var hit: int = _strike(m, m.players[0], m.rivals[0], NONE, _base(mass))[2]
	m.players[1].den = 50
	_cast(m, m.players[0], mass)
	_check(m.players[1].den == 50, "in the first turn, nothing")
	for i in 3:
		_next_round(m)
	_cast(m, m.players[0], mass)
	_check(m.players[1].den == 50 + 3 * gain, "three completed turns, three times the DEN")
	_check(m.rivals[0].den == 100, "...and no damage while the team is not full")
	m.players[1].den = 100 - 2 * gain
	_cast(m, m.players[0], mass)
	_check(
		m.rivals[0].den == 100 - 2 * hit,
		"damage for each turn that leaves the team full: the second and the third"
	)
	_done(m)


func _base(ability: AbilityData) -> int:
	return ability.base_damage if ability.base_damage > 0 else BalanceData.current().damage_normal


func _check_dodge_blur() -> void:
	print("[dodge blur: 'all other damages dealt before the turn ends is halved']")
	var m := _encounter()
	var p0 = m.players[0]
	var r0 = m.rivals[0]
	var small := BalanceData.current().damage(&"small")
	var mini := BalanceData.current().damage(&"mini")
	var on_rival: int = _strike(m, m.players[1], r0, HEAT)[2]
	var on_mate: int = _strike(m, r0, m.players[1], HEAT)[1]
	var penalty: int = _strike(m, p0, r0, TOXIC, small)[2]
	var own: int = _strike(m, p0, p0, TOXIC, mini)[0]
	_cast(m, p0, _ability(&"dodge_blur"))
	_check(p0.max_den - p0.den == own, "the user's own damage is whole")
	_check(_strike(m, m.players[1], r0, HEAT)[2] == ceili(on_rival / 2.0), "a rival's is halved")
	_check(_strike(m, r0, m.players[1], HEAT)[1] == ceili(on_mate / 2.0), "...a teammate's too")
	var talk := EncounterAction.of_kind(EncounterAction.Kind.TALK, [p0])
	m._make_context(r0, null, [p0]).fire(EncounterEvent.acted(r0, talk, 0))
	_check(r0.max_den - r0.den == penalty, "...but not what a rival that Talks gets")
	_next_round(m)
	_check(_strike(m, m.players[1], r0, HEAT)[2] == on_rival, "over with the turn")
	_done(m)


func _check_commendation() -> void:
	print("[commendation: 'every arcane and crystal damage ... 50% chance to be doubled']")
	var m := _encounter()
	var r0 = m.rivals[0]
	var full: int = _strike(m, m.players[0], r0, ARCANE)[2]
	_cast(m, m.players[0], _ability(&"commendation"), r0)
	var seen := {}
	for i in 200:
		var lost: int = _strike(m, m.players[0], r0, ARCANE)[2]
		seen[lost] = seen.get(lost, 0) + 1
	_check(seen.size() == 2 and seen.has(full) and seen.has(2 * full), "once or twice (%s)" % seen)
	_check(seen.get(full, 0) > 70 and seen.get(full, 0) < 130, "...about as often")
	_check(_strike(m, m.players[0], r0, HEAT)[2] == full, "other energies are left alone")
	m._start_turn_of(r0)
	seen.clear()
	for i in 20:
		seen[_strike(m, m.players[0], r0, ARCANE)[2]] = true
	_check(seen.keys() == [full], "...and so is everything once its next turn begins")
	_done(m)


func _check_reflux() -> void:
	print("[reflux: 'both halves are rounded down; ... zero can't be sent back']")
	var m := _encounter()
	var p0 = m.players[0]
	_cast(m, p0, _ability(&"reflux"))
	_check(_strike(m, m.rivals[0], p0, HEAT, 7) == [3, 0, 3, 0], "7 is 3 taken, 3 sent back")
	_check(_strike(m, m.rivals[0], p0, HEAT, 1) == [0, 0, 0, 0], "1 is nothing at all")
	_done(m)


# --------------------------------------------------------------------------
# Effects that last
# --------------------------------------------------------------------------


func _check_anodyne_excess() -> void:
	print("[anodyne excess: 'each turn', until the end or 'until user uses Meditate']")
	# Its energy is not decided in the doc: Heat here, to see whom it reaches.
	var excess: AbilityData = _ability(&"anodyne_excess").duplicate()
	excess.energy = HEAT
	var m := _encounter(5)
	var p0 = m.players[0]
	_cast(m, p0, excess)
	var draws := {}
	var struck := 0
	for i in 30:
		var who := _weak_to_heat(m)
		draws[str(who)] = true
		struck += who.size()
		_play_out(m)
		_next_round(m)
	_check(draws.size() > 3, "the individuals it reaches are drawn every turn (%d)" % draws.size())
	_check(struck > 45 and struck < 80, "...about 70%% of them (%d of 90)" % struck)
	while _weak_to_heat(m).is_empty():
		_next_round(m)
	BaseActions.meditate(m, p0, EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [p0]))
	_check(_weak_to_heat(m).is_empty(), "the user's Meditate takes the weaknesses back")
	var after := 0
	for i in 5:
		_next_round(m)
		after += _weak_to_heat(m).size()
	_check(after == 0, "...and ends the draws (%d)" % after)
	_done(m)


func _weak_to_heat(m: EncounterManager) -> Array:
	var out: Array = []
	for i in 4:
		var f = m.timeline.order[i]
		if f._weakness_override and f._weakness_energy == HEAT:
			out.append(i)
	return out


func _check_self_denial() -> void:
	print("[self-denial: 'for as many turns as they had rivals when the encounter began']")
	var denial := _ability(&"self_denial")
	for ids in [[&"kalilk"], [&"kalilk", &"fliritus"], [&"kalilk", &"fliritus", &"korig"]]:
		var m := _encounter(1, ids)
		var n: int = ids.size()
		var r0 = m.rivals[0]
		_cast(m, m.players[0], denial, r0)
		var legal: Array = []
		for i in 5:
			_play_out(m)
			legal.append(m.candidate_targets(m.players[0], denial).has(r0))
			_next_round(m)
		var lost: int = r0.max_eth - r0.eth
		_check(
			lost == n * BalanceData.current().damage(&"small"), "%d rivals: %d ETH lost" % [n, lost]
		)
		_check(legal.find(true) == n, "...and no target again for %d turns (%s)" % [n, legal])
		_done(m)
	var m := _encounter(1, [&"kalilk", &"fliritus"], [&"ravbak"])
	var p0 = m.players[0]
	_check(m.can_play(p0, denial), "usable on a fresh rival")
	_cast(m, m.players[1], denial, m.rivals[0])
	_check(not m.can_play(p0, denial), "...not when the only one is barred, whoever used it")
	var eth: int = m.rivals[0].eth
	_cast(m, p0, denial, m.rivals[0])
	_check(m.rivals[0].eth == eth, "...and used regardless, it does nothing")
	_done(m)


# --------------------------------------------------------------------------
# Who, what and how much
# --------------------------------------------------------------------------


func _check_glorification() -> void:
	print("[glorification: 'adopts target's 3 Weaknesses']")
	var b := BalanceData.current()
	# granop shares its Spiricosm with fliritus, the teammate, and not with kalilk, the user.
	var m := _encounter(1, [&"kalilk", &"fliritus"], [&"granop", &"ravbak"], false)
	var p0 = m.players[0]
	var r0 = m.rivals[0]
	var first: GameEnums.Energy = r0.species.weakness_for(GameEnums.TurnPosition.FIRST)
	_check(first != r0.active_weakness(m.timeline.position_of(r0)), "the target exposes another")
	p0.eth = 0
	_cast(m, p0, _ability(&"glorification"), r0)
	_check(
		p0.active_weakness(m.timeline.position_of(p0)) == first,
		"the user exposes the one the target has for the user's place"
	)
	_check(p0.eth == b.damage_normal, "a rival of its teammate's Spiricosm is worth Y")
	p0.eth = 0
	_cast(m, p0, _ability(&"glorification"), m.rivals[1])
	_check(p0.eth == b.damage_big, "...one of neither's, Z")
	_done(m)


func _check_tiresome_listing() -> void:
	print("[tiresome listing: 'for every X Ability recorded in the encyclopaedia']")
	var listing := _ability(&"tiresome_listing")
	var m := _encounter()
	var r0 = m.rivals[0]
	r0.max_den = 1000
	var hit: int = _strike(m, m.players[0], r0, TOXIC, listing.base_damage)[2]
	var per := BalanceData.current().listing_abilities_per_hit
	for case in [[0, 1], [per, 1], [2 * per - 1, 1], [2 * per, 2], [20 * per, 20]]:
		m.recorded_abilities = func() -> int: return case[0]
		r0.den = r0.max_den
		_cast(m, m.players[0], listing, r0)
		var dealt: int = r0.max_den - r0.den
		_check(absi(dealt - hit * case[1]) <= case[1], "%d recorded: %d hits" % [case[0], case[1]])
	_done(m)
	var model := EncyclopaediaModel.new()
	_check(model.recorded_abilities(GameData.all_species()) == 0, "an empty encyclopaedia: none")
	model.grant_starting_duo(&"ravbak", &"granop")
	_check(model.recorded_abilities(GameData.all_species()) == 2, "the starting duo's: one each")


func _check_social_capital() -> void:
	print("[social capital: 'even if target is immune to weakness alteration']")
	var m := _encounter()
	var p1 = m.players[1]
	p1.lock_weakness(p1, EncounterIndividual.FOR_ENCOUNTER)
	_cast(m, m.players[0], _ability(&"social_capital"), p1)
	_check(p1.active_weakness(m.timeline.position_of(p1)) != NONE, "its weakness is changed")
	_check(p1.weakness_locked, "...and the immunity goes on")
	_done(m)


func _check_saving_face() -> void:
	print("[saving face: its Damage is normal (10)]")
	var m := _encounter()
	var p0 = m.players[0]
	var hit: int = _strike(m, p0, p0, TOXIC, 10)[0]
	for i in 40:
		p0.den = 50
		_cast(m, p0, _ability(&"saving_face"), m.players[1])
		if p0.den < 50:
			break
	_check(50 - p0.den == hit, "the user takes %d (%d)" % [hit, 50 - p0.den])
	_done(m)


func _check_cold_wave() -> void:
	print("[cold wave: 'the last rival that made user lose any DEN or ETH']")
	var m := _encounter()
	var p0 = m.players[0]
	var r0 = m.rivals[0]
	m._make_context(r0, _ability(&"cold_wave"), []).drain_eth(p0, 1)
	_strike(m, p0, p0, HEAT)
	_strike(m, m.players[1], p0, HEAT)
	m._make_context(m.players[1], _ability(&"cold_wave"), []).drain_eth(p0, 1)
	_cast(m, p0, _ability(&"cold_wave"))
	_check(r0.eth == 0, "damage from itself or its own side since does not hide it")
	_check(m.rivals[1].eth == m.rivals[1].max_eth, "...and no one else is struck")
	r0.eth = r0.max_eth
	_next_round(m)
	_cast(m, p0, _ability(&"cold_wave"))
	_check(r0.eth == 0, "...the turn after too")
	r0.eth = r0.max_eth
	_next_round(m)
	_cast(m, p0, _ability(&"cold_wave"))
	_check(r0.eth == r0.max_eth, "...but not later")
	_done(m)


func _check_placebo_sprinkle() -> void:
	print("[placebo sprinkle: 'individuals picked at random', the user being one]")
	var picked := 0
	for seed in 20:
		var m := _encounter(seed, [&"kalilk", &"fliritus"], [&"ravbak", &"skorpis"], false)
		_cast(m, m.players[0], _ability(&"placebo_sprinkle"))
		_next_round(m)
		picked += 1 if m.players[0]._weakness_override else 0
		_done(m)
	_check(picked > 4 and picked < 16, "the user is picked about half the time (%d of 20)" % picked)
