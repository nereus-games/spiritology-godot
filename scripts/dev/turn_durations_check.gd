## Headless check of how long timed effects last when the design doc counts in TURNS of the
## encounter — a turn is over once everyone has played: "this turn", "this turn and the next",
## "during next turn", as opposed to "until their next turn", which is an individual's own. Each
## ability is played through real rounds by the THIRD individual of the order, so that the end of
## the turn and its user's next turn are not the same moment.
##
## Run with: Godot --headless --path . res://scenes/dev/turn_durations_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ABILITY_DIR := "res://data/abilities/"
const NONE := GameEnums.Energy.NONE
const TALK := EncounterAction.Kind.TALK

## Abilities that change or remove a weakness without saying for how long: "only for the current
## turn (unless otherwise specified)" (doc, Abilities + Talents). Each with whom it is aimed at,
## as an index in the order [r0, p0, user, r1].
const CURRENT_TURN := {
	&"bystander_effect": 2,
	&"call_of_the_void": 2,
	&"denial_of_choice": 2,
	&"docking": 3,
	&"emotional_blackmail": 0,
	&"gaslighting": 0,
	&"glorification": 0,
	&"growing_expectation": 0,
	&"mushify": 0,
	&"priming": 1,
	&"retroflection": 2,
	&"sad_song": 0,
	&"social_capital": 1,
	&"squall": 0,
	&"steep_in": 0,
	&"tumult": 0,
	&"worrisome_song": 0,
}


## Plays queued actions, then passes. `spy` is told each time the individual is asked.
class Player:
	extends "res://scripts/encounter/agents/encounter_agent.gd"
	var queued: Array = []
	var spy: Callable = Callable()

	func decide(individual: EncounterIndividual, manager: EncounterManager) -> EncounterAction:
		if spy.is_valid():
			spy.call(individual, manager)
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_weakness_for_the_turn()
	await _check_weakness_for_two_turns()
	await _check_weakness_until_their_next_turn()
	await _check_weakness_next_turn()
	await _check_protections()
	await _check_until_next_turn()
	await _check_reactions()
	await _check_restriction()
	await _check_placebo_sprinkle()
	await _check_talents()
	await _check_business_card()
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## The order is [r0, p0, p1, r1]: p1, the user, plays third. Everyone passes until told otherwise.
## hibulus shares its origin with fliritus (r0), not with ravbak (r1). The caller frees it.
func _encounter(seed: int = 20261230) -> EncounterManager:
	var ps := [
		EncounterManager.make_individual(&"kalilk", true),
		EncounterManager.make_individual(&"hibulus", true),
	]
	var rs := [
		EncounterManager.make_individual(&"fliritus", false),
		EncounterManager.make_individual(&"ravbak", false),
	]
	var m := EncounterManager.new()
	m.setup(ps, rs, seed)
	m.timeline.order = [rs[0], ps[0], ps[1], rs[1]]
	for f in ps + rs:
		m.set_agent(f, Player.new())
	return m


func _play(m: EncounterManager, who: EncounterIndividual, actions: Array) -> void:
	(m.agent_for(who) as Player).queued = actions


func _use(id: StringName, target: EncounterIndividual) -> EncounterAction:
	return EncounterAction.use_ability(load(ABILITY_DIR + "%s.tres" % id) as AbilityData, [target])


func _pass(who: EncounterIndividual) -> EncounterAction:
	return EncounterAction.of_kind(EncounterAction.Kind.PASS, [who])


func _talk(target: EncounterIndividual) -> EncounterAction:
	return EncounterAction.of_kind(TALK, [target])


## Runs `rounds` rounds and returns "round:place in the order" -> what `read` said as the turn of
## the one at that place began.
func _watch(m: EncounterManager, rounds: int, read: Callable) -> Dictionary:
	var seen := {}
	var order: Array = m.timeline.order.duplicate()
	for f in order:
		(m.agent_for(f) as Player).spy = func(who, mgr):
			seen["%d:%d" % [mgr.round_number, order.find(who)]] = read.call()
	await m.run(rounds)
	return seen


## The weakness forced on each of `who`, null where it is the position's own.
func _forced(who: Array) -> Array:
	var out: Array = []
	for f in who:
		out.append(f._weakness_energy if f.weakness_overridden else null)
	return out


func _count_forced(who: Array) -> int:
	return who.size() - _forced(who).count(null)


# --------------------------------------------------------------------------
# Weaknesses
# --------------------------------------------------------------------------


func _check_weakness_for_the_turn() -> void:
	print("[a weakness changed with no duration given: the current turn]")
	for id in CURRENT_TURN:
		var m := _encounter()
		var all: Array = m.timeline.order.duplicate()
		_play(m, all[2], [_use(id, all[CURRENT_TURN[id]])])
		var seen := await _watch(m, 2, func(): return _count_forced(all))
		_check(seen["1:3"] > 0, "%s: changed for the rest of the turn" % id)
		_check(seen["2:0"] == 0, "%s: over once everyone has played (%d)" % [id, seen["2:0"]])
		m.free()


func _check_weakness_for_two_turns() -> void:
	print("[this turn and the next]")
	for id in [&"libation", &"black_soaking"]:
		var m := _encounter()
		var all: Array = m.timeline.order.duplicate()
		_play(m, all[2], [_use(id, all[0])])
		var seen := await _watch(m, 3, func(): return _count_forced([all[2]]))
		_check(seen["1:3"] == 1 and seen["2:0"] == 1, "%s: this turn and the next" % id)
		_check(seen["2:3"] == 1, "%s: ...to the end of it, past the user's own turn" % id)
		_check(seen["3:0"] == 0, "%s: ...and not the one after" % id)
		m.free()


## "Until their next turn" is an individual's own, whoever used the ability.
func _check_weakness_until_their_next_turn() -> void:
	print("[until their next turn]")
	for id in [&"blockage", &"brooding_fire", &"resignation"]:
		var m := _encounter()
		var all: Array = m.timeline.order.duplicate()
		var mate: EncounterIndividual = all[1]
		_play(m, all[2], [_use(id, mate)])
		var seen := await _watch(m, 2, func(): return _forced([mate])[0])
		_check(seen["2:0"] == NONE, "%s: no weakness across the end of the turn" % id)
		_check(seen["2:1"] == null, "%s: ...its own back as ITS next turn begins" % id)
		m.free()
	var m := _encounter()
	var all: Array = m.timeline.order.duplicate()
	_play(m, all[2], [_use(&"deflection", all[0])])
	var seen := await _watch(m, 2, func(): return [_count_forced([all[0]]), all[3]])
	_check(seen["1:3"][0] == 1, "deflection: the target's weakness is changed")
	_check(seen["2:0"][0] == 0, "deflection: ...until the target's next turn, before the user's")
	m.free()


func _check_weakness_next_turn() -> void:
	print("[next turn]")
	# Caustic Wave: a chance for each rival, so several seeds, and only who turned is looked at.
	var turned := 0
	for seed in range(12):
		var m := _encounter(100 + seed)
		var all: Array = m.timeline.order.duplicate()
		_play(m, all[2], [_use(&"caustic_wave", all[0])])
		var seen := await _watch(m, 3, func(): return _count_forced(m.all_rivals))
		if seen["1:3"] != 0 or seen["3:0"] != 0 or seen["2:0"] != seen["2:3"]:
			_check(false, "caustic wave: during the next turn only (%s)" % [seen])
		turned += seen["2:0"]
		m.free()
	_check(
		turned > 0 and turned < 24, "caustic wave: some rivals turn Toxic next turn (%d)" % turned
	)
	var m := _encounter()
	var all: Array = m.timeline.order.duplicate()
	_play(m, all[2], [_use(&"cold_wave", all[0])])
	var seen := await _watch(m, 3, func(): return _count_forced([all[2]]))
	_check(seen["1:3"] == 0, "cold wave: nothing changes this turn")
	_check(seen["2:0"] == 1 and seen["2:3"] == 1, "cold wave: the picked weakness all next turn")
	_check(seen["3:0"] == 0, "cold wave: ...and no longer")
	m.free()


# --------------------------------------------------------------------------
# Damage: Glaciation, Banner, Dodge Blur, Deflection
# --------------------------------------------------------------------------


func _check_protections() -> void:
	print("[protections for the turn]")
	var m := _encounter()
	var all: Array = m.timeline.order.duplicate()
	_play(m, all[2], [_use(&"glaciation", all[1])])
	var seen := await _watch(m, 2, func(): return all[1].fully_immune)
	_check(seen["1:3"] and not seen["2:0"], "glaciation: immune for the current turn")
	m.free()

	m = _encounter()
	all = m.timeline.order.duplicate()
	_play(m, all[2], [_use(&"dodge_blur", all[2])])
	seen = await _watch(m, 2, func(): return all[2].energy_damage_factor.size())
	_check(seen["1:3"] > 0 and seen["2:0"] == 0, "dodge blur: halved before the turn ends")
	m.free()

	m = _encounter()
	all = m.timeline.order.duplicate()
	_play(m, all[2], [_use(&"deflection", all[0])])
	seen = await _watch(m, 2, func(): return all[3].weakness_damage_factor)
	_check(seen["1:3"] == 2.0 and seen["2:0"] == 1.0, "deflection: doubled during this turn")
	m.free()

	# Banner takes the first of its team to act: p0.
	m = _encounter()
	all = m.timeline.order.duplicate()
	_play(m, all[1], [_use(&"banner", all[2])])
	seen = await _watch(
		m, 2, func(): return [all[1].energy_damage_factor.size(), _count_forced([all[2]])]
	)
	_check(seen["1:3"] == [2, 1], "banner: Heat and Crystal halved, the weakness shared")
	_check(seen["2:0"] == [0, 0], "banner: ...until this turn ends (%s)" % [seen["2:0"]])
	m.free()


## "Until their next turn": the target's own in Warning, whose sentence is about the target; the
## user's in the three others.
func _check_until_next_turn() -> void:
	print("[until their next turn, damage and ETH]")
	# p0 has already played: its next turn is in the next round, before the user's. r1 has not: its
	# next turn is still to come in this one.
	var m := _encounter()
	var all: Array = m.timeline.order.duplicate()
	var halved := func(f): return f.energy_damage_factor.size()
	_play(m, all[2], [_use(&"warning", all[1])])
	var seen := await _watch(m, 2, func(): return halved.call(all[1]))
	_check(seen["1:3"] == 1 and seen["2:0"] == 1, "warning: halved across the end of the turn")
	_check(seen["2:1"] == 0, "warning: ...until the target's next turn, before the user's")
	m.free()
	m = _encounter()
	all = m.timeline.order.duplicate()
	_play(m, all[2], [_use(&"warning", all[3])])
	seen = await _watch(m, 2, func(): return halved.call(all[3]))
	_check(seen["1:3"] == 0, "warning: ...this very turn when the target has yet to play")
	m.free()
	var reads := {
		&"gray_gray": func(f): return f.immune_energies.has(GameEnums.Energy.ARCANE),
		&"fake_news": func(f): return f.immune_energies.has(GameEnums.Energy.FLUID),
		&"self_forgiveness": func(f): return f.eth_locked,
	}
	for id in reads:
		m = _encounter()
		all = m.timeline.order.duplicate()
		_play(m, all[2], [_use(id, all[2])])
		seen = await _watch(m, 2, func(): return reads[id].call(all[2]))
		_check(seen["1:3"] and seen["2:1"], "%s: across the end of the turn" % id)
		_check(not seen["2:2"], "%s: ...until the user's next turn" % id)
		m.free()


# --------------------------------------------------------------------------
# Reactions: Victimism, Unfocused Complaint, Glorification
# --------------------------------------------------------------------------


func _check_reactions() -> void:
	print("[reactions for the turn]")
	# r1 acts after the user in the same turn, r0 in the next turn but before the user's own.
	var m := _encounter()
	var all: Array = m.timeline.order.duplicate()
	var before := [all[0].den, all[3].den]
	_play(m, all[2], [_use(&"victimism", all[2])])
	_play(m, all[3], [_talk(all[2])])
	_play(m, all[0], [_pass(all[0]), _talk(all[2])])
	await m.run(2)
	_check(all[3].den < before[1], "victimism: a rival that Talks this turn takes damage")
	_check(all[0].den == before[0], "victimism: ...one that Talks next turn does not")
	m.free()

	m = _encounter()
	all = m.timeline.order.duplicate()
	before = [all[0].den, all[3].den]
	var meditate := func(f): return EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [f])
	_play(m, all[2], [_use(&"unfocused_complaint", all[2])])
	_play(m, all[3], [meditate.call(all[3])])
	_play(m, all[0], [_pass(all[0]), meditate.call(all[0])])
	await m.run(2)
	_check(all[3].den < before[1], "unfocused complaint: Meditating this turn hurts")
	_check(all[0].den == before[0], "unfocused complaint: ...next turn, it does not")
	m.free()

	# "Either on this turn or the following one": to the end of the next turn, past the user's own.
	m = _encounter()
	all = m.timeline.order.duplicate()
	_play(m, all[2], [_use(&"glorification", all[0])])
	var seen := await _watch(m, 3, func(): return all[2].reactions.has(&"glorification"))
	_check(seen["1:3"] and seen["2:3"], "glorification: the ETH is at stake this turn and the next")
	_check(not seen["3:0"], "glorification: ...and not the one after")
	m.free()


# --------------------------------------------------------------------------
# Dark Gambit, Dark Caroussel, Placebo Sprinkle
# --------------------------------------------------------------------------


func _check_restriction() -> void:
	print("[a restriction for the turn]")
	for id in [&"dark_gambit", &"dark_caroussel"]:
		var m := _encounter()
		var all: Array = m.timeline.order.duplicate()
		_play(m, all[1], [_use(id, all[0])])
		var seen := await _watch(
			m, 2, func(): return [ActionRules.allows(all[2], TALK), _count_forced(all)]
		)
		_check(seen["1:2"] == [false, 2], "%s: the teammate restricted, two weaknesses traded" % id)
		_check(seen["2:0"] == [true, 0], "%s: both over with the turn (%s)" % [id, seen["2:0"]])
		m.free()
	# "Only usable by the first team member to act in a turn."
	for id in [&"dark_gambit", &"dark_caroussel", &"banner"]:
		var m := _encounter()
		var all: Array = m.timeline.order.duplicate()
		var ability := load(ABILITY_DIR + "%s.tres" % id) as AbilityData
		for f in [all[1], all[2]]:
			f.ability_ids.append(id)
		_check(m.usable_abilities(all[1]).has(ability), "%s: usable by the first of the team" % id)
		_check(not m.usable_abilities(all[2]).has(ability), "%s: ...not by the second" % id)
		m.free()


func _check_placebo_sprinkle() -> void:
	print("[placebo sprinkle]")
	var freed := 0
	for seed in range(8):
		var m := _encounter(300 + seed)
		var all: Array = m.timeline.order.duplicate()
		_play(m, all[2], [_use(&"placebo_sprinkle", all[2])])
		var seen := await _watch(m, 3, func(): return _count_forced(all))
		if seen["1:3"] != 0 or seen["3:0"] != 0 or seen["2:0"] != seen["2:3"]:
			_check(false, "during the next turn only (%s)" % [seen])
		freed += seen["2:0"]
		m.free()
	_check(freed > 0 and freed < 24, "some individuals have no weakness next turn (%d)" % freed)


# --------------------------------------------------------------------------
# Talents
# --------------------------------------------------------------------------


## Serene Waves ("for the ongoing turn") and Slick Merchant, which gives no duration.
func _check_talents() -> void:
	print("[talents]")
	for case in [[&"spodra", 1, "serene waves"], [&"fopin", 3, "slick merchant"]]:
		var user := EncounterManager.make_individual(case[0], true)
		var ps := [EncounterManager.make_individual(&"kalilk", true), user]
		var rs := [
			EncounterManager.make_individual(&"fliritus", false),
			EncounterManager.make_individual(&"ravbak", false),
		]
		var m := EncounterManager.new()
		m.setup(ps, rs, 7)
		m.timeline.order = [rs[0], ps[0], user, rs[1]]
		for f in ps + rs:
			m.set_agent(f, Player.new())
		var target: EncounterIndividual = m.timeline.order[case[1]]
		_play(m, user, [_talk(target)])
		var seen := await _watch(m, 2, func(): return _count_forced([target]))
		_check(seen["1:3"] == 1, "%s: the weakness is changed" % case[2])
		_check(seen["2:0"] == 0, "%s: ...for the turn" % case[2])
		m.free()


# --------------------------------------------------------------------------
# Business Card
# --------------------------------------------------------------------------


## "During next turn": the rivals of the user's origin are 25 points likelier to Talk to it, and it
## gains DEN whenever any rival Talks to it.
func _check_business_card() -> void:
	print("[business card]")
	_check(BalanceData.current().business_card_talk_bonus == 0.25, "the doc's 25 %")
	var m := _encounter()
	var all: Array = m.timeline.order.duplicate()
	var user: EncounterIndividual = all[2]
	user.den = 40
	_play(m, user, [_use(&"business_card", user)])
	_play(m, all[0], [_pass(all[0]), _talk(user), _talk(user)])
	_play(m, all[3], [_talk(user), _talk(user)])
	var seen := await _watch(
		m, 3, func(): return [user.den, all[0].action_bonus(TALK), all[3].action_bonus(TALK)]
	)
	var gain := BalanceData.current().damage(&"small")
	_check(seen["1:3"] == [40, 0.0, 0.0], "nothing yet on the turn it is used (%s)" % [seen["1:3"]])
	_check(seen["2:0"] == [40, 0.25, 0.0], "next turn, 25 points for its origin alone")
	_check(seen["2:1"][0] == 40 + gain, "...and 7 DEN when a rival Talks to it")
	_check(seen["2:3"][1] == 0.25, "...to the end of that turn, past the user's own")
	_check(seen["3:0"] == [40 + 2 * gain, 0.0, 0.0], "...whatever its origin, and then it is over")
	_check(user.den == 40 + 2 * gain, "a Talk on the turn after brings nothing (%d)" % user.den)
	m.free()
