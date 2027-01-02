## Headless check of how rivals choose their action (`scripts/encounter/agents/rival_tactics.gd`):
## they no longer play the same ability every turn, they reach for their non-damaging abilities,
## they Talk on their variety's chance, they Meditate when short of ETH, they prefer a hit on an
## exposed weakness, their native abilities, and not repeating themselves — and a fixed seed still
## gives the same choices.
##
## Run with: Godot --headless --path . res://scenes/dev/rival_decisions_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const RivalTactics := preload("res://scripts/encounter/agents/rival_tactics.gd")

## Decisions drawn per measurement.
const DRAWS := 400


## A player that only passes: the rivals are what is under test.
class Passer:
	extends "res://scripts/encounter/agents/encounter_agent.gd"

	func decide(individual: EncounterIndividual, _manager: EncounterManager) -> EncounterAction:
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_check_variety()
	_check_talk()
	_check_slick_merchant()
	_check_meditate()
	_check_weakness()
	_check_native_and_repeat()
	_check_same_seed()
	_finish()


## Two passive players against the given rivals, order [players..., rivals...].
func _encounter(rival_ids: Array, seed: int) -> EncounterManager:
	var ps: Array = [
		EncounterManager.make_individual(&"ravbak", true),
		EncounterManager.make_individual(&"razel", true)
	]
	var rs: Array = []
	for id in rival_ids:
		rs.append(EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup(ps, rs, seed)
	m.timeline.order = ps + rs
	for p in ps:
		m.set_agent(p, Passer.new())
	return m


## What `rival` decides over [constant DRAWS] turns, as label -> count. Deciding changes nothing
## but the rng, so the same situation is asked again and again.
func _tally(m: EncounterManager, rival: EncounterIndividual) -> Dictionary:
	var counts := {}
	for i in DRAWS:
		var label := _label(m.default_agent.decide(rival, m))
		counts[label] = counts.get(label, 0) + 1
	return counts


func _label(action: EncounterAction) -> String:
	if action.kind == EncounterAction.Kind.ABILITY:
		return String(action.ability.id)
	return EncounterAction.Kind.keys()[action.kind]


func _check_variety() -> void:
	print("[rivals vary their actions]")
	var expected := {
		&"skorpis": [&"unavailability", &"hardening"],
		&"kalilk": [&"deflection"],
	}
	for id in expected:
		var m := _encounter([id], 7)
		var counts := _tally(m, m.rivals[0])
		_check(counts.size() >= 3, "%s plays at least 3 different actions (%s)" % [id, counts])
		var reached := false
		for aid in expected[id]:
			if counts.has(String(aid)):
				reached = true
		_check(reached, "%s reaches for %s" % [id, expected[id]])
		var top := 0
		for k in counts:
			top = maxi(top, counts[k])
		_check(top < DRAWS * 0.8, "%s does not play one action 80 %% of the time" % id)
		m.free()


func _check_talk() -> void:
	print("[Talk on the variety's chance]")
	var m := _encounter([&"skorpis"], 11)
	var r: EncounterIndividual = m.rivals[0]
	r.species = r.species.duplicate()
	r.species.talker_chance = 0.5
	var high: int = _tally(m, r).get("TALK", 0)
	r.species.talker_chance = 0.0
	var low: int = _tally(m, r).get("TALK", 0)
	_check(high > low, "a talkative variety Talks more (%d vs %d)" % [high, low])
	var expected := RivalTactics.talk_chance(r, m) * DRAWS
	_check(
		absf(low - expected) < DRAWS * 0.06,
		"with no Talker chance, about the default chance (%d, expected %d)" % [low, expected]
	)
	m.free()


## Slick Merchant: "for each encounter's first 3 turns, rivals are 15% more likely to Talk" — 15
## points on the rival's own chance, one helping per bearer on the other side.
func _check_slick_merchant() -> void:
	print("[Slick Merchant makes rivals Talk]")
	var plain_m := _encounter([&"skorpis"], 11)
	var plain := RivalTactics.talk_chance(plain_m.rivals[0], plain_m)
	plain_m.round_number = 1
	var plain_talks: int = _tally(plain_m, plain_m.rivals[0]).get("TALK", 0)
	plain_m.free()
	for bearers in [1, 2]:
		var m := _merchants([&"fopin", &"fopin" if bearers == 2 else &"razel"], &"skorpis")
		var r: EncounterIndividual = m.rivals[0]
		for round_number in [1, 3]:
			m.round_number = round_number
			_check(
				is_equal_approx(RivalTactics.talk_chance(r, m), plain + 0.15 * bearers),
				"%d bearer(s), round %d: +%d points" % [bearers, round_number, 15 * bearers]
			)
		var talks: int = _tally(m, r).get("TALK", 0)
		_check(talks > plain_talks, "it Talks more often (%d vs %d)" % [talks, plain_talks])
		_check(
			is_equal_approx(m.talker_chance(r), r.species.talker_chance),
			"the chance that the bearer's own Talk works is left alone"
		)
		m.round_number = 4
		_check(is_equal_approx(RivalTactics.talk_chance(r, m), plain), "round 4: nothing more")
		m.round_number = 1
		r.mood.shift(Vector2i(-8, 0))
		_check(RivalTactics.talk_chance(r, m) == 0.0, "a closed rival still never Talks")
		m.free()
	# Carried by a rival, it is its own rivals, the player characters, that it speaks of.
	var theirs := _merchants([&"ravbak", &"razel"], &"fopin")
	theirs.round_number = 1
	var with_it := RivalTactics.talk_chance(theirs.rivals[0], theirs)
	theirs.round_number = 4
	_check(
		is_equal_approx(with_it, RivalTactics.talk_chance(theirs.rivals[0], theirs)),
		"a rival bearer is not made likelier to Talk itself"
	)
	theirs.free()


func _merchants(player_ids: Array, rival_id: StringName) -> EncounterManager:
	var ps: Array = []
	for id in player_ids:
		ps.append(EncounterManager.make_individual(id, true))
	var m := EncounterManager.new()
	m.setup(ps, [EncounterManager.make_individual(rival_id, false)], 11)
	return m


func _check_meditate() -> void:
	print("[Meditate when short of ETH]")
	var m := _encounter([&"kalilk"], 13)
	var r: EncounterIndividual = m.rivals[0]
	var full: int = _tally(m, r).get("MEDITATE", 0)
	r.eth = 0
	var empty: int = _tally(m, r).get("MEDITATE", 0)
	_check(empty > full, "an empty ETH Meditates more (%d vs %d)" % [empty, full])
	m.free()


func _check_weakness() -> void:
	print("[a hit on an exposed weakness scores higher]")
	var m := _encounter([&"skorpis"], 17)
	var r: EncounterIndividual = m.rivals[0]
	var hit: AbilityData = null
	for a in m.usable_abilities(r):
		if a.tags.has("damage") and a.energy != GameEnums.Energy.NONE:
			hit = a
			break
	_check(hit != null, "skorpis has a damaging ability with an energy")
	if hit != null:
		var target: EncounterIndividual = m.players[0]
		target.override_weakness(GameEnums.Energy.NONE, target, 99)
		var plain := RivalTactics.ability_score(r, hit, target, m)
		target.override_weakness(hit.energy, target, 99)
		var exposed := RivalTactics.ability_score(r, hit, target, m)
		_check(exposed > plain, "on its weakness: %.2f > %.2f" % [exposed, plain])
		target.den = 1
		var finishing := RivalTactics.ability_score(r, hit, target, m)
		_check(finishing > exposed, "a finishing blow scores higher still: %.2f" % finishing)
	m.free()


func _check_native_and_repeat() -> void:
	print("[commonly, sometimes, rarely; no endless repeat]")
	var m := _encounter([&"kalilk"], 19)
	var r: EncounterIndividual = m.rivals[0]
	var b := BalanceData.current()
	var native: AbilityData = m.resolve_ability(r.species.origin_abilities[0])
	if native.id == r.species.forlorn_ability:
		native = m.resolve_ability(r.species.origin_abilities[1])
	var target: EncounterIndividual = m.players[0]
	_check(RivalTactics.frequency(r, native) == b.rival_weight_commonly, "a native: commonly")
	var forlorn: AbilityData = m.resolve_ability(r.species.forlorn_ability)
	_check(
		RivalTactics.frequency(r, forlorn) == b.rival_weight_rarely,
		"the Forlorn one, for an ordinary rival: rarely"
	)
	var as_native := RivalTactics.ability_score(r, native, target, m)
	r.species = r.species.duplicate()
	r.species.origin_abilities = []
	_check(RivalTactics.frequency(r, native) == b.rival_weight_sometimes, "learned: sometimes")
	var as_learned := RivalTactics.ability_score(r, native, target, m)
	_check(
		is_equal_approx(as_native, as_learned),
		"what an ability does scores the same, native or not (%.2f, %.2f)" % [as_native, as_learned]
	)
	# The frequency is a factor on the draw weight, after the sharpness: the ratio holds whole.
	var one := {
		"action": EncounterAction.of_kind(EncounterAction.Kind.MEDITATE),
		"score": 1.0,
		"frequency": 1.0,
	}
	var tenth := {
		"action": EncounterAction.of_kind(EncounterAction.Kind.PASS), "score": 1.0, "frequency": 0.1
	}
	var picks := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 2000:
		if RivalTactics.choose([one, tenth], rng).kind == EncounterAction.Kind.PASS:
			picks += 1
	_check(
		absf(picks / 2000.0 - 1.0 / 11.0) < 0.02,
		"a frequency of 0.1 gives 1 pick in 11 (%d/2000)" % picks
	)
	m.history.begin_round(1)
	m.history.record_turn(
		r, EncounterAction.use_ability(native, [target]), 0, GameEnums.Energy.NONE
	)
	m.history.begin_round(2)
	var repeated := RivalTactics.ability_score(r, native, target, m)
	_check(repeated < as_learned, "played last turn: %.2f < %.2f" % [repeated, as_learned])
	m.free()


func _check_same_seed() -> void:
	print("[a fixed seed replays the same choices]")
	var a := _encounter([&"skorpis", &"fliritus"], 23)
	var b := _encounter([&"skorpis", &"fliritus"], 23)
	var same := true
	for i in 60:
		var r := i % 2
		if (
			_label(a.default_agent.decide(a.rivals[r], a))
			!= _label(b.default_agent.decide(b.rivals[r], b))
		):
			same = false
	_check(same, "same seed, same decisions")
	a.free()
	b.free()
