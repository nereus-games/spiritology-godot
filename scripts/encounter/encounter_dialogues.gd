## Dialogues between a rival and a player character (design doc, "Dialogues"): whether the rival
## accepts one, which one it is, how it is played and what comes of it. Static functions on the
## [EncounterManager] handed in, kept out of its file for size; `encounter_base_actions.gd` calls
## them from Talk, whoever opened it.
##
## The FORMAT is determined, never drawn: the rival's mood gives the usual ones, its species' need
## puts one of them first, and what the speaker looks like may put another before. Only the content
## is drawn, among the dialogues written for the species, on dice of its own (`_dialogue_rng`) so
## that no other roll of a seeded encounter shifts.
##
## A provocation is not a format but the TONE of a dialogue ([member DialogueData.provocative]): it
## answers a look the rival shuns, ahead of every format, and is heard nowhere else.
##
## Nothing is made up where nothing is written: with no dialogue that fits, or nobody to answer one
## (no [member EncounterManager.dialogue_runner], as in every headless encounter), [method choose]
## says null and the Talk is settled on the species' Talker chance, as it was before dialogues.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const DialogueStep := preload("res://scripts/encounter/dialogue_step.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const Objects := preload("res://scripts/encounter/encounter_objects.gd")
const Qte := preload("res://scripts/encounter/qte.gd")
const RivalTactics := preload("res://scripts/encounter/agents/rival_tactics.gd")

enum Outcome { SATISFIED, EFFECTIVE, INEFFECTIVE, BACKFIRED }

## The formats each mood usually takes, the doc's first one first. A hostile rival has none: it
## refuses, or opens one only because an ability made it Talk.
const MOOD_FORMATS := {
	Mood.Adjective.SHY: [GameEnums.DialogueFormat.CONFIDENCE, GameEnums.DialogueFormat.SMALL_TALK],
	Mood.Adjective.SERENE:
	[GameEnums.DialogueFormat.SMALL_TALK, GameEnums.DialogueFormat.CONFIDENCE],
	Mood.Adjective.CURIOUS:
	[GameEnums.DialogueFormat.MULTIPLE_CHOICE, GameEnums.DialogueFormat.CONFIDENCE],
	Mood.Adjective.CAUTIOUS:
	[GameEnums.DialogueFormat.TRIAL, GameEnums.DialogueFormat.MULTIPLE_CHOICE],
	Mood.Adjective.INDIFFERENT:
	[GameEnums.DialogueFormat.SMALL_TALK, GameEnums.DialogueFormat.REQUEST],
	Mood.Adjective.CONCERNED:
	[GameEnums.DialogueFormat.REQUEST, GameEnums.DialogueFormat.MULTIPLE_CHOICE],
	Mood.Adjective.FEARFUL: [GameEnums.DialogueFormat.CONFIDENCE],
	Mood.Adjective.WARY: [GameEnums.DialogueFormat.TRIAL],
	Mood.Adjective.HOSTILE: [],
}

## The empathy a format calls for. A request and small talk call for none.
const EMPATHY := {
	GameEnums.DialogueFormat.CONFIDENCE: GameEnums.Empathy.AFFECTIS,
	GameEnums.DialogueFormat.MULTIPLE_CHOICE: GameEnums.Empathy.COGNITIS,
	GameEnums.DialogueFormat.TRIAL: GameEnums.Empathy.SOMATIS,
}


## What came of a dialogue, for Talk to log and reward.
class Exchange:
	var outcome := Outcome.INEFFECTIVE
	## What was said, and what was gained.
	var lines: Array = []

	func is_effective() -> bool:
		return outcome in [Outcome.SATISFIED, Outcome.EFFECTIVE]


# --- Accepted or not ---


## Whether `rival` refuses a dialogue the player opens: locked or hostile, or too frightened.
static func refuses(rival: EncounterIndividual) -> bool:
	if rival.mood == null:
		return false
	if rival.mood.locked:
		return true
	match rival.mood.adjective():
		Mood.Adjective.HOSTILE:
			return true
		Mood.Adjective.FEARFUL:
			return rival.mood.drive <= BalanceData.current().dialogue_refusal_drive
	return false


## `speaker`'s Talk is refused: its turn is spent and nothing is learnt. A hostile rival attacks it
## on its own turn.
static func refuse(m, speaker: EncounterIndividual, action: EncounterAction, rival) -> void:
	m.last_talk_effective = false
	if rival.mood.adjective() == Mood.Adjective.HOSTILE:
		m._angered[rival] = speaker
	m._emit_turn(speaker, action, [m._tr("LOG_DIALOGUE_REFUSED") % rival.display_name()])


# --- Which dialogue ---


## The dialogue `rival` and `character` will have, or null when none can be played.
static func choose(m, rival: EncounterIndividual, character: EncounterIndividual) -> DialogueData:
	if not m.dialogue_runner.is_valid() or not m.dialogue_provider.is_valid():
		return null
	# "They will have their own dialogue lines": an agent does not borrow its variety's.
	if rival.is_coal_vetch_agent or rival.species == null:
		return null
	if rival.mood == null:
		return null
	var look := look_of(m, character)
	var provocations: Array = []
	var ordinary: Array = []
	for d in m.dialogue_provider.call(rival.species_id()):
		if _fits(m, d, rival):
			(provocations if d.provocative else ordinary).append(d)
	if Mood.shuns(rival.species_id(), look) and not provocations.is_empty():
		return _draw(m, provocations)
	for format in formats(rival, look, m.costume):
		var fitting: Array = ordinary.filter(func(d): return d.format == format)
		if not fitting.is_empty():
			return _draw(m, fitting)
	return null


static func _draw(m, among: Array) -> DialogueData:
	return among[m._dialogue_rng.randi_range(0, among.size() - 1)]


## The formats open to `rival` with a character that looks like `look`, the one it wants first. The
## others are what it falls back on when nothing is written for the first. `costume` is the one the
## duo wears, "" without one.
static func formats(rival: EncounterIndividual, look: StringName, costume := &"") -> Array:
	if rival.mood == null:
		return []
	var out: Array = MOOD_FORMATS[rival.mood.adjective()].duplicate()
	for format in out:
		if meets_need(rival, format):
			_put_first(out, format)
			break
	# "A costume of its own species": the rival confides in one of its kin.
	if costume != &"" and costume == rival.species_id():
		_put_first(out, GameEnums.DialogueFormat.CONFIDENCE)
	# "Trial or provocation" for an appearance it shuns: [method choose] looks for a provocation
	# first, of any format, and the trial is for when none is written.
	if Mood.shuns(rival.species_id(), look):
		_put_first(out, GameEnums.DialogueFormat.TRIAL)
	return out


## The species a player character looks like: its costume's while it wears one.
static func look_of(m, character: EncounterIndividual) -> StringName:
	return m.costume if m.costume != &"" else character.species_id()


## Whether `format` calls for the empathy `rival`'s species responds to best.
static func meets_need(rival: EncounterIndividual, format: GameEnums.DialogueFormat) -> bool:
	if rival.species == null or rival.species.need == GameEnums.Empathy.NONE:
		return false
	return EMPATHY.get(format, GameEnums.Empathy.NONE) == rival.species.need


static func _put_first(list: Array, format: GameEnums.DialogueFormat) -> void:
	list.erase(format)
	list.push_front(format)


static func _fits(m, dialogue: DialogueData, rival: EncounterIndividual) -> bool:
	if dialogue.special_encounter != &"" or not dialogue.species.has(rival.species_id()):
		return false
	if dialogue.about_teammate and m.all_players.size() < 2:
		return false
	return (
		dialogue.format != GameEnums.DialogueFormat.REQUEST
		or not wanted_objects(dialogue, rival).is_empty()
	)


## What a request is satisfied by: its own objects, or its species' when it names none.
static func wanted_objects(dialogue: DialogueData, rival: EncounterIndividual) -> Array:
	return dialogue.objects if not dialogue.objects.is_empty() else rival.species.need_objects


# --- Playing it ---


## Plays `dialogue` to its end, `character` answering, and moves the rival's mood. A coroutine: the
## screen takes the time the player does. [method settle] does what has to wait for the turn to be
## in the log.
static func hold(
	m, dialogue: DialogueData, rival: EncounterIndividual, character: EncounterIndividual
) -> Exchange:
	var out := Exchange.new()
	_note_said(m, out, rival, m._tr(dialogue.line_key()))
	if dialogue.is_question():
		await _play_question(m, out, dialogue, rival, character)
	elif dialogue.format == GameEnums.DialogueFormat.REQUEST:
		await _play_request(m, out, dialogue, rival, character)
	else:
		await _play_scene(m, out, dialogue, rival, character)
	match out.outcome:
		Outcome.SATISFIED:
			out.lines.append(m._tr("LOG_DIALOGUE_SATISFIED") % rival.display_name())
		Outcome.EFFECTIVE:
			rival.feel(&"talk_need" if meets_need(rival, dialogue.format) else &"talk_effective")
		Outcome.INEFFECTIVE:
			rival.feel(&"talk_ineffective")
		Outcome.BACKFIRED:
			rival.feel(&"provoked")
			rival.mood.turn_hostile()
			m._angered[rival] = character
			out.lines.append(m._tr("LOG_DIALOGUE_BACKFIRED") % rival.display_name())
	if out.is_effective():
		_maybe_gift(m, out, rival)
	return out


## Once the turn is out: a satisfied rival leaves the encounter.
static func settle(m, exchange: Exchange, rival: EncounterIndividual) -> void:
	if exchange.outcome == Outcome.SATISFIED:
		m.pacify(rival)


## Confidence and multiple choice: the player picks an answer. An open rival lets a neutral one pass
## and asks again, [member BalanceData.dialogue_second_chances] times.
static func _play_question(m, out: Exchange, dialogue: DialogueData, rival, character) -> void:
	var balance := BalanceData.current()
	var left: Array = range(dialogue.answers.size())
	_shuffle(left, m._dialogue_rng)
	var chances: int = balance.dialogue_second_chances if rival.mood.openness() > 0 else 0
	var said: String = m._tr(dialogue.line_key())
	while true:
		var step := _step(DialogueStep.Kind.CHOOSE, dialogue, rival, character, said)
		for rank in left:
			step.options.append(m._tr(dialogue.answer_key(rank)))
		var rank: int = left[await _ask(m, step)]
		var reaction: String = m._tr(dialogue.answer_reaction_key(rank))
		_note_said(m, out, character, m._tr(dialogue.answer_key(rank)))
		_note_said(m, out, rival, reaction)
		var tone: DialogueData.Tone = dialogue.answers[rank]
		var belittling := rank == dialogue.belittling_answer
		if tone == DialogueData.Tone.NEUTRAL and not belittling and chances > 0 and left.size() > 1:
			chances -= 1
			left.erase(rank)
			said = reaction
			continue
		await _ask(m, _step(DialogueStep.Kind.SAY, dialogue, rival, character, reaction))
		match tone:
			DialogueData.Tone.PLEASING:
				out.outcome = Outcome.EFFECTIVE
			DialogueData.Tone.PROVOCATIVE:
				out.outcome = Outcome.BACKFIRED
		if belittling:
			# "Counts as a bad dialogue", whatever the rival made of it.
			if out.outcome == Outcome.EFFECTIVE:
				out.outcome = Outcome.INEFFECTIVE
			m.psy_raised.emit(balance.dialogue_belittling_psy)
		return


## A request: the player hands over an object, or nothing. An open rival is clear about what it
## would like, and only that is offered; with any other the player looks through the inventory for
## what was meant. An object it did not ask for stays with the player.
static func _play_request(m, out: Exchange, dialogue: DialogueData, rival, character) -> void:
	var wanted := wanted_objects(dialogue, rival)
	var clear: bool = rival.mood.openness() > 0
	var offered: Array = []
	var owned: Dictionary = m.inventory_view.call() if m.inventory_view.is_valid() else {}
	for id in owned:
		if int(owned[id]) > 0 and (not clear or wanted.has(StringName(id))):
			offered.append(StringName(id))
	var step := _step(
		DialogueStep.Kind.CHOOSE, dialogue, rival, character, m._tr(dialogue.line_key())
	)
	for id in offered:
		step.options.append(m._tr("UI_DIALOGUE_GIVE") % Objects.object_name(m, id))
	step.options.append(m._tr("UI_DIALOGUE_GIVE_NOTHING"))
	if clear:
		var names: PackedStringArray = []
		for id in wanted:
			names.append(Objects.object_name(m, id))
		step.hint = m._tr("UI_DIALOGUE_WANTS") % [rival.display_name(), ", ".join(names)]
	var picked: int = await _ask(m, step)
	if picked < offered.size() and wanted.has(offered[picked]):
		m.object_consumed.emit(offered[picked])
		out.lines.append(
			(
				m._tr("LOG_DIALOGUE_GIVEN")
				% [
					character.display_name(),
					Objects.object_name(m, offered[picked]),
					rival.display_name()
				]
			)
		)
		out.outcome = Outcome.SATISFIED
		return
	var reaction: String = m._tr(dialogue.reaction_key(false))
	_note_said(m, out, rival, reaction)
	await _ask(m, _step(DialogueStep.Kind.SAY, dialogue, rival, character, reaction))
	m._requests[rival] = wanted
	if dialogue.attacks:
		out.outcome = Outcome.BACKFIRED


## A trial, won or lost by the player; small talk, which asks nothing of the player and turns on how
## the rival listens.
static func _play_scene(m, out: Exchange, dialogue: DialogueData, rival, character) -> void:
	var line: String = m._tr(dialogue.line_key())
	await _ask(m, _step(DialogueStep.Kind.SAY, dialogue, rival, character, line))
	var good: bool = rival.mood.listening >= BalanceData.current().dialogue_small_talk_listening
	if dialogue.format == GameEnums.DialogueFormat.TRIAL:
		var step := _step(DialogueStep.Kind.TRIAL, dialogue, rival, character, line)
		step.qte = trial_for(rival)
		good = await _ask(m, step) > 0
	var reaction: String = m._tr(dialogue.reaction_key(good))
	_note_said(m, out, rival, reaction)
	await _ask(m, _step(DialogueStep.Kind.SAY, dialogue, rival, character, reaction))
	if good:
		out.outcome = Outcome.EFFECTIVE


## The trial `rival` puts the player to: the one quick-time event there is, slower and wider the
## more open the rival, by [member BalanceData.dialogue_trial_ease] a point of listening.
static func trial_for(rival: EncounterIndividual):
	var qte = Qte.from_balance()
	var ease_factor: float = maxf(
		1.0 + rival.mood.listening * BalanceData.current().dialogue_trial_ease, 0.1
	)
	qte.period *= ease_factor
	qte.zone_width = minf(qte.zone_width * ease_factor, 1.0)
	return qte


static func _step(
	kind: DialogueStep.Kind, dialogue: DialogueData, rival, character, text: String
) -> DialogueStep:
	var step := DialogueStep.new()
	step.kind = kind
	step.format = dialogue.format
	step.rival = rival
	step.character = character
	step.text = text
	return step


## Hands a step to the screen. An answer out of range is brought back to the nearest one.
static func _ask(m, step: DialogueStep) -> int:
	@warning_ignore("redundant_await")
	var answer := int(await m.dialogue_runner.call(step))
	return clampi(answer, 0, maxi(step.options.size() - 1, 1))


static func _note_said(m, out: Exchange, who: EncounterIndividual, text: String) -> void:
	out.lines.append(m._tr("LOG_DIALOGUE_SAID") % [who.display_name(), text])


## "Players may also get the occasional object through effective dialogues": one of those the rival
## carries.
static func _maybe_gift(m, out: Exchange, rival: EncounterIndividual) -> void:
	if rival.carried_objects.is_empty():
		return
	if m._dialogue_rng.randf() >= BalanceData.current().dialogue_gift_chance:
		return
	var at: int = m._dialogue_rng.randi_range(0, rival.carried_objects.size() - 1)
	var gift: StringName = rival.carried_objects[at]
	rival.carried_objects.remove_at(at)
	m.object_obtained.emit(gift)
	out.lines.append(
		m._tr("LOG_DIALOGUE_GIFT") % [rival.display_name(), Objects.object_name(m, gift)]
	)


## Fisher-Yates on the dialogues' own dice: Array.shuffle would use the global ones.
static func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var kept = list[i]
		list[i] = list[j]
		list[j] = kept


# --- Afterwards ---


## Whether `rival` asked for `object_id` in a dialogue and is still waiting: given to it later, the
## object satisfies it all the same.
static func still_wants(m, rival: EncounterIndividual, object_id: StringName) -> bool:
	return m._requests.has(rival) and m._requests[rival].has(object_id)


## The attack a rival owes whoever provoked it or tried to talk to it while hostile: one of its
## abilities, drawn as usual but aimed at them. Null when it owes none, or nothing can reach them:
## it then decides as usual.
static func attack_action(m, rival: EncounterIndividual) -> EncounterAction:
	if not m._angered.has(rival):
		return null
	var prey: EncounterIndividual = m._angered[rival]
	m._angered.erase(rival)
	if prey.is_dissolved() or prey.has_left():
		return null
	var attacks: Array = []
	for o in RivalTactics.options(rival, m):
		var action: EncounterAction = o.action
		if action.kind != EncounterAction.Kind.ABILITY or action.targets != [prey]:
			continue
		if m.is_offensive(action.ability):
			attacks.append(o)
	if attacks.is_empty():
		return null
	m._note(m._tr("LOG_DIALOGUE_ATTACK") % [rival.display_name(), prey.display_name()])
	return RivalTactics.choose(attacks, m._dialogue_rng)


## "When a rival is pacified, each other individual of the same species in its group has X % chance
## of being pacified as well." X is [member BalanceData.dialogue_pacify_group_chance]; at 0, no die
## is thrown. Those it wins over win nobody over in turn.
static func spread_peace(m, pacified: EncounterIndividual) -> void:
	var chance := BalanceData.current().dialogue_pacify_group_chance
	if chance <= 0.0:
		return
	for other in m.rivals.duplicate():
		if other.is_dissolved() or other.species_id() != pacified.species_id():
			continue
		if m._dialogue_rng.randf() < chance:
			m.withdraw(other, m.PACIFIED)
