## The base actions every individual has, whatever its abilities: Meditate, Talk and Examine,
## and the Examines an ability makes on the side. Static functions on the [EncounterManager]
## handed in, kept out of its file for size, as `encounter_objects.gd` is.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const CoalVetch := preload("res://scripts/encounter/encounter_coal_vetch.gd")
const Dialogues := preload("res://scripts/encounter/encounter_dialogues.gd")
const Moods := preload("res://scripts/encounter/encounter_moods.gd")
const Objects := preload("res://scripts/encounter/encounter_objects.gd")
const Recurring := preload("res://scripts/encounter/encounter_recurring.gd")
const RivalTactics := preload("res://scripts/encounter/agents/rival_tactics.gd")


## What the modifiers on a speaker make of a Talk's IFP. See [method _talk_yield].
class TalkYield:
	## The row of the IFP table the yield is looked up under.
	var ifp_action := GameEnums.IfpAction.TALK_RIVAL
	## The factor on that row's amount.
	var factor := 1.0
	## The log lines that say so.
	var lines: Array = []


## Meditate: "character recovers X ETH; damage +Y % until next turn".
##
## The bonus applies to damage DEALT — a design decision, the doc does not say — and lands
## on the meditating individual's NEXT turn, the only moment it could strike anyway.
static func meditate(
	m: EncounterManager, individual: EncounterIndividual, action: EncounterAction
) -> void:
	var before := individual.eth
	var balance := BalanceData.current()
	# Catatonia: each step it left adds the per-condition step to both the ETH and the bonus.
	var boost := 1.0 + individual.consume_meditate_boost() * balance.modifier_per_condition
	var damage_bonus: float = balance.meditate_damage_bonus * boost
	individual.recover_eth(ceili(balance.meditate_eth * boost))
	individual.grant_next_turn_damage_bonus(damage_bonus)
	var lines: Array = [
		m._tr("LOG_MEDITATE") % [before, individual.eth, roundi(damage_bonus * 100.0)]
	]
	lines.append_array(Recurring.shake_off(m, individual))
	Moods.meditated(m, individual)
	# Troublesome Secret, Numbing Secret: their bans last "until it Meditates".
	if ActionRules.end_on_meditate(individual) > 0:
		lines.append(m._tr("LOG_BANS_LIFTED_BY_MEDITATE") % individual.display_name())
	m._emit_turn(individual, action, lines)


## Talk: "initiate dialogue with rival". Earns IFP, fewer if the dialogue is not effective.
##
## A rival may refuse the player's. Otherwise the two have one of the dialogues written for the
## rival, within this turn, whichever of them opened it: hence the coroutine. When none can be
## played ([method Dialogues.choose]) the Talk is settled on a chance, at once.
static func talk(
	m: EncounterManager, individual: EncounterIndividual, action: EncounterAction
) -> void:
	var target := m._first_target(action)
	if target == null:
		m._emit_turn(individual, action, [m._tr("LOG_TALK_NO_TARGET")])
		return
	# Only a dialogue with the other side is one: talking to one's teammate (Serene Waves)
	# reveals nothing on the map and earns no IFP on a species already in the duo.
	var with_opponent := target.is_player != individual.is_player
	var rival := target if individual.is_player else individual
	var exchange: Dialogues.Exchange = null
	if with_opponent:
		if individual.is_player and Dialogues.refuses(rival):
			Dialogues.refuse(m, individual, action, rival)
			return
		var character := individual if individual.is_player else target
		var dialogue := Dialogues.choose(m, rival, character)
		if dialogue != null:
			exchange = await Dialogues.hold(m, dialogue, rival, character)
	var effective := false
	if exchange != null:
		effective = exchange.is_effective()
	else:
		effective = m.rng.randf() < talk_chance(m, individual, target)
		if with_opponent:
			Moods.talked(rival, effective)
	m.last_talk_effective = effective and with_opponent
	# What modifies a Talk's yield is on a player character that opens one.
	var talk_yield := TalkYield.new()
	if individual.is_player:
		talk_yield = _talk_yield(m, individual, effective)
	# A dialogue teaches the player about the rival whoever opened it; a Talk settled on a chance
	# only when it is the player's, there being nothing to hear in a rival's.
	if with_opponent and (individual.is_player or exchange != null):
		m.ifp_earned.emit(
			rival.species_id(),
			talk_yield.ifp_action,
			rival.is_forlorn,
			effective,
			talk_yield.factor
		)
	var verdict := m._tr("LOG_DIALOGUE_EFFECTIVE" if effective else "LOG_DIALOGUE_INEFFECTIVE")
	var lines: Array = [m._tr("LOG_TALK") % [target.display_name(), verdict]]
	if exchange != null:
		lines = exchange.lines + lines
	lines.append_array(talk_yield.lines)
	m._emit_turn(individual, action, lines)
	# Talents that react to a resolved Talk: Serene Waves heals the teammate, Slick Merchant
	# gives the rival the speaker's own weakness.
	var speaker_team := m.allies_of(individual)
	for t in m._talents:
		if speaker_team.has(t.owner):
			t.on_talk_resolved(m, individual, target, effective)
	if exchange != null:
		Dialogues.settle(m, exchange, rival)


## The chance that a Talk from `individual` to `target` is effective, when no dialogue is written
## that the two could have.
##
## A PLACEHOLDER for the dialogues still to be written: the species' talker_chance, which actually
## describes how likely the RIVAL is to open a conversation. A proxy, not the rule. See
## docs/roadmap.md.
static func talk_chance(
	m: EncounterManager, individual: EncounterIndividual, target: EncounterIndividual
) -> float:
	var chance: float = m.talker_chance(target)
	# Talents on the speaker's side may adjust it — Slick Merchant adds 15 % over the first
	# three turns, applied to that same proxy.
	var speaker_team := m.allies_of(individual)
	for t in m._talents:
		if speaker_team.has(t.owner):
			chance = t.modify_talk_chance(m, individual, target, chance)
	return chance


## Examine: "gets info on rival; reveals objects they carry; rival may react with Talk or
## Challenge". The IFP are awarded — Examine "works all the time" — the rival's objects are
## revealed, and the rival may react on its next turn ([method examine_reaction]).
static func examine(
	m: EncounterManager, individual: EncounterIndividual, action: EncounterAction
) -> void:
	var target := m._first_target(action)
	if target == null:
		m._emit_turn(individual, action, [m._tr("LOG_EXAMINE_NO_TARGET")])
		return
	# The yield is the table's amount times the info factor: the bonuses on the examiner
	# (Priming, Catatonia) and its talents (Recon Glide's 10 %). GameSession rounds it.
	var info := m.examine_factor(individual, target)
	m.ifp_earned.emit(
		target.species_id(), GameEnums.IfpAction.EXAMINE_RIVAL, target.is_forlorn, true, info
	)
	var suffix := m._tr("LOG_EXAMINE_INFO_FACTOR") % info if not is_equal_approx(info, 1.0) else ""
	var lines: Array = [m._tr("LOG_EXAMINE") % [target.display_name(), suffix]]
	# Repeated Examines of one rival draw the Coal Vetch's eye.
	if CoalVetch.count_examine(m, individual, target) and CoalVetch.may_appear(m, target):
		lines.append(CoalVetch.appears(m, m.VETCH_EXAMINES))
	lines.append_array(Objects.reveal(m, individual, target))
	m._emit_turn(individual, action, lines)
	# After the turn is logged, so that the line about it comes under this Examine.
	if examined_twice(m, target):
		Moods.see_through(m, individual, [target])
	examine_reaction(m, individual, target)


## Examine: "rival may react with Talk or Challenge". After a player character's Examine, the
## examined rival is set to react with [member BalanceData.examine_reaction_chance]. It does so
## on its next turn, in place of the action it would have chosen ([method reaction_action]): not
## at once, which would give it two turns in a row (design doc reply, 2026-12-11: "too steep if
## an offensive ability is chosen"). The last examiner is the one it reacts to. Its dice are the
## manager's `_reaction_rng`, so that an encounter where nobody Examines replays as it did.
static func examine_reaction(
	m: EncounterManager, examiner: EncounterIndividual, examined: EncounterIndividual
) -> void:
	if not examiner.is_player or not m.rivals.has(examined):
		return
	if examined.is_dissolved() or examiner.is_dissolved() or examiner.has_left():
		return
	if m._reaction_rng.randf() >= BalanceData.current().examine_reaction_chance:
		return
	m._pending_reactions[examined] = examiner


## The reaction `individual` owes, if any, as the action of the turn it is starting: a Talk to
## its last examiner or an ability on it, chosen as [method RivalTactics.examine_reaction] says.
## The debt is settled by this turn whatever happens (null when the examiner is gone or nothing
## can reach it: the rival then decides as usual).
static func reaction_action(
	m: EncounterManager, individual: EncounterIndividual
) -> EncounterAction:
	if not m._pending_reactions.has(individual):
		return null
	var examiner: EncounterIndividual = m._pending_reactions[individual]
	m._pending_reactions.erase(individual)
	if examiner.is_dissolved() or examiner.has_left() or not m.players.has(examiner):
		return null
	var action := RivalTactics.examine_reaction(individual, examiner, m, m._reaction_rng)
	if action != null:
		m._note(
			m._tr("LOG_EXAMINE_REACTION") % [individual.display_name(), examiner.display_name()]
		)
	return action


## The Examines an ability made of other individuals (Halo Effect). Only a player character's
## Examine of a rival earns IFP.
static func carry_out_examines(
	m: EncounterManager, individual: EncounterIndividual, ctx: EncounterContext
) -> void:
	if not individual.is_player:
		return
	for entry in ctx.examines:
		var target: EncounterIndividual = entry[0]
		if not m.rivals.has(target) or target.is_dissolved():
			continue
		m.ifp_earned.emit(
			target.species_id(),
			GameEnums.IfpAction.EXAMINE_RIVAL,
			target.is_forlorn,
			true,
			m.examine_factor(individual, target, entry[1])
		)
		if CoalVetch.count_examine(m, individual, target) and CoalVetch.may_appear(m, target):
			m._note(CoalVetch.appears(m, m.VETCH_EXAMINES))
		if examined_twice(m, target):
			ctx.reached.append(target)  # seen through once the ability is logged


## Whether the player characters have examined `target` at least twice in this encounter.
static func examined_twice(m: EncounterManager, target: EncounterIndividual) -> bool:
	return int(m._examine_counts.get(target, 0)) >= 2


## What the next-turn modifiers on a speaker make of a Talk's IFP. Active Listening is spent by
## the Talk it changes whether or not the dialogue worked; only an effective one yields like an
## Examine, so an ineffective Talk stays [constant GameEnums.IfpAction.TALK_RIVAL] and gets the
## ineffective row ([method GameSession.award_ifp]).
static func _talk_yield(
	m: EncounterManager, individual: EncounterIndividual, effective: bool
) -> TalkYield:
	var out := TalkYield.new()
	out.factor = individual.talk_info_factor
	if individual.consume_talk_as_examine():
		out.lines.append(m._tr("LOG_TALK_YIELDS_EXAMINE"))
		if effective:
			out.ifp_action = GameEnums.IfpAction.EXAMINE_RIVAL
	else:
		out.factor *= individual.talk_penalty_factor  # Hardening's, which Active Listening escapes
	if not is_equal_approx(out.factor, 1.0):
		out.lines.append(m._tr("LOG_TALK_INFO_PENALIZED") % out.factor)
	return out
