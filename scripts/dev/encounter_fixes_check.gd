## Headless check of encounter rules that were once wrong in a way no other check could see:
## a damage redirection that never ended, a departed individual still hit through what it did
## before leaving, a Talk to one's own teammate paying out rival IFP, talent lines that never
## reached the screen, the duo's end-of-encounter talents working for a rival too, the AI
## using an action its talent had taken off its menu, disarray forcing a Meditate that PSY
## forbids, and a locked DEN reported as damage taken.
##
## Run with: Godot --headless --path . res://scenes/dev/encounter_fixes_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends Node

const ABILITY_DIR := "res://data/abilities/"
const AfflictionState := preload("res://scripts/exploration/mechanisms/affliction_state.gd")

var _fails: Array[String] = []


## Plays queued actions, then passes.
class Player:
	extends EncounterAgent
	var queued: Array = []

	func decide(individual: EncounterIndividual, _manager: EncounterManager) -> EncounterAction:
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  OK   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fails.append(label)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_redirect_is_spent()
	await _check_redirect_runs_out()
	await _check_departure_forgotten()
	await _check_teammate_talk()
	await _check_talents_serve_the_duo()
	await _check_ai_respects_the_menu()
	await _check_disarray_respects_psy()
	await _check_locked_den()
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)


# --------------------------------------------------------------------------
# Scaffolding
# --------------------------------------------------------------------------


## Two players and two rivals, in the order [p0, p1, r0, r1]. Everyone passes until told
## otherwise. The caller frees it.
func _encounter(
	player_ids: Array = [&"kalilk", &"fliritus"], rival_ids: Array = [&"ravbak", &"skorpis"]
) -> EncounterManager:
	var all: Array = []
	for id in player_ids:
		all.append(EncounterManager.make_individual(id, true))
	for id in rival_ids:
		all.append(EncounterManager.make_individual(id, false))
	var m := EncounterManager.new()
	m.setup([all[0], all[1]], [all[2], all[3]], 20261203)
	m.timeline.order = all.duplicate()
	for individual in all:
		m.set_agent(individual, Player.new())
	return m


func _play(m: EncounterManager, who: EncounterIndividual, actions: Array) -> void:
	(m.agent_for(who) as Player).queued = actions


## A plain attack with no script of its own: the generic damage effect.
func _hit() -> AbilityData:
	var a := AbilityData.new()
	a.id = &"test_hit"
	a.energy = GameEnums.Energy.HEAT
	a.base_damage = 10
	a.tags = PackedStringArray(["damage"])
	return a


func _use(ability: AbilityData, target: EncounterIndividual) -> EncounterAction:
	return EncounterAction.use_ability(ability, [target])


## The kind of each action `who` plays, appended as the encounter goes. One per encounter, as
## [method _den_after_turns].
func _kinds_played(m: EncounterManager, who: EncounterIndividual) -> Array:
	var kinds := []
	m.turn_taken.connect(_on_turn_kind.bind(who, kinds))
	return kinds


func _on_turn_kind(actor, action, _lines, who, kinds: Array) -> void:
	if actor == who:
		kinds.append(action.kind)


## `watched`'s DEN at the end of each turn, by whose turn it was (individual -> [DEN, ...]),
## filled in as the encounter goes. One per encounter: Godot takes a second connection of the
## same method for a duplicate, whatever it is bound to.
func _den_after_turns(m: EncounterManager, watched: EncounterIndividual) -> Dictionary:
	var dens := {}
	m.turn_taken.connect(_on_turn_den.bind(watched, dens))
	return dens


func _on_turn_den(actor, _action, _lines, watched, dens: Dictionary) -> void:
	if not dens.has(actor):
		dens[actor] = []
	dens[actor].append(watched.den)


# --------------------------------------------------------------------------
# Redirection: Victimism sends ONE hit to the teammate, and only until its user's next turn
# --------------------------------------------------------------------------


func _check_redirect_is_spent() -> void:
	print("[a redirection is spent by the hit it redirects]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	var r0: EncounterIndividual = m.rivals[0]
	var r1: EncounterIndividual = m.rivals[1]
	_play(m, p0, [_use(load(ABILITY_DIR + "victimism.tres"), p0)])
	_play(m, r0, [_use(_hit(), p0)])
	_play(m, r1, [_use(_hit(), p0)])
	var p1_before := p1.den
	var dens := _den_after_turns(m, p0)
	await m.run(1)
	_check(p1.den < p1_before, "the first hit lands on the teammate")
	_check(dens[r1][0] < dens[r0][0], "the second lands on the user (%s)" % [dens.values()])
	m.free()


func _check_redirect_runs_out() -> void:
	print("[an unused redirection runs out at its user's next turn]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	var r0: EncounterIndividual = m.rivals[0]
	_play(m, p0, [_use(load(ABILITY_DIR + "victimism.tres"), p0)])
	# r0 passes in round 1, then hits the user in round 2, after the user's next turn.
	_play(m, r0, [EncounterAction.of_kind(EncounterAction.Kind.PASS, [r0]), _use(_hit(), p0)])
	var p1_before := p1.den
	var dens := _den_after_turns(m, p0)
	await m.run(2)
	var by_round: Array = dens[m.rivals[1]]
	_check(p1.den == p1_before, "the teammate is left alone")
	_check(by_round[1] < by_round[0], "the user takes the hit itself (%s)" % [by_round])
	m.free()


# --------------------------------------------------------------------------
# Leaving: nobody keeps a handle on an individual that is gone
# --------------------------------------------------------------------------


func _check_departure_forgotten() -> void:
	print("[an individual that left takes nothing for what it did before]")
	# Driven by hand rather than through run(): the end of an encounter releases every
	# cross-reference anyway, which would hide what the withdrawal left behind.
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var r0: EncounterIndividual = m.rivals[0]
	m._make_context(r0, _hit(), [p0]).deal_damage(p0, 10)
	_check(p0.last_damager == r0, "the rival is the user's last attacker")
	p0.redirect_to = r0
	m.withdraw(r0, EncounterManager.FLED)
	var eth := r0.eth
	var den := r0.den
	var p0_den := p0.den
	m._make_context(m.rivals[0], _hit(), [p0]).deal_damage(p0, 10)
	_check(r0.den == den and p0.den < p0_den, "a hit redirected to it lands on the user")
	# The departed rival as the user's last attacker, which the hit above has just overwritten.
	p0.last_damager = r0
	var ctx := m._make_context(p0, load(ABILITY_DIR + "cold_wave.tres"), [])
	load("res://scripts/encounter/effects/abilities/cold_wave.gd").new().execute(ctx)
	_check(r0.eth == eth and r0.den == den, "Cold Wave leaves a departed attacker alone")
	m._release_individuals()
	m.free()


# --------------------------------------------------------------------------
# Talk to one's teammate (Serene Waves): healing, but no rival IFP, and the line is shown
# --------------------------------------------------------------------------


func _check_teammate_talk() -> void:
	print("[talking to one's teammate]")
	var m := _encounter([&"spodra", &"kalilk"])
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	p1.den = 10
	_play(m, p0, [EncounterAction.of_kind(EncounterAction.Kind.TALK, [p1])])
	var earned := []
	m.ifp_earned.connect(func(species, _action, _f, _e, _y): earned.append(species))
	var noted := []
	m.line_noted.connect(func(line): noted.append(line))
	await m.run(1)
	_check(p1.den > 10, "Serene Waves heals the teammate")
	_check(m.history.side_helped_recently(true), "and the history records it as help")
	_check(earned.is_empty(), "no IFP is earned (%s)" % [earned])
	_check(not m.last_talk_effective, "and it counts as no effective dialogue with a rival")
	_check(noted.size() == 1, "the talent's line reaches the screen (%s)" % [noted])
	m.free()


# --------------------------------------------------------------------------
# Restore and Trick to Reveal: "player characters regain", a reveal "on the map"
# --------------------------------------------------------------------------


func _check_talents_serve_the_duo() -> void:
	print("[the end-of-encounter talents serve the duo only]")
	var m := _encounter([&"kalilk", &"fliritus"], [&"akturlin", &"erzelak"])
	var akturlin: EncounterIndividual = m.rivals[0]
	akturlin.den = 10
	var reveals := [0]
	m.map_reveal = func():
		reveals[0] += 1
		return true
	m.last_talk_effective = true
	m._finish(&"timeout")
	_check(akturlin.den == 10, "a rival akturlin's Restore heals no rival")
	_check(reveals[0] == 0, "a rival érzélak's Trick to Reveal reveals nothing")
	m.free()

	m = _encounter([&"akturlin", &"kalilk"])
	var p0: EncounterIndividual = m.players[0]
	var p1: EncounterIndividual = m.players[1]
	p0.den = 10
	p1.den = 10
	m.withdraw(p0, EncounterManager.FLED)
	m.withdraw(p1, EncounterManager.FLED)
	m._finish(&"fled")
	_check(p0.den > 10 and p1.den > 10, "a duo that fled still regains its DEN")
	m.free()


# --------------------------------------------------------------------------
# The AI plays only what its menu offers: no ability on a fopin's first round
# --------------------------------------------------------------------------


func _check_ai_respects_the_menu() -> void:
	print("[the AI uses no ability its menu has lost]")
	for is_player in [false, true]:
		var m := (
			_encounter([&"fopin", &"kalilk"], [&"ravbak", &"skorpis"])
			if is_player
			else _encounter([&"kalilk", &"fliritus"], [&"fopin", &"skorpis"])
		)
		var fopin: EncounterIndividual = m.players[0] if is_player else m.rivals[0]
		m.set_agent(fopin, AutoAgent.new())
		var kinds := _kinds_played(m, fopin)
		await m.run(1)
		_check(
			not kinds.has(EncounterAction.Kind.ABILITY),
			(
				"a %s fopin uses no ability on round 1 (%s)"
				% ["player" if is_player else "rival", kinds]
			)
		)
		m.free()


# --------------------------------------------------------------------------
# Disarray cannot force what the menu refuses: Meditate while poisoned above PSY 40
# --------------------------------------------------------------------------


func _check_disarray_respects_psy() -> void:
	print("[disarray forces no Meditate that PSY forbids]")
	const ROUNDS := 20
	var saved_psy := GameSession.psy_score
	GameSession.psy_score = 60
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var aff := AfflictionState.new(1)
	aff.add_poison(ROUNDS, 1)
	var every_move: Array[bool] = []
	for i in ROUNDS:
		every_move.append(true)
	aff._disarray_queue = every_move
	p0.affliction = aff
	var talks := []
	for i in ROUNDS:
		talks.append(EncounterAction.of_kind(EncounterAction.Kind.TALK, [m.rivals[0]]))
	_play(m, p0, talks)
	var kinds := _kinds_played(m, p0)
	await m.run(ROUNDS)
	_check(kinds.size() == ROUNDS, "every turn was played (%d)" % kinds.size())
	_check(
		not kinds.has(EncounterAction.Kind.MEDITATE),
		"none of them was turned into Meditate (%s)" % [kinds]
	)
	GameSession.psy_score = saved_psy
	m.free()


# --------------------------------------------------------------------------
# A locked DEN: the hit is not reported, counted, reflected or reacted to as damage
# --------------------------------------------------------------------------


func _check_locked_den() -> void:
	print("[a hit on a locked DEN is no damage]")
	var m := _encounter()
	var p0: EncounterIndividual = m.players[0]
	var r0: EncounterIndividual = m.rivals[0]
	p0.lock_den()
	p0.set_reflect()
	var ctx := m._make_context(r0, _hit(), [p0])
	var den := p0.den
	var r0_den := r0.den
	ctx.deal_damage(p0, 10)
	_check(p0.den == den, "the DEN does not move")
	_check(ctx.damage_dealt == 0, "no damage is counted (%d)" % ctx.damage_dealt)
	_check(r0.den == r0_den, "Reflux sends nothing back")
	_check(p0.last_damager == null, "the rival did not cost it anything")
	var damage_line := TranslationServer.translate("LOG_DAMAGE") % [10, p0.display_name()]
	_check(not ctx.log_lines.has(damage_line), "the log does not announce 10 damage")
	m._release_individuals()
	m.free()
