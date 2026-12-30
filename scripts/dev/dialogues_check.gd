## Headless check of the dialogues (`scripts/encounter/encounter_dialogues.gd`): which rivals refuse
## one, which format and which dialogue come out, what each outcome does, the attack of a rival that
## was provoked, and that nothing changes where nothing is written. Then the encounter screen, with
## a real dialogue and a real button.
##
## Run with: Godot --headless --path . res://scenes/dev/dialogues_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const DialogueStep := preload("res://scripts/encounter/dialogue_step.gd")
const Dialogues := preload("res://scripts/encounter/encounter_dialogues.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const Mood := preload("res://scripts/moods/mood.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"

const FORMAT := GameEnums.DialogueFormat
const TONE := DialogueData.Tone


## Plays queued actions, then passes.
class Player:
	extends "res://scripts/encounter/agents/encounter_agent.gd"
	var queued: Array = []

	func decide(individual: EncounterIndividual, _manager: EncounterManager) -> EncounterAction:
		if not queued.is_empty():
			return queued.pop_front()
		return EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual])


## Stands in for the screen: picks the option that reads `wanted`, else the first one, and remembers
## what it was shown.
class Screen:
	extends RefCounted
	var wanted: Array = []
	var trial := 1
	var steps: Array = []

	func play(step: DialogueStep) -> int:
		steps.append(step)
		await Engine.get_main_loop().process_frame  # the real one suspends the loop too
		if step.kind == DialogueStep.Kind.TRIAL:
			return trial
		if step.kind == DialogueStep.Kind.CHOOSE and not wanted.is_empty():
			return maxi(step.options.find(wanted.pop_front()), 0)
		return 0

	func choices() -> Array:
		return steps.filter(func(s): return s.kind == DialogueStep.Kind.CHOOSE)


## What the last encounter announced.
var _ifp: Array = []
var _consumed: Array = []
var _obtained: Array = []
var _psy := 0
var _lines: Array = []


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_no_coal_vetch()
	BalanceData.current().dialogue_gift_chance = 0.0
	await _check_refusal()
	_check_formats()
	_check_choice()
	_check_provocation()
	await _check_fallback()
	await _check_question()
	await _check_belittling()
	await _check_request()
	await _check_scene()
	await _check_attack()
	await _check_rival_opens()
	await _check_peace_and_gift()
	_check_need()
	await _check_ui()
	_finish()


func _dialogue(format: GameEnums.DialogueFormat, fields := {}) -> DialogueData:
	var d := DialogueData.new()
	d.id = &"check"
	d.format = format
	d.species = [&"razel"]
	if d.is_question():
		d.answers = [TONE.PLEASING, TONE.NEUTRAL, TONE.PROVOCATIVE]
	for field in fields:
		d.set(field, fields[field])
	return d


## ravbak and skorpis against razél, twice, order [p0, p1, r0, r1], with these dialogues written.
func _encounter(written: Array, screen: Screen, listening := 0, drive := 0) -> EncounterManager:
	var ps: Array = []
	var rs: Array = []
	for id in [&"ravbak", &"skorpis"]:
		ps.append(EncounterManager.make_individual(id, true))
	for i in 2:
		rs.append(EncounterManager.make_individual(&"razel", false))
		rs[i].mood = Mood.new(listening, drive)
		rs[i].species = rs[i].species.duplicate()
	var m := EncounterManager.new()
	m.setup(ps, rs, 5)
	m.timeline.order = ps + rs
	for f in ps + rs:
		m.set_agent(f, Player.new())
	m.dialogue_provider = func(_id): return written
	if screen != null:
		m.dialogue_runner = screen.play
	m.object_provider = func(id): return GameData.object(id)
	m.inventory_view = func(): return {&"notice": 1, &"spade": 1, &"tea_drop": 1}
	_ifp = []
	_consumed = []
	_obtained = []
	_lines = []
	_psy = 0
	m.ifp_earned.connect(func(id, action, _f, ok, factor): _ifp.append([id, action, ok, factor]))
	m.object_consumed.connect(func(id): _consumed.append(id))
	m.object_obtained.connect(func(id): _obtained.append(id))
	m.psy_raised.connect(func(amount): _psy += amount)
	m.turn_taken.connect(func(who, action, lines): _lines.append([who, action, Array(lines)]))
	m.line_noted.connect(func(line): _lines.append([null, null, [line]]))
	return m


func _talk(to: EncounterIndividual) -> EncounterAction:
	return EncounterAction.of_kind(EncounterAction.Kind.TALK, [to])


func _queue(m: EncounterManager, who: EncounterIndividual, actions: Array) -> void:
	(m.agent_for(who) as Player).queued = actions


func _axes(who: EncounterIndividual) -> Array:
	return [who.mood.listening, who.mood.drive]


func _check_refusal() -> void:
	print("[accepted or refused]")
	var cases := [
		[-3, 3, true, "hostile"],
		[-2, 2, true, "barely hostile"],
		[-3, -3, true, "fearful, drive -3"],
		[-3, -2, false, "fearful, drive -2"],
		[-4, 0, false, "wary"],
		[0, 0, false, "indifferent"],
		[3, -4, false, "shy"],
	]
	var probe := EncounterManager.make_individual(&"razel", false)
	for c in cases:
		probe.mood = Mood.new(c[0], c[1])
		_check(
			Dialogues.refuses(probe) == c[2], "%s: %s" % [c[3], "refuses" if c[2] else "accepts"]
		)
	probe.mood = Mood.new(0, 0)
	probe.mood.locked = true  # not Mood.aggressive(), which its axes alone would make refuse
	_check(Dialogues.refuses(probe), "locked: refuses")

	var screen := Screen.new()
	var m := _encounter([_dialogue(FORMAT.SMALL_TALK)], screen, -3, 3)
	m.rivals[0].species.talker_chance = 1.0
	_queue(m, m.players[0], [_talk(m.rivals[0])])
	await m.run(1)
	_check(_ifp.is_empty(), "a refusal gives no info")
	_check(screen.steps.is_empty() and not m.last_talk_effective, "...and nothing is said")
	_check(_axes(m.rivals[0]) == [-3, 4], "...its mood is not that of a dialogue")
	var turn := _turn_of(m.rivals[0])
	_check(
		(
			turn != null
			and turn.kind == EncounterAction.Kind.ABILITY
			and turn.targets == [m.players[0]]
		),
		"hostile, it attacks the speaker on its turn"
	)
	_check(
		_turn_of(m.rivals[1]).kind == EncounterAction.Kind.PASS, "...the other rival does as usual"
	)
	m.free()
	m = _encounter([], screen, -3, -3)
	_queue(m, m.players[0], [_talk(m.rivals[0])])
	await m.run(1)
	_check(
		_ifp.is_empty() and _turn_of(m.rivals[0]).kind == EncounterAction.Kind.PASS,
		"fearful, it refuses and does not attack"
	)
	m.free()


## The first action `who` was seen playing.
func _turn_of(who: EncounterIndividual) -> EncounterAction:
	for entry in _lines:
		if entry[0] == who:
			return entry[1]
	return null


func _check_formats() -> void:
	print("[the format]")
	var r := EncounterManager.make_individual(&"razel", false)
	r.species = r.species.duplicate()
	var by_mood := {
		[3, -3]: [FORMAT.CONFIDENCE, FORMAT.SMALL_TALK],
		[3, 0]: [FORMAT.SMALL_TALK, FORMAT.CONFIDENCE],
		[3, 3]: [FORMAT.MULTIPLE_CHOICE, FORMAT.CONFIDENCE],
		[0, -3]: [FORMAT.TRIAL, FORMAT.MULTIPLE_CHOICE],
		[0, 0]: [FORMAT.SMALL_TALK, FORMAT.REQUEST],
		[0, 3]: [FORMAT.REQUEST, FORMAT.MULTIPLE_CHOICE],
		[-3, -2]: [FORMAT.CONFIDENCE],
		[-3, 0]: [FORMAT.TRIAL],
		[-3, 3]: [],
	}
	for axes in by_mood:
		r.mood = Mood.new(axes[0], axes[1])
		_check(
			Dialogues.formats(r, &"ravbak") == by_mood[axes],
			"%s: %s" % [Mood.key_of(r.mood.adjective()), by_mood[axes]]
		)
	r.mood = Mood.new(3, 0)
	r.species.need = GameEnums.Empathy.AFFECTIS
	_check(
		Dialogues.formats(r, &"ravbak") == [FORMAT.CONFIDENCE, FORMAT.SMALL_TALK],
		"the species' need puts its format first"
	)
	r.species.need = GameEnums.Empathy.SOMATIS
	_check(
		Dialogues.formats(r, &"ravbak") == [FORMAT.SMALL_TALK, FORMAT.CONFIDENCE],
		"...unless the mood does not lend itself to it"
	)
	var ravbak := GameData.species(&"ravbak")
	var own := ravbak.shunned_by
	ravbak.shunned_by = &"razel"
	_check(
		Dialogues.formats(r, &"ravbak")[0] == FORMAT.TRIAL, "an appearance it shuns: a trial first"
	)
	ravbak.shunned_by = own


func _check_choice() -> void:
	print("[the dialogue]")
	var small := _dialogue(FORMAT.SMALL_TALK)
	var request := _dialogue(FORMAT.REQUEST, {"objects": [&"spade"] as Array[StringName]})
	var screen := Screen.new()
	var m := _encounter([request, small], screen)
	var r: EncounterIndividual = m.rivals[0]
	var p: EncounterIndividual = m.players[0]
	for i in 20:
		if Dialogues.choose(m, r, p) != small:
			_check(false, "the format is never drawn")
	_check(Dialogues.choose(m, r, p) == small, "indifferent: small talk, whatever else is written")
	m.dialogue_provider = func(_id): return [request]
	_check(Dialogues.choose(m, r, p) == request, "...a request when that is all there is")
	r.mood = Mood.new(3, 0)
	_check(Dialogues.choose(m, r, p) == null, "serene: no request")
	r.mood = Mood.new(0, 0)
	request.objects = []
	_check(Dialogues.choose(m, r, p) == null, "a request for nothing cannot be made")
	r.species.need_objects = [&"notice"]
	_check(Dialogues.choose(m, r, p) == request, "...unless its species needs something")
	_check(Dialogues.wanted_objects(request, r) == [&"notice"], "...which is what it asks for")
	request.special_encounter = &"lc_employees"
	_check(Dialogues.choose(m, r, p) == null, "one of a special encounter's is not for all")
	small.species = []
	m.dialogue_provider = func(_id): return [small]
	_check(Dialogues.choose(m, r, p) == null, "nor is one written for no species")
	small.species = [&"razel"]
	r.is_coal_vetch_agent = true
	_check(Dialogues.choose(m, r, p) == null, "a Coal Vetch agent borrows none")
	r.is_coal_vetch_agent = false
	var two := [small, _dialogue(FORMAT.SMALL_TALK, {"id": &"other"})]
	m.dialogue_provider = func(_id): return two
	var seen := {}
	for i in 40:
		seen[Dialogues.choose(m, r, p).id] = true
	_check(seen.size() == 2, "the content is drawn among those that fit")
	var state := m.rng.state
	Dialogues.choose(m, r, p)
	_check(m.rng.state == state, "...without touching the encounter's dice")
	var replay: Array = []
	for i in 2:
		m._dialogue_rng.seed = 11
		var drawn: Array = []
		for j in 10:
			drawn.append(Dialogues.choose(m, r, p).id)
		replay.append(drawn)
	_check(replay[0] == replay[1], "...and a seed replays it")
	m.free()


## A provocation is the tone of a dialogue of any format, and answers a look the rival shuns.
func _check_provocation() -> void:
	print("[the provocation]")
	var ravbak := GameData.species(&"ravbak")
	var own := ravbak.shunned_by
	var small := _dialogue(FORMAT.SMALL_TALK)
	var trial := _dialogue(FORMAT.TRIAL)
	var taunt := _dialogue(FORMAT.MULTIPLE_CHOICE, {"id": &"taunt", "provocative": true})
	var screen := Screen.new()  # held here: the encounter only keeps a Callable on it
	var m := _encounter([small, trial, taunt], screen)
	var r: EncounterIndividual = m.rivals[0]
	var p: EncounterIndividual = m.players[0]
	var other: EncounterIndividual = m.players[1]

	ravbak.shunned_by = &"razel"
	_check(Dialogues.choose(m, r, p) == taunt, "a look it shuns: the provocation, before the trial")
	_check(Dialogues.choose(m, r, other) == small, "...for that speaker, not for its teammate")
	m.costume = &"ravbak"
	_check(Dialogues.choose(m, r, other) == taunt, "...unless it wears the costume of one")
	m.costume = &""
	r.mood = Mood.new(-3, 3)
	_check(Dialogues.choose(m, r, p) == taunt, "...whatever its mood")
	r.mood = Mood.new(0, 0)
	var second := _dialogue(FORMAT.SMALL_TALK, {"id": &"second", "provocative": true})
	m.dialogue_provider = func(_id): return [small, trial, taunt, second]
	var seen := {}
	for i in 40:
		seen[Dialogues.choose(m, r, p).id] = true
	_check(
		seen.size() == 2 and seen.has(&"taunt") and seen.has(&"second"),
		"drawn among the provocations of every format (%s)" % [seen.keys()]
	)

	m.dialogue_provider = func(_id): return [small, trial]
	_check(Dialogues.choose(m, r, p) == trial, "no provocation written: a trial")
	m.dialogue_provider = func(_id): return [small, trial, taunt]
	var unfit := {
		"species": [&"ravbak"] as Array[StringName],
		"special_encounter": &"lc_employees",
	}
	for field in unfit:
		var kept = taunt.get(field)
		taunt.set(field, unfit[field])
		_check(Dialogues.choose(m, r, p) == trial, "...nor one that does not fit (%s)" % field)
		taunt.set(field, kept)
	taunt.about_teammate = true
	m.all_players = [p]
	_check(Dialogues.choose(m, r, p) == trial, "...nor one about a teammate who is not there")
	m.all_players = [p, other]
	taunt.about_teammate = false
	taunt.format = FORMAT.REQUEST
	r.species.need_objects = []
	_check(Dialogues.choose(m, r, p) == trial, "...nor a request for nothing")

	ravbak.shunned_by = &""
	for format in FORMAT.values():
		var mean := _dialogue(
			format, {"provocative": true, "objects": [&"spade"] as Array[StringName]}
		)
		m.dialogue_provider = func(_id): return [mean]
		var drawn := false
		for listening in [-3, 0, 3]:
			for drive in [-3, 0, 3]:
				r.mood = Mood.new(listening, drive)
				drawn = drawn or Dialogues.choose(m, r, p) != null
		_check(
			not drawn, "not shunned, never a provocative %s, in any mood" % FORMAT.keys()[format]
		)
	ravbak.shunned_by = own
	m.free()


## Nothing written, or nobody to answer: a Talk goes as it did before dialogues, dice included.
func _check_fallback() -> void:
	print("[nothing written]")
	var small := _dialogue(FORMAT.SMALL_TALK)
	for screen in [Screen.new(), null]:
		var m := _encounter([] if screen != null else [small], screen)
		m.rivals[0].species.talker_chance = 1.0
		var twin := RandomNumberGenerator.new()
		twin.seed = m.rng.seed
		twin.state = m.rng.state
		_queue(m, m.players[0], [_talk(m.rivals[0])])
		await m.run(1)
		twin.randi_range(0, GameEnums.ELEMENTS.size() - 1)  # the round's energy
		twin.randf()  # the Talk
		_check(
			m.last_talk_effective and _ifp.size() == 1 and _ifp[0][2],
			"%s: settled on the chance" % ("no screen" if screen == null else "no dialogue")
		)
		_check(m.rng.state == twin.state, "...with the one draw it always took")
		m.free()


func _answer(rank: int) -> String:
	return _dialogue(FORMAT.CONFIDENCE).answer_key(rank)


func _check_question() -> void:
	print("[confidence and multiple choice]")
	var cases := [
		[0, true, [1, 0], "pleasing: effective"],
		[1, false, [-1, 0], "neutral: ineffective"],
		[2, false, [-3, 2], "provocative: backfired"],
	]
	for c in cases:
		var screen := Screen.new()
		screen.wanted = [_answer(c[0])]
		var d := _dialogue(FORMAT.MULTIPLE_CHOICE)
		var m := _encounter([d], screen, 0, 0)
		m.rivals[0].mood = Mood.new(0, 2)
		_queue(m, m.players[0], [_talk(m.rivals[0])])
		await m.run(1)
		_check(m.last_talk_effective == c[1], c[3])
		var expected := [c[2][0], clampi(2 + c[2][1], -4, 4)]
		_check(_axes(m.rivals[0]) == expected or c[0] == 2, "...mood %s" % [_axes(m.rivals[0])])
		_check(
			_ifp == [[&"razel", GameEnums.IfpAction.TALK_RIVAL, c[1], 1.0]],
			"...info on it, as %s" % ("effective" if c[1] else "ineffective")
		)
		_check(
			(m.rivals[0].mood.adjective() == Mood.Adjective.HOSTILE) == (c[0] == 2),
			"...hostile only if provoked"
		)
		_check(screen.choices().size() == 1, "...asked once")
		m.free()

	# From an open mood, -3 / +2 alone would not make it hostile: the doc says it turns.
	var probe := Mood.new(4, -4)
	probe.shift(Vector2i(-3, 2))
	_check(probe.adjective() != Mood.Adjective.HOSTILE, "(-3 / +2 is not always enough)")
	probe.turn_hostile()
	_check([probe.listening, probe.drive] == [-2, 2], "...it turns hostile all the same")

	var screen := Screen.new()
	screen.wanted = [_answer(2)]
	var m := _encounter([_dialogue(FORMAT.CONFIDENCE)], screen, 4, -4)
	_queue(m, m.players[0], [_talk(m.rivals[0])])
	await m.run(1)
	_check(
		m.rivals[0].mood.adjective() == Mood.Adjective.HOSTILE, "...in an encounter too, from shy"
	)
	m.free()

	# The more open, the more wrong answers it tolerates.
	screen = Screen.new()
	screen.wanted = [_answer(1), _answer(0)]
	m = _encounter([_dialogue(FORMAT.CONFIDENCE)], screen, 3, 0)
	_queue(m, m.players[0], [_talk(m.rivals[0])])
	await m.run(1)
	_check(m.last_talk_effective, "an open rival lets a neutral answer pass and asks again")
	var asked := screen.choices()
	_check(asked.size() == 2 and asked[1].options.size() == 2, "...without the answer given")
	m.free()

	# The order gives nothing away, and neither does the step.
	var firsts := {}
	for i in 20:
		screen = Screen.new()
		m = _encounter([_dialogue(FORMAT.CONFIDENCE)], screen, 3, 0)
		m._dialogue_rng.seed = i
		_queue(m, m.players[0], [_talk(m.rivals[0])])
		await m.run(1)
		firsts[screen.choices()[0].options[0]] = true
		m.free()
	_check(firsts.size() == 3, "the answers come in any order")


func _check_belittling() -> void:
	print("[belittling the teammate]")
	var d := _dialogue(FORMAT.CONFIDENCE, {"about_teammate": true, "belittling_answer": 1})
	for rank in [0, 1]:
		var screen := Screen.new()
		screen.wanted = [_answer(rank)]
		var m := _encounter([d], screen, 3, 0)
		_queue(m, m.players[0], [_talk(m.rivals[0])])
		await m.run(1)
		_check(_psy == rank, "answer %d: PSY +%d" % [rank + 1, _psy])
		_check(m.last_talk_effective == (rank == 0), "...%s" % ("good" if rank == 0 else "bad"))
		_check(screen.choices().size() == 1, "...and no second chance")
		m.free()
	# Even an answer the rival enjoys is a bad dialogue when it belittles the teammate.
	var mean := _dialogue(FORMAT.CONFIDENCE, {"about_teammate": true, "belittling_answer": 0})
	var pleased := Screen.new()
	pleased.wanted = [_answer(0)]
	var cruel := _encounter([mean], pleased, 3, 0)
	_queue(cruel, cruel.players[0], [_talk(cruel.rivals[0])])
	await cruel.run(1)
	_check(_psy == 1 and not cruel.last_talk_effective, "pleasing but belittling: still bad")
	cruel.free()
	var kept := Screen.new()
	var m := _encounter([d], kept, 3, 0)
	_check(Dialogues.choose(m, m.rivals[0], m.players[0]) == d, "a duo is asked")
	m.all_players = [m.players[0]]
	_check(
		Dialogues.choose(m, m.rivals[0], m.players[0]) == null,
		"a character on its own is not asked about a teammate"
	)
	m.free()


func _give(id: StringName) -> String:
	return (
		String(TranslationServer.translate("UI_DIALOGUE_GIVE"))
		% TranslationServer.translate(GameData.object(id).name_key())
	)


func _check_request() -> void:
	print("[a request]")
	var d := _dialogue(FORMAT.REQUEST, {"objects": [&"spade"] as Array[StringName]})
	var nothing := String(TranslationServer.translate("UI_DIALOGUE_GIVE_NOTHING"))
	# Given.
	var screen := Screen.new()
	screen.wanted = [_give(&"spade")]
	var m := _encounter([d], screen)
	var r: EncounterIndividual = m.rivals[0]
	_queue(m, m.players[0], [_talk(r)])
	await m.run(1)
	_check(_consumed == [&"spade"], "the object is handed over")
	_check(r.departure == EncounterManager.PACIFIED, "...the rival leaves, satisfied")
	_check(m.last_talk_effective and _ifp.size() == 1, "...and the dialogue was effective")
	_check(m.rivals == [m.all_rivals[1]], "...the other rival stays")
	_check(
		screen.choices()[0].options.size() == 4 and screen.choices()[0].hint == "",
		"a neutral rival does not say what it means: every object is offered"
	)
	m.free()
	# Another object, then nothing.
	for wanted in [_give(&"notice"), nothing]:
		screen = Screen.new()
		screen.wanted = [wanted]
		m = _encounter([d], screen)
		r = m.rivals[0]
		_queue(m, m.players[0], [_talk(r)])
		await m.run(1)
		_check(_consumed.is_empty() and r.departure == &"", "%s: it stays" % wanted)
		_check(_axes(r) == [-1, 0] and not m.last_talk_effective, "...ineffective")
		m.free()
	# Given afterwards, through Objects.
	screen = Screen.new()
	screen.wanted = [nothing]
	m = _encounter([d], screen)
	r = m.rivals[0]
	var other := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [r])
	other.object_id = &"notice"
	var gift := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [r])
	gift.object_id = &"spade"
	_queue(m, m.players[0], [_talk(r), other, gift])
	await m.run(2)
	_check(r.departure == &"", "another object given later does not satisfy it")
	m._requests[r] = [&"spade"]  # run() releases the encounter each time it ends
	await m.run(1)
	_check(r.departure == EncounterManager.PACIFIED, "...what it had asked for does")
	m.free()
	m = _encounter([d], screen)
	r = m.rivals[0]
	_queue(m, m.players[0], [gift])
	gift.targets = [r]
	await m.run(1)
	_check(r.departure == &"", "...but not if it never asked")
	m.free()
	# "(then attacks)".
	d.attacks = true
	screen = Screen.new()
	screen.wanted = [nothing]
	m = _encounter([d], screen)
	r = m.rivals[0]
	_queue(m, m.players[0], [_talk(r)])
	await m.run(1)
	_check(r.mood.adjective() == Mood.Adjective.HOSTILE, "'then attacks': it turns hostile")
	_check(_turn_of(r).targets == [m.players[0]], "...and attacks whoever refused")
	m.free()
	# An open rival is clear.
	r = EncounterManager.make_individual(&"razel", false)
	screen = Screen.new()
	m = _encounter([d], screen, 3, 0)
	await Dialogues.hold(m, d, m.rivals[0], m.players[0])
	var step: DialogueStep = screen.choices()[0]
	_check(step.options.size() == 2 and step.hint != "", "open, it says what it would like")
	m.free()


func _check_scene() -> void:
	print("[trial and small talk]")
	var d := _dialogue(FORMAT.TRIAL)
	for passed in [1, 0]:
		var screen := Screen.new()
		screen.trial = passed
		var m := _encounter([d], screen, 0, -3)
		_queue(m, m.players[0], [_talk(m.rivals[0])])
		await m.run(1)
		_check(m.last_talk_effective == (passed == 1), "a trial passed: %d" % passed)
		m.free()
	var r := EncounterManager.make_individual(&"razel", false)
	var trials: Array = []
	for listening in [-4, 0, 4]:
		r.mood = Mood.new(listening, 0)
		trials.append(Dialogues.trial_for(r))
	_check(
		trials[0].period < trials[1].period and trials[1].period < trials[2].period,
		"the more open the rival, the slower the trial"
	)
	_check(trials[0].zone_width < trials[2].zone_width, "...and the wider its zone")
	_check(is_equal_approx(trials[1].period, BalanceData.current().qte_period), "...from the usual")
	d = _dialogue(FORMAT.SMALL_TALK)
	for listening in [0, -1]:
		var screen := Screen.new()
		var m := _encounter([d], screen, listening, 0)
		_queue(m, m.players[0], [_talk(m.rivals[0])])
		await m.run(1)
		_check(
			m.last_talk_effective == (listening == 0) and screen.choices().is_empty(),
			"small talk at listening %d: %s, nothing asked" % [listening, m.last_talk_effective]
		)
		m.free()


func _check_attack() -> void:
	print("[the attack]")
	var screen := Screen.new()
	screen.wanted = [_answer(2)]
	var m := _encounter([_dialogue(FORMAT.MULTIPLE_CHOICE)], screen, 0, 2)
	# The second character provokes it: the target is not simply the first one standing.
	_queue(m, m.players[1], [_talk(m.rivals[0])])
	await m.run(1)
	var turn := _turn_of(m.rivals[0])
	_check(
		(
			turn.kind == EncounterAction.Kind.ABILITY
			and turn.targets == [m.players[1]]
			and m.is_offensive(turn.ability)
		),
		"an offensive ability, on whoever gave the answer"
	)
	_check(Dialogues.refuses(m.rivals[0]), "...and no more dialogue while it is hostile")
	_lines = []
	await m.run(1)
	_check(_turn_of(m.rivals[0]).kind == EncounterAction.Kind.PASS, "one attack, not one a turn")
	m._angered[m.rivals[0]] = m.players[1]
	m.players[1].den = 0
	_check(Dialogues.attack_action(m, m.rivals[0]) == null, "nobody left to attack: none")
	m.free()


func _check_rival_opens() -> void:
	print("[a rival opens it]")
	var screen := Screen.new()
	screen.wanted = [_answer(2)]
	var m := _encounter([_dialogue(FORMAT.MULTIPLE_CHOICE)], screen, 0, 2)
	var r: EncounterIndividual = m.rivals[0]
	_queue(m, r, [_talk(m.players[1])])
	await m.run(1)
	_check(screen.steps[0].character == m.players[1], "the character spoken to answers")
	_check(screen.steps[0].rival == r, "...the rival")
	_check(_lines.filter(func(l): return l[0] == r).size() == 1, "...within the rival's turn")
	_check(_ifp.size() == 1 and _ifp[0][0] == &"razel", "...and the player learns about it")
	_lines = []
	await m.run(1)
	m.free()
	m = _encounter([], screen, 0, 2)
	_queue(m, m.rivals[0], [_talk(m.players[1])])
	await m.run(1)
	_check(_ifp.is_empty(), "nothing written: a rival's Talk still teaches nothing")
	m.free()


func _check_peace_and_gift() -> void:
	print("[peace in the group, gifts]")
	var balance := BalanceData.current()
	var saved := balance.dialogue_pacify_group_chance
	_check(saved == 0.0, "the doc has no figure for X yet: off")
	for chance in [0.0, 1.0]:
		balance.dialogue_pacify_group_chance = chance
		var m := _encounter([], Screen.new())
		m.pacify(m.rivals[0])
		_check(m.rivals.is_empty() == (chance == 1.0), "X = %d %%" % (chance * 100))
		m.free()
	var m := _encounter([], Screen.new())
	m.rivals[1].species = GameData.species(&"skorpis")
	m.pacify(m.rivals[0])
	_check(m.rivals.size() == 1, "...only within a species")
	m.free()
	balance.dialogue_pacify_group_chance = saved
	balance.dialogue_gift_chance = 1.0
	var screen := Screen.new()  # kept in a variable: a Callable does not keep its object alive
	for listening in [0, -1]:
		m = _encounter([_dialogue(FORMAT.SMALL_TALK)], screen, listening)
		m.rivals[0].carried_objects.assign([&"notice"])
		_queue(m, m.players[0], [_talk(m.rivals[0])])
		await m.run(1)
		_check(
			_obtained == ([&"notice"] if listening == 0 else []),
			"listening %d: gives %s" % [listening, _obtained]
		)
		_check(m.rivals[0].carried_objects.is_empty() == (listening == 0), "...out of its own")
		m.free()
	balance.dialogue_gift_chance = 0.0


func _check_need() -> void:
	print("[the need]")
	var r := EncounterManager.make_individual(&"razel", false)
	r.species = r.species.duplicate()
	_check(not Dialogues.meets_need(r, FORMAT.SMALL_TALK), "no need, nothing meets it")
	r.species.need = GameEnums.Empathy.COGNITIS
	_check(Dialogues.meets_need(r, FORMAT.MULTIPLE_CHOICE), "cognitis: a multiple choice does")
	_check(not Dialogues.meets_need(r, FORMAT.CONFIDENCE), "...a confidence does not")
	r.mood = Mood.new(-1, 0)
	r.feel(&"talk_need")
	_check(r.mood.listening == 2, "...and its listening rises by 3")


## The real screen, the real data: basipik asks for its smoke bomb.
func _check_ui() -> void:
	print("[on screen]")
	GameSession.inventory.clear()
	GameSession.add_object(&"smoke_bomb")
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin([&"ravbak", &"skorpis"], [&"basipik"], {}, [], 5)
	for i in 60:
		await get_tree().process_frame
		if ui._agent.pending_individual != null:
			break
	var rival: EncounterIndividual = ui._manager.rivals[0]
	rival.mood = Mood.new(0, 0)
	ui._submit(_talk(rival))
	await get_tree().process_frame
	await get_tree().process_frame
	_check(ui._dialogue.visible, "the rival speaks")
	_check(
		ui._dialogue._text.text == TranslationServer.translate("DIALOGUE_FORGOTTEN_JOB_LINE"),
		"...the line of the design doc"
	)
	var buttons: Array = ui._options.get_children()
	_check(buttons.size() == 2, "two answers: the object, or nothing (%d)" % buttons.size())
	_check(ui.get_viewport().gui_get_focus_owner() == buttons[0], "...the first has the focus")
	buttons[0].pressed.emit()
	for i in 3:
		await get_tree().process_frame
	_check(not GameSession.has_object(&"smoke_bomb"), "the smoke bomb is gone from the inventory")
	_check(rival.departure == EncounterManager.PACIFIED, "basipik leaves")
	_check(ui._result == &"pacified", "...and the encounter ends in peace (%s)" % ui._result)
	_check(not ui._dialogue.visible, "...nothing left on screen")
	ui.queue_free()
	await get_tree().process_frame
