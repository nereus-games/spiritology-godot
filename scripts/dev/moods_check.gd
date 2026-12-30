## Headless check of rivals' moods (`scripts/moods/mood.gd`, `encounter_moods.gd`): the adjective
## each pair of axis values makes, what a starting mood is made of, a locked mood, what each event
## of an encounter moves and how often, and what the mood changes in a rival's choices.
##
## Run with: Godot --headless --path . res://scenes/dev/moods_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const RivalMember := preload("res://scripts/exploration/rival_member.gd")
const RivalSpawner := preload("res://scripts/exploration/rival_spawner.gd")
const RivalTactics := preload("res://scripts/encounter/agents/rival_tactics.gd")

## The design doc's "Default Mood" of every species.
const DEFAULT_MOODS := {
	"SHY": [&"firulis"],
	"SERENE": [&"lulupea", &"ravbak", &"sopiark", &"spodra"],
	"CURIOUS": [&"erdouss", &"fliritus", &"fonechal", &"gaiaz", &"korig", &"malcouli", &"oleni"],
	"CAUTIOUS": [&"akturlin", &"kurkab", &"sadakbia"],
	"INDIFFERENT": [&"hibulus", &"mastel", &"matzal"],
	"CONCERNED":
	[
		&"basipik",
		&"draka",
		&"erzelak",
		&"fopin",
		&"gelmi",
		&"jezal",
		&"kalilk",
		&"podargolo",
		&"skorpis",
		&"yadol"
	],
	"FEARFUL": [&"niyat", &"vilgane"],
	"WARY": [&"granop", &"razel", &"senskor", &"zuk"],
	"HOSTILE": [&"vernal", &"yilir"],
}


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
	_check_adjectives()
	_check_starting()
	_check_defaults()
	_check_appearance()
	_check_shifts()
	_check_state()
	_check_spawner()
	await _check_numbers()
	await _check_actions()
	await _check_hurt()
	await _check_conditions()
	await _check_losses()
	_check_talk_chance()
	_check_choice()
	_finish()


func _mood(listening: int, drive: int) -> Mood:
	return Mood.new(listening, drive)


## `rivals` against `players`, order [players..., rivals...], everyone passing unless told. The
## rivals start neutral on both axes, whatever their species' default.
func _encounter(player_ids: Array, rival_ids: Array) -> EncounterManager:
	var ps: Array = player_ids.map(func(id): return EncounterManager.make_individual(id, true))
	var rs: Array = rival_ids.map(func(id): return EncounterManager.make_individual(id, false))
	for r in rs:
		r.mood = _mood(0, 0)
	var m := EncounterManager.new()
	m.setup(ps, rs, 5)
	m.timeline.order = ps + rs
	for f in ps + rs:
		m.set_agent(f, Player.new())
	return m


func _play(m: EncounterManager, who: EncounterIndividual, actions: Array) -> void:
	(m.agent_for(who) as Player).queued = actions


func _axes(individual: EncounterIndividual) -> Array:
	return [individual.mood.listening, individual.mood.drive]


func _check_adjectives() -> void:
	print("[the nine adjectives]")
	var expected := {
		[4, -4]: "SHY",
		[2, 0]: "SERENE",
		[2, 2]: "CURIOUS",
		[1, -2]: "CAUTIOUS",
		[0, 0]: "INDIFFERENT",
		[-1, 2]: "CONCERNED",
		[-2, -2]: "FEARFUL",
		[-4, 1]: "WARY",
		[-3, 2]: "HOSTILE",
	}
	for axes in expected:
		var which := Mood.Adjective.keys()[_mood(axes[0], axes[1]).adjective()] as String
		_check(which == expected[axes], "%s is %s (%s)" % [axes, expected[axes], which])
	# The doc's example: hostile at -3/+2, still hostile one up, concerned two up.
	var m := _mood(-3, 2)
	m.shift(Vector2i(1, 0))
	_check(m.adjective() == Mood.Adjective.HOSTILE, "-3 brought to -2 stays hostile")
	m.shift(Vector2i(1, 0))
	_check(m.adjective() == Mood.Adjective.CONCERNED, "...and to -1 becomes concerned")
	for a in Mood.Adjective.values():
		var key := Mood.key_of(a)
		_check(TranslationServer.translate(key) != key, "%s has a name" % key)


func _check_starting() -> void:
	print("[the starting mood]")
	var sp: SpeciesData = GameData.species(&"razel").duplicate()
	sp.default_listening = 1
	sp.default_drive = 2
	var m := Mood.starting(sp)
	_check([m.listening, m.drive] == [1, 2], "the species' default")
	m = Mood.starting(sp, Vector2i(-1, 1))
	_check([m.listening, m.drive] == [0, 3], "...shifted by the dungeon's mood")
	m = Mood.starting(sp, Vector2i.ZERO, 10)
	_check(m.listening == 1, "PSY 10 changes nothing")
	m = Mood.starting(sp, Vector2i.ZERO, 11)
	_check(m.listening == 0, "PSY 11 takes 1 off its listening")
	m = Mood.aggressive()
	m.shift(Vector2i(4, -4))
	_check(
		m.adjective() == Mood.Adjective.HOSTILE and [m.listening, m.drive] == [-4, 4],
		"an aggressive rival is hostile at -4/+4, and stays so"
	)


## Every species starts from the adjective the doc gives it, each axis at the middle of its range.
func _check_defaults() -> void:
	print("[the species' default moods]")
	var listed: Array = []
	for adjective in DEFAULT_MOODS:
		for id in DEFAULT_MOODS[adjective]:
			listed.append(id)
			var species := GameData.species(id)
			if species == null:
				_check(false, "%s exists" % id)
				continue
			var m := Mood.starting(species)
			var which := Mood.Adjective.keys()[m.adjective()] as String
			_check(
				which == adjective and m.listening in [-3, 0, 3] and m.drive in [-3, 0, 3],
				"%s is %s (%s, %+d/%+d)" % [id, adjective, which, m.listening, m.drive]
			)
	var known: Array = GameData.all_species().map(func(sp): return sp.id)
	listed.sort()
	known.sort()
	_check(listed == known, "...and none is left out (%d of %d)" % [listed.size(), known.size()])


func _check_appearance() -> void:
	print("[what the duo looks like]")
	var ravbak: SpeciesData = GameData.species(&"ravbak")
	var razel: SpeciesData = GameData.species(&"razel")
	var saved := ravbak.shunned_by
	ravbak.shunned_by = &"razel"
	var m := _mood(0, 0)
	m.see(razel, [&"podargolo", &"ravbak"])
	_check(m.drive == -3 and m.afraid, "razél draws back from the species it shuns (%d)" % m.drive)
	_check(m.adjective() == Mood.Adjective.FEARFUL, "...and is fearful, its listening neutral")
	m.shift(Vector2i(0, 2))
	_check(m.adjective() != Mood.Adjective.FEARFUL, "...until its drive comes back to neutral")
	m.see(razel, [&"podargolo"])
	_check(m.drive == 2 and not m.afraid, "out of sight, only what it lived through is left")
	var other := _mood(0, 0)
	other.see(ravbak, [&"ravbak", &"podargolo"])
	_check(other.drive == 0, "ravbak does not flee itself")
	other.see(ravbak, [&"ravbak"], &"ravbak")
	_check(other.listening == 2, "its own species' costume opens it up")
	other.see(ravbak, [&"ravbak"])
	_check(other.listening == 0, "...a duo of its species alone does not")
	var locked := Mood.aggressive()
	locked.see(razel, [&"ravbak"], &"razel")
	_check([locked.listening, locked.drive] == [-4, 4], "a locked mood sees nothing")
	ravbak.shunned_by = saved


func _check_shifts() -> void:
	print("[the axes' ends]")
	var m := _mood(0, 3)
	m.shift(Vector2i(9, 9))
	_check([m.listening, m.drive] == [4, 4], "nothing goes past +4")
	m.shift(Vector2i(-1, -1))
	_check([m.listening, m.drive] == [3, 3], "...nor is saved up beyond it")


func _check_state() -> void:
	print("[kept between visits]")
	var m := _mood(-2, 3)
	m.under_half = true
	var back := Mood.unpack(JSON.parse_string(JSON.stringify(m.pack())))
	_check(
		[back.listening, back.drive, back.under_half, back.under_quarter] == [-2, 3, true, false],
		"a mood survives the save file"
	)
	_check(
		Mood.unpack(JSON.parse_string(JSON.stringify(Mood.aggressive().pack()))).locked, "...locked"
	)


func _check_spawner() -> void:
	print("[spawned rivals]")
	GameSession.psy_score = 0
	var config := DungeonConfig.new()
	config.possible_species = [&"mastel"]  # indifferent: 0 / 0 before the dungeon's
	config.mood_listening = -1
	var spawner := RivalSpawner.new(config, null, 3)
	var drawn: RivalMember = spawner.roll_composition()[0]
	_check(drawn.mood.listening == -1, "a drawn rival takes on the dungeon's mood")
	var group := RivalGroupData.new()
	var calm := RivalMemberData.new()
	calm.species_id = &"razel"
	var angry: RivalMemberData = calm.duplicate()
	angry.aggressive = true
	group.members = [calm, angry]
	group.imposes_mood = true
	group.mood_listening = 3
	var placed: Array = spawner._members_of(group)
	_check(placed[0].mood.listening == 3, "level design imposes the mood of a placed group")
	_check(placed[1].mood.locked, "...but an aggressive member stays hostile")


func _check_numbers() -> void:
	print("[outnumbering]")
	var cases := {
		1: -1,
		2: 0,
		3: 1,
	}
	for count in cases:
		var ids: Array = []
		for i in count:
			ids.append(&"razel")
		var m := _encounter([&"ravbak", &"skorpis"], ids)
		await m.run(3)
		_check(
			m.rivals[0].mood.drive == cases[count],
			"%d against 2: drive %+d, once (%d)" % [count, cases[count], m.rivals[0].mood.drive]
		)
		m.free()


func _check_actions() -> void:
	print("[Meditate, objects, Examine, Talk]")
	var m := _encounter([&"ravbak", &"skorpis"], [&"ravbak", &"razel"])
	var kin: EncounterIndividual = m.rivals[0]
	var own := EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [kin])
	_play(m, kin, [own])
	await m.run(1)
	_check(_axes(kin) == [1, 0], "a rival that meditates opens up (%s)" % [_axes(kin)])
	m.free()

	m = _encounter([&"ravbak", &"skorpis"], [&"ravbak", &"razel"])
	var p0: EncounterIndividual = m.players[0]
	_play(m, p0, [EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [p0])])
	await m.run(1)
	for r in m.rivals:
		var same: bool = r.species.spiricosm == p0.species.spiricosm
		_check(
			r.mood.listening == (1 if same else 0),
			(
				"%s, of %s origin, hears it meditate"
				% [r.species_id(), "the same" if same else "another"]
			)
		)
	m.free()

	m = _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
	m.object_provider = func(id): return GameData.object(id)
	p0 = m.players[0]
	var gift := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [m.rivals[0]])
	gift.object_id = &"notice"
	_play(m, p0, [gift])
	await m.run(1)
	_check(m.rivals[0].mood.listening == 1, "an object given opens the rival up")
	_check(m.rivals[1].mood.listening == 0, "...it alone")
	m.free()

	m = _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
	p0 = m.players[0]
	var look := EncounterAction.of_kind(EncounterAction.Kind.EXAMINE, [m.rivals[0]])
	_play(m, p0, [look, look, look])
	var after: Array = []
	for i in 3:
		await m.run(1)
		after.append(m.rivals[0].mood.listening)
	_check(after == [0, -1, -1], "only the second Examine closes it (%s)" % [after])
	m.free()

	for effective in [true, false]:
		m = _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
		m.rivals[0].species = m.rivals[0].species.duplicate()
		m.rivals[0].species.talker_chance = 1.0 if effective else 0.0
		p0 = m.players[0]
		_play(m, p0, [EncounterAction.of_kind(EncounterAction.Kind.TALK, [m.rivals[0]])])
		await m.run(1)
		_check(
			m.rivals[0].mood.listening == (1 if effective else -1),
			(
				"%s dialogue: %+d"
				% ["an effective" if effective else "an ineffective", m.rivals[0].mood.listening]
			)
		)
		m.free()


## A context in which `user` acts, as the manager makes one for an ability.
func _context(m: EncounterManager, user: EncounterIndividual) -> EncounterContext:
	return m._make_context(user, load("res://data/abilities/awe.tres"), [])


func _check_hurt() -> void:
	print("[damage]")
	var m := _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
	var p0: EncounterIndividual = m.players[0]
	var r0: EncounterIndividual = m.rivals[0]
	var r1: EncounterIndividual = m.rivals[1]
	_context(m, p0)._hurt(r0, p0, 10)
	_check(_axes(r0) == [0, -1], "a rival hurt draws back (%s)" % [_axes(r0)])
	_check(_axes(r1) == [-1, 0], "...and its group listens less (%s)" % [_axes(r1)])
	_context(m, p0)._hurt(r0, p0, 10)
	_check(_axes(r0) == [0, -1], "a second hit the same round changes nothing more")
	r0.forget_felt()
	r0.den = 60
	_context(m, p0)._hurt(r0, p0, 15)
	_check(r0.mood.drive == -3, "under half its DEN: one more (%d)" % r0.mood.drive)
	r0.forget_felt()
	r0.mood.shift(Vector2i(0, 4))
	_context(m, p0)._hurt(r0, p0, 1)
	_check(r0.mood.drive == 0, "...once: from +1, a hit takes 1 (%d)" % r0.mood.drive)
	_context(m, r1)._hurt(p0, r1, 5)
	_check(r1.mood.drive == 1, "a rival that hurts a player character gains drive")
	_context(m, r1)._hurt(r0, r1, 5)
	_check(r1.mood.drive == 1, "...one that hurts its own does not")
	_check(p0.mood == null, "a player character has no mood")
	m.free()


func _check_conditions() -> void:
	print("[ETH and conditions]")
	var acts := {
		"losing ETH": func(ctx, r): ctx.drain_eth(r, 5),
		"losing an action": func(ctx, r): ctx.limit_actions(r, 1),
		"a weakness set": func(ctx, r): ctx.set_weakness(r, GameEnums.Energy.HEAT),
	}
	for label in acts:
		var m := _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
		acts[label].call(_context(m, m.players[0]), m.rivals[0])
		_check(m.rivals[0].mood.listening == -1, "%s closes the rival" % label)
		m.rivals[1].forget_felt()
		m.rivals[1].mood = _mood(0, 0)
		acts[label].call(_context(m, m.rivals[1]), m.rivals[1])
		_check(m.rivals[1].mood.listening == 0, "...not when it did it to itself")
		m.free()
	var m := _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
	var r: EncounterIndividual = m.rivals[0]
	r.den = 50
	_context(m, m.players[0]).recover_den(r, 10)
	_check(r.mood.listening == 1, "a player character that heals it opens it up")
	r.eth = 50
	r.pay_eth(10)
	_check(r.mood.listening == 1, "an ability's own cost does not close it")
	m.free()


func _check_losses() -> void:
	print("[a member lost]")
	var m := _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
	m.rivals[0].den = 0
	await m.run(3)
	_check(m.rivals[1].mood.drive == -1, "a fall takes drive off the others, once")
	m.free()
	for reason in [EncounterManager.FLED, EncounterManager.PACIFIED]:
		m = _encounter([&"ravbak", &"skorpis"], [&"razel", &"razel"])
		var left: EncounterIndividual = m.rivals[1]
		m.withdraw(m.rivals[0], reason)
		_check(
			left.mood.drive == (-1 if reason == EncounterManager.FLED else 0),
			"one that left (%s): %+d" % [reason, left.mood.drive]
		)
		m.free()


func _check_talk_chance() -> void:
	print("[opening a dialogue]")
	var m := _encounter([&"ravbak", &"skorpis"], [&"razel"])
	var r: EncounterIndividual = m.rivals[0]
	var plain := RivalTactics.talk_chance(r, m)
	r.mood = _mood(2, 0)
	_check(is_equal_approx(RivalTactics.talk_chance(r, m), plain * 2.0), "open: twice as likely")
	r.mood = _mood(-2, 0)
	_check(RivalTactics.talk_chance(r, m) == 0.0, "closed: never")
	r.mood = _mood(2, 0)
	r.species = r.species.duplicate()
	r.species.talker_chance = 5.0
	_check(RivalTactics.talk_chance(r, m) == 1.0, "never above 100 %")
	m.free()


func _check_choice() -> void:
	print("[choosing an action]")
	var m := _encounter([&"ravbak", &"skorpis"], [&"razel"])
	var r: EncounterIndividual = m.rivals[0]
	var plain := _frequencies(r, m)
	r.mood = _mood(-3, 3)
	var hostile := _frequencies(r, m)
	r.mood = _mood(-3, -3)
	var fearful := _frequencies(r, m)
	_check(
		(
			is_equal_approx(hostile.offensive, plain.offensive * 2.0)
			and hostile.meditate == plain.meditate
		),
		"hostile: offensive abilities are favoured (%s, %s)" % [plain, hostile]
	)
	_check(
		(
			is_equal_approx(fearful.meditate, plain.meditate * 2.0)
			and fearful.offensive == plain.offensive
		),
		"fearful: Meditate is favoured (%s)" % [fearful]
	)
	m.free()
	var runner := &""
	for sp in GameData.all_species():
		if sp.talent == &"run_away_2":
			runner = sp.id
	m = _encounter([&"ravbak", &"skorpis"], [runner])
	r = m.rivals[0]
	_check(not _offers_flight(r, m), "%s, calm, does not think of running away" % runner)
	r.mood = _mood(-3, -3)
	_check(_offers_flight(r, m), "...fearful, it does")
	m.free()


func _frequencies(r: EncounterIndividual, m: EncounterManager) -> Dictionary:
	var out := {"offensive": 0.0, "meditate": 0.0}
	for o in RivalTactics.options(r, m):
		if o.action.kind == EncounterAction.Kind.MEDITATE:
			out.meditate += o.frequency
		elif m.is_offensive(o.action.ability):
			out.offensive += o.frequency
	return out


func _offers_flight(r: EncounterIndividual, m: EncounterManager) -> bool:
	for o in RivalTactics.options(r, m):
		if o.action.kind == EncounterAction.Kind.FLEE:
			return true
	return false
