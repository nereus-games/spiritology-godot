## Headless check of what an Examine yields: the info bonuses of Priming and Catatonia, the
## talent factor of Reconnaissance Glide, how the two multiply, and how GameSession turns the
## factor into whole IFP. Halo Effect's own Examine is covered by `history_check.gd`, where its
## conditions are set up. Also the abilities that "Examine" or "give info" (Absorption Guard, Steep
## In, Shadow Work, Bystander Effect, the generic effect).
##
## Run with: Godot --headless --path . res://scenes/dev/examine_yield_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const ExamineBonusEffect := preload("res://scripts/encounter/effects/examine_bonus_effect.gd")

const Model := preload("res://scripts/encyclopaedia/encyclopaedia_model.gd")
const ABILITY_DIR := "res://data/abilities/"


## Plays queued actions, then passes.
class Player:
	extends "res://scripts/encounter/agents/encounter_agent.gd"
	var queued: Array = []

	func decide(individual: EncounterIndividual, _manager: EncounterManager) -> EncounterAction:
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	# Repeated Examines can call a Coal Vetch agent, which halves later ones; that has its own check
	# (`coal_vetch_check.gd`), and here the yields must be the plain ones.
	BalanceData.current().coal_vetch_chance = 0.0
	_check_rounding()
	_check_award()
	await _check_plain()
	await _check_catatonia()
	await _check_priming()
	await _check_recon_glide()
	await _check_examine_weakness()
	await _check_examine_abilities()
	await _check_absorption_guard()
	_finish()


func _step() -> float:
	return BalanceData.current().examine_bonus_step


func _ability(id: StringName) -> AbilityData:
	return load(ABILITY_DIR + "%s.tres" % id)


func _examine(target: EncounterIndividual) -> EncounterAction:
	return EncounterAction.of_kind(EncounterAction.Kind.EXAMINE, [target])


func _use(id: StringName, target: EncounterIndividual) -> EncounterAction:
	return EncounterAction.use_ability(_ability(id), [target])


func _pass(who: EncounterIndividual) -> EncounterAction:
	return EncounterAction.of_kind(EncounterAction.Kind.PASS, [who])


## Two players and two rivals in the order [p0, p1, r0, r1]; `first` is the species of p0.
## Everyone passes until told otherwise.
func _encounter(first := &"kalilk", second_rival := &"skorpis") -> EncounterManager:
	var all: Array = []
	for id in [first, &"fliritus"]:
		all.append(EncounterManager.make_individual(id, true))
	for id in [&"skorpis", second_rival]:
		all.append(EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup([all[0], all[1]], [all[2], all[3]], 20261022)
	m.timeline.order = all.duplicate()
	for f in all:
		m.set_agent(f, Player.new())
		f.eth = 20
	return m


func _play(m: EncounterManager, who: EncounterIndividual, actions: Array) -> void:
	(m.agent_for(who) as Player).queued = actions


## The factor of every Examine announced, as [who examined, factor], in order. The IFP are
## announced before the turn is, so each waits for the turn that names its author.
func _record(m: EncounterManager) -> Array:
	var seen: Array = []
	var pending: Array = []
	m.ifp_earned.connect(
		func(_species, action, _forlorn, _effective, factor):
			if action == GameEnums.IfpAction.EXAMINE_RIVAL:
				pending.append(factor)
	)
	m.turn_taken.connect(
		func(who, _action, _lines):
			for factor in pending:
				seen.append([who, factor])
			pending.clear()
	)
	return seen


func _factors(seen: Array) -> Array:
	var out: Array = []
	for entry in seen:
		out.append(snappedf(entry[1], 0.0001))
	return out


# --------------------------------------------------------------------------
# GameSession: factor to whole points
# --------------------------------------------------------------------------


func _check_rounding() -> void:
	print("[rounding]")
	_check(GameSession.scale_amount(6, 1.0) == 6, "no factor, no change")
	_check(GameSession.scale_amount(6, 1.1) == 7, "+10 % on 6 IFP rounds up to 7")
	_check(GameSession.scale_amount(9, 1.1) == 10, "...and on 9 to 10")
	_check(GameSession.scale_amount(10, 1.1) == 11, "float noise does not cost a point (10 * 1.1)")
	_check(GameSession.scale_amount(6, 1.4) == 9, "+40 % on 6 is 8.4, rounded up to 9")
	_check(GameSession.scale_amount(2, 0.64) == 1, "a penalty rounds down: 2 * 0.64 is 1")
	_check(GameSession.scale_amount(1, 0.64) == 0, "...and takes a lone point away")
	_check(GameSession.scale_amount(0, 1.4) == 0, "nothing stays nothing")


func _check_award() -> void:
	print("[award_ifp]")
	var species := &"examine_yield_test_species"
	var saved: Dictionary = GameSession.encyclopaedia.to_dict()
	GameSession.encyclopaedia.clear()
	var plain := GameSession.ifp_amount(GameEnums.IfpAction.EXAMINE_RIVAL, false)
	var got := GameSession.award_ifp(
		species, GameEnums.IfpAction.EXAMINE_RIVAL, false, true, 1.0 + 4 * _step()
	)
	_check(
		got == GameSession.scale_amount(plain, 1.0 + 4 * _step()) and got > plain,
		"an Examine with a bonus is worth more than the table's %d (%d)" % [plain, got]
	)
	_check(GameSession.page_ifp(species) == got, "...and the page receives what was awarded")
	GameSession.encyclopaedia.from_dict(saved)


func _check_weakness_award() -> void:
	print("[weakness info in the encyclopaedia]")
	var species := &"examine_weakness_test_species"
	var saved: Dictionary = GameSession.encyclopaedia.to_dict()
	GameSession.encyclopaedia.clear()
	var got := GameSession.award_ifp(species, GameEnums.IfpAction.WEAKNESS_INFO)
	_check(got == Model.IFP_PER_FRAGMENT, "the info is one fragment's worth (%d)" % got)
	_check(
		(
			GameSession.encyclopaedia.true_fragments(species) == 1
			and GameSession.encyclopaedia.parasitic_fragments(species) == 1
		),
		"...which forms a true fragment and a parasitic one"
	)
	GameSession.add_ifp(species, 200)
	_check(
		(
			GameSession.award_ifp(species, GameEnums.IfpAction.WEAKNESS_INFO) == 0
			and GameSession.page_ifp(species) == 99
		),
		"a page at 99 % takes no more of it"
	)
	GameSession.encyclopaedia.from_dict(saved)


## The WEAKNESS_INFO announcements of an encounter, as the species they name.
func _record_weakness(m: EncounterManager) -> Array:
	var seen: Array = []
	m.ifp_earned.connect(
		func(species, action, _forlorn, _effective, factor):
			if action == GameEnums.IfpAction.WEAKNESS_INFO and factor == 1.0:
				seen.append(species)
	)
	return seen


## `who` strikes `target`, whose exposed weakness is first made the ability's own, or not.
func _strike(
	m: EncounterManager, who: EncounterIndividual, target: EncounterIndividual, matching: bool
) -> void:
	var ability := _ability(&"brooding_fire")
	var energy := ability.energy
	var other := GameEnums.Energy.CRYSTAL
	if energy == other:
		other = GameEnums.Energy.HEAT
	target.override_weakness(energy if matching else other, target, 5)
	_play(m, who, [EncounterAction.use_ability(ability, [target])])


func _check_examine_weakness() -> void:
	print("[examine weakness]")
	_check_weakness_award()
	# The bearer strikes a rival's weakness: info on the rival.
	var m := _encounter(&"gelmi")
	var seen := _record_weakness(m)
	_strike(m, m.players[0], m.rivals[0], true)
	await m.run(1)
	_check(seen == [&"skorpis"], "striking a rival's weakness announces info on it (%s)" % [seen])
	m.free()

	# An ability that finds its own targets is given none: those it reached count.
	# [ability, the energy it strikes with, what is announced]: the first rival in the order, any
	# two rivals drawn (each once, however often drawn), every rival.
	for entry in [
		[&"dance_battle", GameEnums.Energy.HEAT, 1],
		[&"broad_assault", GameEnums.Energy.ARCANE, 2],
		[&"caustic_wave", GameEnums.Energy.TOXIC, 2],
	]:
		for matching in [true, false]:
			m = _encounter(&"gelmi")
			seen = _record_weakness(m)
			# Broad Assault's energy is its user's own weakness.
			m.players[0].override_weakness(GameEnums.Energy.ARCANE, m.players[0], 5)
			for rival in m.rivals:
				rival.override_weakness(
					entry[1] if matching else GameEnums.Energy.CRYSTAL, rival, 5
				)
			_play(m, m.players[0], [EncounterAction.use_ability(_ability(entry[0]), [])])
			await m.run(1)
			var most: int = entry[2] if matching else 0
			_check(
				seen.size() <= most and seen.is_empty() != matching,
				(
					"%s, %s: info %d time(s)"
					% [entry[0], "struck" if matching else "missed", seen.size()]
				)
			)
			if entry[0] != &"broad_assault":
				_check(seen.size() == most, "...exactly")
			m.free()
	# The same against the bearer, by a rival.
	m = _encounter(&"gelmi")
	seen = _record_weakness(m)
	m.players[0].override_weakness(GameEnums.Energy.TOXIC, m.players[0], 5)
	m.players[1].override_weakness(GameEnums.Energy.CRYSTAL, m.players[1], 5)
	_play(m, m.rivals[0], [EncounterAction.use_ability(_ability(&"caustic_wave"), [])])
	await m.run(1)
	_check(seen == [&"skorpis"], "struck by one that hits everybody: info on its user")
	m.free()

	# The weakness is not struck: nothing.
	m = _encounter(&"gelmi")
	seen = _record_weakness(m)
	_strike(m, m.players[0], m.rivals[0], false)
	await m.run(1)
	_check(seen.is_empty(), "a weakness that is not touched yields nothing")
	m.free()

	# The talent belongs to the species: a duo without it gets nothing.
	m = _encounter(&"kalilk")
	seen = _record_weakness(m)
	_strike(m, m.players[0], m.rivals[0], true)
	await m.run(1)
	_check(seen.is_empty(), "a duo without the talent gets no info")
	m.free()

	# The bearer is struck on its weakness by a rival: info on that rival.
	m = _encounter(&"gelmi")
	seen = _record_weakness(m)
	_strike(m, m.rivals[0], m.players[0], true)
	await m.run(1)
	_check(
		seen == [&"skorpis"], "being struck on its weakness gives info on the user (%s)" % [seen]
	)
	m.free()

	# ...but not on its own teammate.
	m = _encounter(&"gelmi")
	seen = _record_weakness(m)
	_strike(m, m.players[1], m.players[0], true)
	await m.run(1)
	_check(seen.is_empty(), "...nor when the user is a teammate")
	m.free()

	# A rival bearing the talent earns the player nothing.
	var all: Array = []
	for id in [&"kalilk", &"fliritus", &"gelmi", &"gelmi"]:
		all.append(EncounterManager.make_individual(id, all.size() < 2))
	m = EncounterManager.new()
	m.setup([all[0], all[1]], [all[2], all[3]], 20261022)
	m.timeline.order = all.duplicate()
	for f in all:
		m.set_agent(f, Player.new())
		f.eth = 20
	seen = _record_weakness(m)
	_strike(m, all[0], all[2], true)
	await m.run(1)
	_check(seen.is_empty(), "a rival's Examine Weakness has no encyclopaedia to fill")
	m.free()


# --------------------------------------------------------------------------
# In an encounter
# --------------------------------------------------------------------------


func _check_plain() -> void:
	print("[plain examine]")
	var m := _encounter()
	_play(m, m.players[0], [_examine(m.rivals[0])])
	var seen := _record(m)
	await m.run(1)
	_check(_factors(seen) == [1.0], "an Examine with nothing on it yields the table's amount")
	m.free()


func _check_catatonia() -> void:
	print("[catatonia]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	_play(m, p0, [_use(&"catatonia", p0), _examine(m.rivals[0]), _examine(m.rivals[0])])
	var seen := _record(m)
	await m.run(3)
	# Nobody hurt it: one step, two points.
	_check(
		_factors(seen) == [snappedf(1.0 + 2 * _step(), 0.0001), 1.0],
		"the next Examine yields more, the one after is plain (%s)" % [_factors(seen)]
	)
	_check(p0.examine_bonus_points == 0, "the bonus is gone afterwards")
	m.free()

	# Unused, it does not wait for a later Examine.
	m = _encounter()
	p0 = m.players[0]
	_play(m, p0, [_use(&"catatonia", p0), _pass(p0), _examine(m.rivals[0])])
	seen = _record(m)
	await m.run(3)
	_check(_factors(seen) == [1.0], "unused, the bonus does not outlast the next turn")
	m.free()


func _check_priming() -> void:
	print("[priming]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	_play(m, p0, [_use(&"priming", p1), _examine(m.rivals[0])])
	_play(m, p1, [_examine(m.rivals[0]), _examine(m.rivals[0]), _examine(m.rivals[0])])
	var seen := _record(m)
	await m.run(3)
	# Round 1: p1 examines before it is primed? p0 acts first and primes p1 at once. Priming moves
	# p1 to the front of round 2, ahead of p0, whose own Examine is not boosted.
	var boosted := snappedf(1.0 + 2 * _step(), 0.0001)
	var by_p1: Array = []
	var by_p0: Array = []
	for entry in seen:
		(by_p1 if entry[0] == p1 else by_p0).append(snappedf(entry[1], 0.0001))
	_check(by_p0 == [1.0], "the user's own Examine is not boosted (%s)" % [by_p0])
	_check(
		by_p1.size() == 3 and by_p1[0] == boosted and by_p1[1] == boosted and by_p1[2] == 1.0,
		"the teammate's Examines are boosted until the user's next turn, then not (%s)" % [by_p1]
	)
	m.free()


func _check_recon_glide() -> void:
	print("[reconnaissance glide]")
	var m := _encounter(&"ravbak")
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	_check(m.examine_factor(p0, m.rivals[0]) == 1.1, "the talent alone: +10 %")
	_check(m.examine_factor(p1, m.rivals[0]) == 1.0, "...for its bearer only")
	_play(m, p0, [_use(&"priming", p0), _examine(m.rivals[0])])
	_play(m, p1, [_pass(p1), _examine(m.rivals[0])])
	var seen := _record(m)
	await m.run(2)
	# Round 2 opens with p1, which Priming moved to the front. It has the bonus and not the
	# talent; p0 has the talent and, Priming reaching teammates only, not the bonus.
	_check(
		_factors(seen) == [1.2, 1.1],
		"...and a teammate's bonus is separate (%s)" % [_factors(seen)]
	)
	m.free()

	# The talent multiplies the bonus rather than adding to it.
	m = _encounter(&"ravbak")
	p0 = m.players[0]
	p0.grant_examine_bonus_points(2, p0, 2)
	_check(
		is_equal_approx(m.examine_factor(p0, m.rivals[0]), (1.0 + 2 * _step()) * 1.1),
		"the talent multiplies the bonus"
	)
	m.free()


# --------------------------------------------------------------------------
# The abilities that Examine
# --------------------------------------------------------------------------


func _check_examine_abilities() -> void:
	print("[abilities that examine]")
	var step := _step()
	# Steep In: a plain Examine of the target.
	var m := _encounter(&"vernal")
	var seen := _record(m)
	_play(m, m.players[0], [_use(&"steep_in", m.rivals[0])])
	await m.run(1)
	_check(
		_factors(seen) == [1.0] and seen[0][0] == m.players[0],
		"Steep In: one plain Examine by the user (%s)" % [_factors(seen)]
	)
	m.free()

	# ...which a bonus the user already carries scales.
	m = _encounter(&"vernal")
	seen = _record(m)
	m.players[0].grant_examine_bonus_points(3, m.players[1])  # lasts past the user's own turn
	_play(m, m.players[0], [_use(&"steep_in", m.rivals[0])])
	await m.run(1)
	_check(
		_factors(seen) == [snappedf(1.0 + 3 * step, 0.0001)],
		"...and it takes the user's own bonus into account (%s)" % [_factors(seen)]
	)
	m.free()

	# Shadow Work: one Examine per species, with its bonus; two rivals of one species count once.
	# Not usable the first turn.
	var shadow := snappedf(1.0 + 2 * step, 0.0001)
	m = _encounter(&"spodra")
	seen = _record(m)
	_play(m, m.players[0], [_pass(m.players[0]), _use(&"shadow_work", m.players[0])])
	await m.run(2)
	_check(
		_factors(seen) == [shadow],
		(
			"Shadow Work: two rivals of one species are one Examine, bonus included (%s)"
			% [_factors(seen)]
		)
	)
	m.free()
	m = _encounter(&"spodra", &"mastel")
	seen = _record(m)
	_play(m, m.players[0], [_pass(m.players[0]), _use(&"shadow_work", m.players[0])])
	await m.run(2)
	_check(
		_factors(seen) == [shadow, shadow], "...two species, two Examines (%s)" % [_factors(seen)]
	)
	m.free()
	m = _encounter(&"spodra", &"mastel")
	seen = _record(m)
	m.rivals[1].den = 0
	_play(m, m.players[0], [_pass(m.players[0]), _use(&"shadow_work", m.players[0])])
	await m.run(2)
	_check(
		_factors(seen) == [shadow], "...a dissolved rival is not examined (%s)" % [_factors(seen)]
	)
	m.free()

	# Bystander Effect: the others get far more out of Examine and Talk until the user's next turn.
	var far := snappedf(1.0 + 5 * step, 0.0001)
	m = _encounter(&"ravbak")
	seen = _record(m)
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	_play(m, p0, [_use(&"bystander_effect", m.rivals[0])])
	_play(m, p1, [_examine(m.rivals[0]), _examine(m.rivals[0])])
	await m.run(1)
	_check(
		p1.examine_bonus_points == 5 and is_equal_approx(p1.talk_info_factor, far),
		(
			"Bystander Effect: the teammate's Examine and Talk are worth more (%d, %.2f)"
			% [p1.examine_bonus_points, p1.talk_info_factor]
		)
	)
	_check(_factors(seen) == [far], "...and its Examine yields it (%s)" % [_factors(seen)])
	_check(p0.examine_bonus_points == 0, "...the user itself gets none")
	await m.run(2)
	_check(
		p1.examine_bonus_points == 0 and is_equal_approx(p1.talk_info_factor, 1.0),
		"...until the user's next turn"
	)
	m.free()

	# The generic effect: the user Examines each target, one point of bonus.
	m = _encounter()
	var ctx := m._make_context(m.players[0], _ability(&"steep_in"), [m.rivals[0]])
	ExamineBonusEffect.new().execute(ctx)
	_check(
		ctx.examines == [[m.rivals[0], ExamineBonusEffect.DEFAULT_AMOUNT]],
		"the generic info/Examine bonus effect Examines its target (%s)" % [ctx.examines]
	)
	m.free()


## Absorption Guard pays only if the rival it struck acts on its user in the same turn, before or
## after it: one plain Examine, and half the percentage known of that rival's species.
func _check_absorption_guard() -> void:
	print("[absorption guard]")
	var hit: Array = [EncounterAction.use_ability(_ability(&"steep_in"), [])]
	await _guard_case("the rival does nothing", 47, [], [], 0, 0)
	await _guard_case("it acts on the user afterwards", 47, hit, [0], 1, 23)
	await _guard_case("it acted on the user before", 47, hit, [0], 1, 23, true)
	await _guard_case("it acts on the teammate", 47, hit, [1], 0, 0)
	await _guard_case("it acted on the teammate before", 47, hit, [1], 0, 0, true)
	await _guard_case(
		"an ability that aims at nobody reaches the user", 47, [_unaimed()], [], 1, 23
	)
	await _guard_case("...and before it too", 47, [_unaimed()], [], 1, 23, true)
	await _guard_case("the page is complete", 100, hit, [0], 1, 50)
	await _guard_case("nothing is known of the species", 0, hit, [0], 1, 0)
	await _guard_case("it only acts the turn after", 47, [null] + hit, [0], 0, 0)


## Hurts the first on the other side in the turn order, here the user, and names no target.
func _unaimed() -> EncounterAction:
	return EncounterAction.use_ability(_ability(&"ejection_flurry"), [])


## Plays Absorption Guard on a lone rival, which plays `actions` (null: it passes), aimed at the
## players of these indices; it stands before the user when `first`. The same encounter without
## Absorption Guard gives the DEN the user would have had, so that only the gain is counted.
func _guard_case(
	label: String,
	percent: int,
	actions: Array,
	aimed_at: Array,
	examines: int,
	gain: int,
	first := false
) -> void:
	var den: Array = []
	var seen: Array = []
	for guarded in [false, true]:
		var m := _encounter(&"gelmi")
		var p0: EncounterIndividual = m.players[0]
		var r0: EncounterIndividual = m.rivals[0]
		m.rivals[1].den = 0
		p0.max_den = 200
		p0.den = 100
		r0.max_den = 200
		r0.den = 200
		m.page_percent = func(id: StringName) -> int: return percent if id == &"skorpis" else 0
		if first:
			m.timeline.order = [r0, p0, m.players[1], m.rivals[1]]
		var played: Array = []
		for action in actions:
			if action == null:
				played.append(_pass(r0))
				continue
			var targets: Array = aimed_at.map(func(i): return m.players[i])
			played.append(EncounterAction.use_ability(action.ability, targets))
		_play(m, r0, played)
		if guarded:
			_play(m, p0, [EncounterAction.use_ability(_ability(&"absorption_guard"), [])])
			m.ifp_earned.connect(
				func(species, action, _forlorn, _effective, factor):
					if action == GameEnums.IfpAction.EXAMINE_RIVAL:
						seen.append([species, factor])
			)
		await m.run(2)
		den.append(p0.den)
		m.free()
	var expected: Array = []
	for _i in examines:
		expected.append([&"skorpis", 1.0])
	_check(
		seen == expected and den[1] - den[0] == gain,
		"%s: %d Examine, %d DEN (%d, %d)" % [label, examines, gain, seen.size(), den[1] - den[0]]
	)
