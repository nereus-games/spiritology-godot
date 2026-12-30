## Headless check of the weighted rival choices: an ability makes rivals Talk, Meditate or use
## objects "more often", and the rival's automatic choice takes it into account. Radiant Secret,
## Hyping Up, Misty Secret, Giving the Floor, One's Ethos and Business Card — each one played
## through real rounds with seeds fixed in advance, with someone it must touch and someone it must
## leave alone.
##
## Run with: Godot --headless --path . res://scenes/dev/weights_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const AutoAgent := preload("res://scripts/encounter/agents/auto_agent.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const ABILITY_DIR := "res://data/abilities/"
const TALK := EncounterAction.Kind.TALK
const MEDITATE := EncounterAction.Kind.MEDITATE


## Plays queued actions, then passes.
class Player:
	extends "res://scripts/encounter/agents/encounter_agent.gd"
	var queued: Array = []
	var spy: Callable = Callable()

	func decide(individual: EncounterIndividual, _manager: EncounterManager) -> EncounterAction:
		if spy.is_valid():
			spy.call()
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	# The weights are measured on their own: a rival's own chance to Talk, and Meditate's score, at
	# full ETH or short of it, are taken out for the duration (rival_decisions_check covers those).
	var balance := BalanceData.current()
	var own := [
		balance.rival_talk_chance_base,
		balance.rival_talker_weight,
		balance.rival_meditate_base,
		balance.rival_support_need
	]
	balance.rival_talk_chance_base = 0.0
	balance.rival_talker_weight = 0.0
	balance.rival_meditate_base = 0.0001
	balance.rival_support_need = 0.0
	await _check_radiant_secret()
	await _check_hyping_up()
	await _check_misty_secret()
	await _check_giving_the_floor()
	await _check_ones_ethos()
	await _check_business_card()
	await _check_no_weight_no_draw()
	await _check_same_seed_same_choices()
	balance.rival_talk_chance_base = own[0]
	balance.rival_talker_weight = own[1]
	balance.rival_meditate_base = own[2]
	balance.rival_support_need = own[3]
	_finish()


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## Two players and two rivals in the order [p0, p1, r0, r1]. Only the players are scripted: the
## rivals keep the default AutoAgent, which is what is under test. The caller frees it.
func _encounter(player_ids: Array, rival_ids: Array, seed: int) -> EncounterManager:
	var ps: Array = []
	var rs: Array = []
	for id in player_ids:
		ps.append(EncounterManager.make_individual(id, true))
	for id in rival_ids:
		rs.append(EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup(ps, rs, seed)
	m.timeline.order = ps + rs
	for p in ps:
		m.set_agent(p, Player.new())
	return m


func _ability(id: StringName) -> AbilityData:
	return load(ABILITY_DIR + "%s.tres" % id)


func _play(m: EncounterManager, who: EncounterIndividual, ability: AbilityData, target) -> void:
	(m.agent_for(who) as Player).queued = [EncounterAction.use_ability(ability, [target])]


## Plays `runs` encounters of `rounds` rounds, the user (players[user_index]) using `ability` on
## rivals[aim]. Returns, for each rival, how often it Talked, Meditated and Talked to the user.
func _sample(
	player_ids: Array,
	rival_ids: Array,
	user_index: int,
	ability_id: StringName,
	aim: int,
	runs: int,
	rounds := 1
) -> Dictionary:
	var out := {"talk": [0, 0], "meditate": [0, 0], "talk_at_user": [0, 0]}
	for seed in range(runs):
		var m := _encounter(player_ids, rival_ids, 1000 + seed)
		var user: EncounterIndividual = m.players[user_index]
		_play(m, user, _ability(ability_id), m.rivals[aim])
		m.turn_taken.connect(
			func(who, action, _lines):
				var i: int = m.rivals.find(who)
				if i < 0 or i > 1:  # not a rival, or one that joined on the way
					return
				if action.kind == TALK:
					out["talk"][i] += 1
					if action.targets.has(user):
						out["talk_at_user"][i] += 1
				elif action.kind == MEDITATE:
					out["meditate"][i] += 1
		)
		await m.run(rounds)
		m.free()
	return out


## Whether a count out of `runs` is near `p` * `runs`: within four standard deviations.
func _near(count: int, p: float, runs: int) -> bool:
	var sd := sqrt(runs * p * (1.0 - p))
	return absf(count - p * runs) <= 4.0 * sd


func _step() -> float:
	return BalanceData.current().action_weight_bonus


## After two rounds, how many weights each individual still holds. The user's next turn is the
## start of round 2.
func _weights_after_two_rounds(
	player_ids: Array, rival_ids: Array, user_index: int, ability_id: StringName
) -> Array:
	var m := _encounter(player_ids, rival_ids, 77)
	var user: EncounterIndividual = m.players[user_index]
	_play(m, user, _ability(ability_id), m.rivals[0])
	await m.run(2)
	# The rivals' side only: a rival's own Hyping Up or Radiant Secret weighs the players.
	var held: Array = []
	for f in m.rivals:
		held.append(f.action_weights.size())
	m.free()
	return held


# --------------------------------------------------------------------------
# The abilities
# --------------------------------------------------------------------------


## "In following turns" (Radiant Secret, Hyping Up, Misty Secret, Giving the Floor): nothing on the
## turn it is used, then to the end of the encounter, and never twice from the same ability.
func _check_following_turns(
	duo: Array, foes: Array, id: StringName, kinds: Array, held_by: Array
) -> void:
	var m := _encounter(duo, foes, 5)
	var user: EncounterIndividual = m.players[0]
	var use := EncounterAction.use_ability(_ability(id), [m.rivals[0]])
	var pass_turn := EncounterAction.of_kind(EncounterAction.Kind.PASS, [user])
	(m.agent_for(user) as Player).queued = [use, pass_turn, pass_turn, use]
	for r in m.rivals:
		m.set_agent(r, Player.new())
	var expected: Array = []
	for i in m.rivals.size():
		expected.append(_step() if held_by[i] else 0.0)
	# What each rival holds at the start of each round, as the first individual plays.
	var seen: Array = []
	(m.agent_for(user) as Player).spy = func():
		for kind in kinds:
			seen.append(m.rivals.map(func(r): return r.action_bonus(kind)))
	await m.run(6)
	var n := kinds.size()
	var nothing := expected.map(func(_x): return 0.0)
	_check(seen.slice(0, n).all(func(x): return x == nothing), "nothing before it is used")
	_check(seen.slice(n, 2 * n).all(func(x): return x == expected), "from next turn (%s)" % [seen])
	_check(
		seen.slice(2 * n, 4 * n).all(func(x): return x == expected), "...and on, past the user's"
	)
	_check(
		seen.slice(4 * n).all(func(x): return x == expected), "...used again, it does not add up"
	)
	_check(m.players[1].action_weights.is_empty(), "...and the user's side gets no weight")
	var others: Array = []
	for r in m.rivals:
		others.append_array(r.action_weights.filter(func(w): return not kinds.has(w[0])))
	_check(others.is_empty(), "...nor any other action (%s)" % [others])
	m.free()


func _check_radiant_secret() -> void:
	print("[radiant secret]")
	var runs := 300
	# The user is the SECOND player, so that a Talk "with the user" is not merely the first target.
	var duo := [&"kalilk", &"fliritus"]
	var foes := [&"ravbak", &"skorpis"]
	var now := await _sample(duo, foes, 1, &"radiant_secret", 0, 50)
	_check(now["talk"] == [0, 0], "nobody Talks more on the turn it is used")
	var s := await _sample(duo, foes, 1, &"radiant_secret", 0, runs, 2)
	_check(
		_near(s["talk"][0], _step(), runs),
		"next turn the targeted rival Talks by the step (%d)" % s["talk"][0]
	)
	_check(s["talk"][0] == s["talk_at_user"][0], "...and always to the user")
	_check(s["talk"][1] == 0, "the other rival does not Talk")
	await _check_following_turns(
		[&"fliritus", &"kalilk"], foes, &"radiant_secret", [TALK], [true, false]
	)


func _check_hyping_up() -> void:
	print("[hyping up]")
	var runs := 300
	var duo := [&"kalilk", &"ravbak"]
	var foes := [&"skorpis", &"akturlin"]
	var s := await _sample(duo, foes, 1, &"hyping_up", 0, runs, 2)
	_check(_near(s["talk"][0], _step(), runs), "one rival Talks by the step (%d)" % s["talk"][0])
	_check(_near(s["talk"][1], _step(), runs), "...and so does the other (%d)" % s["talk"][1])
	_check(s["talk"] == s["talk_at_user"], "...always to the user")
	await _check_following_turns([&"ravbak", &"kalilk"], foes, &"hyping_up", [TALK], [true, true])


func _check_misty_secret() -> void:
	print("[misty secret]")
	_check(_step() == 0.25, "the doc's 25 %")
	var runs := 300
	var duo := [&"vilgane", &"kalilk"]
	var foes := [&"ravbak", &"skorpis"]
	var now := await _sample(duo, foes, 0, &"misty_secret", 0, 50)
	_check(now["meditate"] == [0, 0], "nobody Meditates more on the turn it is used")
	var s := await _sample(duo, foes, 0, &"misty_secret", 0, runs, 2)
	_check(
		_near(s["meditate"][0], _step(), runs),
		"next turn a rival Meditates by the step (%d)" % s["meditate"][0]
	)
	_check(
		_near(s["meditate"][1], _step(), runs), "...and so does the other (%d)" % s["meditate"][1]
	)
	_check(s["talk"][0] == 0 and s["talk"][1] == 0, "nobody Talks")
	var object := EncounterAction.Kind.USE_OBJECT
	await _check_following_turns(duo, foes, &"misty_secret", [MEDITATE, object], [true, true])
	# The player reads it before using it, and in the log when it is used in vain.
	var desc := _ability(&"misty_secret").desc_key()
	_check(tr(desc) != desc, "the player is told what it does, and that it does not add up")
	var m := _encounter(duo, foes, 5)
	var user: EncounterIndividual = m.players[0]
	var use := EncounterAction.use_ability(_ability(&"misty_secret"), [])
	(m.agent_for(user) as Player).queued = [use, use]
	await m.run(3)
	var said: String = (
		tr("LOG_WEIGHT_ALREADY")
		% [tr(_ability(&"misty_secret").name_key()), m.rivals[0].display_name()]
	)
	_check("\n".join(m.encounter_log).count(said) == 1, "...the log says so once per rival")
	m.free()


func _check_giving_the_floor() -> void:
	print("[giving the floor]")
	await _check_following_turns(
		[&"korig", &"kalilk"], [&"ravbak", &"skorpis"], &"giving_the_floor", [TALK], [true, false]
	)


func _check_ones_ethos() -> void:
	print("[one's ethos]")
	# akturlin and ravbak share an origin; vilgane does not.
	var runs := 1000
	var duo := [&"akturlin", &"kalilk"]
	var foes := [&"ravbak", &"vilgane"]
	var s := await _sample(duo, foes, 0, &"one_s_ethos", 0, runs)
	var step := BalanceData.current().ethos_talk_bonus
	_check(step == 0.05, "the doc's 5 %")
	_check(
		_near(s["talk"][0], step, runs),
		"a rival of the user's origin Talks 5 %% more (%d of %d)" % [s["talk"][0], runs]
	)
	_check(s["talk"][0] > 0, "...and does Talk")
	_check(s["talk"][1] == 0, "a rival of another origin does not")
	var held := await _weights_after_two_rounds(duo, foes, 0, &"one_s_ethos")
	_check(held == [1, 0], "it holds for the rest of the encounter (%s)" % [held])


func _check_business_card() -> void:
	print("[business card]")
	# hibulus and fliritus share an origin; ravbak does not. The user is the SECOND player, so that
	# a Talk "to it" is not merely the first target.
	var runs := 300
	var duo := [&"kalilk", &"hibulus"]
	var foes := [&"fliritus", &"ravbak"]
	var now := await _sample(duo, foes, 1, &"business_card", 0, 50)
	_check(now["talk"] == [0, 0], "nobody Talks more on the turn it is used")
	var s := await _sample(duo, foes, 1, &"business_card", 0, runs, 2)
	_check(
		_near(s["talk"][0], BalanceData.current().business_card_talk_bonus, runs),
		"a rival of the user's origin Talks 25 %% more next turn (%d of %d)" % [s["talk"][0], runs]
	)
	_check(s["talk"][0] == s["talk_at_user"][0], "...and always to the user")
	_check(s["talk"][1] == 0, "a rival of another origin does not")
	var held := await _weights_after_two_rounds(duo, foes, 1, &"business_card")
	_check(held == [0, 0], "it runs out with that turn (%s)" % [held])


# --------------------------------------------------------------------------
# Replays
# --------------------------------------------------------------------------


func _check_no_weight_no_draw() -> void:
	print("[no weight, no draw]")
	var m := _encounter([&"kalilk", &"fliritus"], [&"ravbak", &"skorpis"], 3)
	# The rival's own choice now draws too; what is checked is the weights' draw alone.
	var before := m.rng.state
	var agent := AutoAgent.new()
	agent._weighted_action(m.rivals[0], m)
	_check(m.rng.state == before, "with no weight, the weights consume no random number")
	m.rivals[0].add_action_weight(MEDITATE, 0.5)
	agent._weighted_action(m.rivals[0], m)
	_check(m.rng.state != before, "...and with a weight they consume one")
	m.free()


func _check_same_seed_same_choices() -> void:
	print("[determinism]")
	var logs: Array = []
	for i in 2:
		var m := _encounter([&"hibulus", &"kalilk"], [&"fliritus", &"ravbak"], 99)
		_play(m, m.players[0], _ability(&"business_card"), m.players[0])
		await m.run(3)
		logs.append(m.encounter_log)
		m.free()
	_check(logs[0] == logs[1] and not logs[0].is_empty(), "same seed, same choices and log")
