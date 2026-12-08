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
	print("[native abilities first, no endless repeat]")
	var m := _encounter([&"kalilk"], 19)
	var r: EncounterIndividual = m.rivals[0]
	var native: AbilityData = m.resolve_ability(r.species.origin_abilities[0])
	var target: EncounterIndividual = m.players[0]
	var as_native := RivalTactics.ability_score(r, native, target, m)
	r.species = r.species.duplicate()
	r.species.origin_abilities = []
	var as_learned := RivalTactics.ability_score(r, native, target, m)
	_check(as_native > as_learned, "native %.2f > learned %.2f" % [as_native, as_learned])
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
