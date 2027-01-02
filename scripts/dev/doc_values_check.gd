## Headless check of what the doc's comments settled at the end of 2026: Anti-Stress and its three
## effects, Libation's 7 DEN, Denial of Choice's 25, Insatiability gaining what it really dealt,
## Strict Audit unavailable after devitalising its target, and the Talker chance a dungeon adds.
##
## Run with: Godot --headless --path . res://scenes/dev/doc_values_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")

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
	_no_coal_vetch()
	await _check_anti_stress()
	await _check_libation()
	await _check_denial_of_choice()
	await _check_insatiability()
	await _check_strict_audit()
	_check_ability_values()
	_check_talker_bonus()
	await _check_talker_bonus_from_the_map()
	_finish()


## [p0, p1, r0, r1], everyone passing until told otherwise and exposing no weakness; the players own
## two notices. The caller frees it.
func _encounter() -> EncounterManager:
	var all: Array = []
	for id in [&"kalilk", &"fliritus"]:
		all.append(EncounterManager.make_individual(id, true))
	for id in [&"ravbak", &"skorpis"]:
		all.append(EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup([all[0], all[1]], [all[2], all[3]], 20261229)
	m.timeline.order = all.duplicate()
	m.inventory_view = func() -> Dictionary: return {&"notice": 2}
	for f in all:
		m.set_agent(f, Player.new())
		_expose(f, GameEnums.Energy.NONE)
	return m


func _ability(id: StringName) -> AbilityData:
	return load(ABILITY_DIR + "%s.tres" % id)


func _expose(who: EncounterIndividual, energy: GameEnums.Energy) -> void:
	who.override_weakness(energy, null, EncounterIndividual.FOR_ENCOUNTER)


func _play(m: EncounterManager, who: EncounterIndividual, id: StringName, targets: Array) -> void:
	(m.agent_for(who) as Player).queued = [EncounterAction.use_ability(_ability(id), targets)]


func _weakness(m: EncounterManager, who: EncounterIndividual) -> GameEnums.Energy:
	return who.active_weakness(m.timeline.position_of(who))


func _check_anti_stress() -> void:
	print("[anti-stress]")
	var anti_stress := _ability(&"anti_stress")
	var worth: int = (load("res://data/objects/notice.tres") as ObjectData).heal_amount()
	for energy in [GameEnums.Energy.HEAT, GameEnums.Energy.TOXIC]:
		var m := _encounter()
		var p0: EncounterIndividual = m.players[0]
		var spent: Array = []
		m.object_consumed.connect(func(id): spent.append(id))
		_expose(p0, energy)
		p0.den = 40
		_play(m, p0, &"anti_stress", [])
		await m.run(1)
		_check(p0.den == 40 + worth, "Heat or Toxic: the user gains DEN (%d)" % p0.den)
		_check(spent == [&"notice"], "...for one object of the inventory (%s)" % [spent])
		m.free()

	for energy in [GameEnums.Energy.FLUID, GameEnums.Energy.ARCANE]:
		var m := _encounter()
		var p0: EncounterIndividual = m.players[0]
		var p1: EncounterIndividual = m.players[1]
		var r0: EncounterIndividual = m.rivals[0]
		_expose(p0, energy)
		_expose(p1, GameEnums.Energy.HEAT)
		_expose(r0, GameEnums.Energy.HEAT)
		p0.den = 40
		_play(m, p0, &"anti_stress", [])
		# "This turn": looked at while it lasts.
		var exposed := {}
		m.turn_taken.connect(
			func(who, _action, _lines):
				if who == p0:
					for f in [p0, p1, r0]:
						exposed[f] = _weakness(m, f)
		)
		await m.run(1)
		var none := GameEnums.Energy.NONE
		_check(
			exposed[p0] == none and exposed[p1] == none,
			"Fluid or Arcane: neither player character has a weakness"
		)
		_check(_weakness(m, r0) == GameEnums.Energy.HEAT, "...a rival keeps its own")
		_check(p0.den == 40, "...and nobody is healed")
		m.free()

	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	_expose(p0, GameEnums.Energy.CRYSTAL)
	_play(m, p0, &"anti_stress", [])
	await m.run(1)
	_check(p0.departure == EncounterManager.FLED, "Crystal: the user runs away")
	_check(m.players.size() == 1, "...alone")
	m.free()

	m = _encounter()
	p0 = m.players[0]
	var r0: EncounterIndividual = m.rivals[0]
	p0.ability_ids.append(&"anti_stress")
	_expose(p0, GameEnums.Energy.HEAT)
	_check(m.can_play(p0, anti_stress), "usable with an object to destroy")
	m.inventory_view = func() -> Dictionary: return {}
	_check(not m.can_play(p0, anti_stress), "...not without one")
	r0.carried_objects.assign([&"notice"])
	_expose(r0, GameEnums.Energy.HEAT)
	_check(m.can_play(r0, anti_stress), "a rival pays with an object it carries")
	_expose(r0, GameEnums.Energy.CRYSTAL)
	_check(not m.can_play(r0, anti_stress), "...but does not leave by it")
	m.free()


func _check_libation() -> void:
	print("[libation]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var r0: EncounterIndividual = m.rivals[0]
	p0.den = 40
	r0.den = 40
	_play(m, p0, &"libation", [r0])
	await m.run(1)
	_check(p0.den == 47 and r0.den == 47, "both gain 7 DEN (%d, %d)" % [p0.den, r0.den])
	m.free()


func _check_denial_of_choice() -> void:
	print("[denial of choice]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	p0.den = 10
	_play(m, p0, &"denial_of_choice", [])
	await m.run(1)
	_check(p0.den == 35, "the user gains 25 DEN (%d)" % p0.den)
	m.free()


func _check_insatiability() -> void:
	print("[insatiability]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	p0.den = 10
	_expose(m.rivals[0], GameEnums.Energy.FLUID)  # struck: it gives more than the others
	var others: Array = [m.players[1], m.rivals[0], m.rivals[1]]
	var before: Array = others.map(func(f): return f.den)
	_play(m, p0, &"insatiability", [])
	await m.run(1)
	var taken := 0
	var least := 1000
	for i in others.size():
		var lost: int = before[i] - others[i].den
		taken += lost
		least = mini(least, lost)
	var small := BalanceData.current().damage(&"small")
	_check(least >= small, "everyone else loses at least %d DEN (%d)" % [small, least])
	_check(taken > 3 * small, "...more where a modifier applies (%d in all)" % taken)
	_check(p0.den == 10 + taken, "...and the user gains exactly that (%d)" % p0.den)
	_check(p0.eth == 0, "...then has no ETH left")
	m.free()


func _check_strict_audit() -> void:
	print("[strict audit]")
	var audit := _ability(&"strict_audit")
	for kills in [true, false]:
		var m := _encounter()
		var p0: EncounterIndividual = m.players[0]
		var r0: EncounterIndividual = m.rivals[0]
		p0.ability_ids.append(&"strict_audit")
		r0.den = 1 if kills else r0.max_den
		_play(m, p0, &"strict_audit", [r0])
		var usable: Array = []
		m.turn_started.connect(
			func(who):
				if who == p0:
					usable.append(m.can_play(p0, audit))
		)
		await m.run(3)
		_check(r0.is_dissolved() == kills, "the target is devitalised: %s" % kills)
		_check(usable[1] != kills, "...so it is usable on the user's next turn: %s" % usable[1])
		_check(usable[2], "...and on the one after")
		m.free()


func _check_talker_bonus() -> void:
	print("[the dungeon's Talker chance]")
	var m := _encounter()
	var r0: EncounterIndividual = m.rivals[0]
	r0.species = r0.species.duplicate()
	r0.species.talker_chance = 0.3
	_check(is_equal_approx(m.talker_chance(r0), 0.3), "nothing added by default")
	m.talker_chance_bonus = 0.1
	_check(is_equal_approx(m.talker_chance(r0), 0.4), "+10 points where rivals talk more")
	m.talker_chance_bonus = -0.1
	_check(is_equal_approx(m.talker_chance(r0), 0.2), "-10 points where they talk less")
	r0.species.talker_chance = 0.05
	_check(is_zero_approx(m.talker_chance(r0)), "...never under 0")
	r0.species.talker_chance = 0.0
	m.talker_chance_bonus = 0.1
	_check(is_zero_approx(m.talker_chance(r0)), "a species that never talks still does not")
	m.free()


## The dungeon's setting has to travel from its config to the encounter opened in it. Last, since it
## leaves the encounter screen open.
func _check_talker_bonus_from_the_map() -> void:
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var dm = scene.get_node("DungeonManager")
	dm.config = DungeonConfig.new()
	dm.config.talker_chance_bonus = 0.1
	var group = RIVAL_SCENE.instantiate()
	group.members.append(RivalMember.new(&"ravbak", 60, 40))
	group.position = dm.tile_to_world(Vector3i(3, 0, 1))
	dm.add_child(group)
	await get_tree().process_frame
	scene._open_encounter(group, false)
	var ui = TransitionManager._encounter
	var given: float = ui._manager.talker_chance_bonus if ui != null else 0.0
	_check(is_equal_approx(given, 0.1), "the encounter gets its dungeon's own (%.2f)" % given)
	if ui != null:
		ui.queue_free()
	scene.queue_free()
	await get_tree().process_frame


## Cost, energy and damage as the abilities' pages give them.
func _check_ability_values() -> void:
	print("[ability values]")
	var e := GameEnums.Energy
	var c := GameEnums.Cost
	var expected := {
		&"critical_mass": [c.A_LOT, e.NONE, 5],
		&"squall": [c.MEDIUM, e.HEAT, 7],
		&"role_model": [c.NORMAL, e.FLUID, -1],
		&"strong_gust": [c.NORMAL, e.HEAT, 10],
		&"strict_audit": [c.NORMAL, e.ARCANE, 10],
		&"spirit_searching": [c.NORMAL, e.VARIABLE, -1],
	}
	for id in expected:
		var a := _ability(id)
		_check([a.cost, a.energy, a.base_damage] == expected[id], "%s: as its page says" % id)
	for id in [&"lulupea", &"vernal"]:
		var species: SpeciesData = load("res://data/species/%s.tres" % id)
		_check(species.also_used_abilities.has(&"critical_mass"), "%s uses Critical Mass" % id)
