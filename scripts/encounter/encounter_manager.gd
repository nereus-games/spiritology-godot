## Runs an encounter: turn order, action resolution, and how it ends.
##
## Wires the effect system ([EffectCatalog]) onto the combat state ([EncounterIndividual],
## [EncounterTimeline]). The model is per ROUND: everyone acts once, per-turn state is
## wiped at the start, pending reordering is applied at the end.
##
## The manager does not DECIDE. Each turn it asks the individual's [EncounterAgent]. By
## default every individual has an [AutoAgent], so [method run] resolves the whole encounter
## in one go without ever suspending — that is what makes it testable headless. Putting a
## [UiAgent] on an individual makes its turns playable; the loop itself does not change.
extends Node

const ActionRules := preload("res://scripts/encounter/action_rules.gd")
const AbilityScript := preload("res://scripts/encounter/effects/ability_script.gd")
const AutoAgent := preload("res://scripts/encounter/agents/auto_agent.gd")
const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterAgent := preload("res://scripts/encounter/agents/encounter_agent.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterTimeline := preload("res://scripts/encounter/encounter_timeline.gd")

## An individual's chosen action is about to be resolved; [signal turn_taken] will announce it.
## What is announced in between (IFP earned) belongs under that turn.
signal turn_started(individual: EncounterIndividual)
## The action was resolved. `lines` is the log its effects produced.
signal turn_taken(
	individual: EncounterIndividual, action: EncounterAction, lines: PackedStringArray
)
## An ability that was watching for something reacted to it. `lines` is what it did. Announced
## separately from [signal turn_taken] because the one who reacts is not the one whose turn it is.
signal reaction_noted(reactor: EncounterIndividual, ability: AbilityData, lines: PackedStringArray)
## An affliction carried in from the map acted: poison took DEN off `individual`, or disarray
## turned its action into another. `line` is already translated. Announced apart from
## [signal turn_taken] because poison belongs to no turn.
signal affliction_noted(individual: EncounterIndividual, line: String)
## A line of the log that belongs to no one's turn: a talent acting, the Coal Vetch appearing.
## Already translated.
signal line_noted(line: String)
## How the encounter ended — see [method _check_end] for when each one applies:
## &"victory", &"defeat", &"fled", &"pacified", &"rivals_fled", &"timeout".
signal ended(result: StringName)

## A member of the Coal Vetch has appeared in the encounter, and joined the rivals
## (`encounter_coal_vetch.gd`). `cause` is [constant VETCH_EXAMINES], [constant VETCH_ABILITY] or
## [constant VETCH_STEAL]. It happens at most once per encounter.
signal agent_appeared(cause: StringName)
## A rival saw through the costume: the player characters no longer wear it.
signal costume_lost

## An individual left the encounter before its end. `reason` is [constant FLED] or
## [constant PACIFIED].
signal departed(individual: EncounterIndividual, reason: StringName)

## IFP earned by a player action on a rival — Examine, Talk, or dissolving it.
##
## The manager deliberately knows nothing of [GameSession]. Reaching for an autoload would
## tie it to a running game and cost it the ability to be tested on its own, so it
## announces what happened and the encounter UI relays it to
## [method GameSession.award_ifp]. `yield_factor` scales the amount the table gives — 1.0 unless
## a next-turn modifier acts on it (Hardening's Talk penalty).
signal ifp_earned(
	species_id: StringName,
	action: GameEnums.IfpAction,
	is_forlorn: bool,
	dialogue_effective: bool,
	yield_factor: float
)

## An object was spent by a Use / Give action — "Objects are all consumable items". The UI
## removes it from the inventory, for the same reason as [signal ifp_earned].
signal object_consumed(object_id: StringName)

## A player character came away with an object taken from a rival (Steal). The UI puts it in the
## inventory, as it removes a consumed one.
signal object_obtained(object_id: StringName)

## Belittling the teammate in a dialogue: the PSY score goes up by `amount`. The UI relays it, as it
## does [signal ifp_earned].
signal psy_raised(amount: int)

## Turns an object slug into [ObjectData]. Injected by the UI, again so that the manager
## needs no autoload.
var object_provider: Callable = Callable()

## What the players own, as a Dictionary of slug -> count: a copy, never the inventory itself.
## Injected like [member object_provider] and for the same reason. Invalid in a harness without an
## inventory, where the players own nothing.
var inventory_view: Callable = Callable()

## A species' encyclopaedia percentage, by its id; injected likewise (Absorption Guard).
var page_percent: Callable = Callable()
## How many abilities the encyclopaedia has revealed; injected likewise (Tiresome Listing).
var recorded_abilities: Callable = Callable()

## Reveals one hidden thing on the exploration map the encounter was entered from, and
## returns whether it found anything. Injected like [member object_provider], for the same
## reason: the manager must not reach the dungeon. Invalid in a harness without a map.
var map_reveal: Callable = Callable()

## Plays the quick-time event behind a Run Away that has one (Slick Merchant) for the
## individual it is given, and returns whether it was passed; a coroutine may be supplied. Injected
## like [member object_provider]: the manager draws nothing. Invalid, as in every check and every
## harness without a screen, the QTE is skipped and counts as passed, which is also what makes a
## run reproducible. A rival never plays it, whatever is set here. See `qte.gd`.
var qte_runner: Callable = Callable()

## The [DialogueData] written for a species, by its slug. Injected like [member object_provider].
var dialogue_provider: Callable = Callable()

## Shows one moment of a dialogue (`dialogue_step.gd`) and returns what the player answered: the
## rank of an option, or 1 / 0 for a trial. A coroutine. Injected like [member qte_runner]; invalid,
## there is nobody to answer, and a Talk is settled on a chance (`encounter_dialogues.gd`).
var dialogue_runner: Callable = Callable()

## Whether the LAST Talk of the encounter was effective. False until one is resolved.
var last_talk_effective := false

const ABILITY_DIR := "res://data/abilities/"

## Why a Coal Vetch agent came: repeated Examines of one rival, a player character's Use Ability,
## or the risk Steal carries.
const VETCH_EXAMINES := &"examines"
const VETCH_ABILITY := &"ability"
const VETCH_STEAL := &"steal"

## Why an individual left: it ran away (Run Away, a smoke bomb, Ghosting)...
const FLED := &"fled"
## ...or it was talked out of the encounter, satisfied: see [method pacify].
const PACIFIED := &"pacified"

## Resolves a talent to its script. Reached by preload rather than by name: neither
## [TalentCatalog] nor [TalentScript] declares a `class_name`, because only the editor
## regenerates the global class cache and this game is launched from the command line.
const TalentCatalog := preload("res://scripts/encounter/talents/talent_catalog.gd")
const EncounterEvent := preload("res://scripts/encounter/encounter_event.gd")
const EncounterHistory := preload("res://scripts/encounter/encounter_history.gd")
const ExamineYield := preload("res://scripts/encounter/effects/examine_yield.gd")
const Afflictions := preload("res://scripts/encounter/encounter_afflictions.gd")
const Objects := preload("res://scripts/encounter/encounter_objects.gd")
const CoalVetch := preload("res://scripts/encounter/encounter_coal_vetch.gd")
const BaseActions := preload("res://scripts/encounter/encounter_base_actions.gd")
const Dialogues := preload("res://scripts/encounter/encounter_dialogues.gd")
const Departures := preload("res://scripts/encounter/encounter_departures.gd")
const Moods := preload("res://scripts/encounter/encounter_moods.gd")
const Recurring := preload("res://scripts/encounter/encounter_recurring.gd")

## The individuals still IN the encounter, dissolved ones included. One who leaves is taken out
## of these lists and out of the turn order, so that no targeting rule, no talent and no
## ability has to learn about departures.
var players: Array = []
var rivals: Array = []
## Everyone who took part, in the order [method setup] received them — departed included.
## What [method rival_report] reads.
var all_players: Array = []
var all_rivals: Array = []
var timeline: EncounterTimeline
var rng := RandomNumberGenerator.new()
## Species whose encyclopaedia page is complete — one of the damage conditions.
var completed_species: Dictionary = {}
## The PSY score the encounter is played at, handed in by whoever opens it: the manager reads
## no autoload. See [method psy_above].
var psy_score := 0
## What the dungeon adds to every rival's Talker chance, handed in the same way. See
## [member DungeonConfig.talker_chance_bonus].
var talker_chance_bonus := 0.0

## How the encounter ended, &"" while it is still running.
##
## [method run] is a coroutine, so its return value is only reachable with `await`.
## Callers that cannot wait read this field, or listen to [signal ended].
var result := &""

## Current round, 1-based; 0 before the encounter starts.
var round_number := 0

var encounter_log: PackedStringArray = PackedStringArray()

## Per-individual agents. Anyone absent from here uses [member default_agent].
var _agents: Dictionary = {}
var default_agent: EncounterAgent = AutoAgent.new()

## One [TalentScript] per individual that actually carries a talent. The manager calls their
## hooks at the points of the loop that matter: start and end, a resolved Talk, a
## single-use ability spent.
var _talents: Array = []

var _round_energy := GameEnums.Energy.NONE
## Each individual's own random energy for the round, by individual: what a Variable ability takes
## when its user has no weakness (see [method ability_energy]).
var _own_energies: Dictionary = {}

## The damage the action being resolved dealt, for the reactions that care whether it dealt any.
var _action_damage := 0

## Who did what to whom so far, turn by turn. Read by the abilities, through their context.
var history := EncounterHistory.new()

## The teammate that may refuse to act (PSY above rung 4), and whether its next action is the
## one it always refuses. Armed by [method enable_refusal]; nobody refuses by default.
var _refusing: EncounterIndividual = null
var _refuse_next := false

## Whether a member of the Coal Vetch has come into the encounter: one comes at most. It is a
## rival individual among the others (see `encounter_coal_vetch.gd`), and makes Steal likelier to
## fail while it is there (`encounter_objects.gd`).
var coal_vetch_present := false

## Examines the player side made of each rival, by rival: what repeated Examines are counted on.
var _examine_counts: Dictionary = {}
## Whether the player side's first Use Ability has rolled for the Coal Vetch already.
var _ability_rolled := false
## The rivals set to react to an Examine on their next turn, each to its examiner (see
## [method BaseActions.examine_reaction]).
var _pending_reactions: Dictionary = {}
## The species whose costume the player characters wear, "" without one. Set by whoever opens the
## encounter; a rival of that species may see through it (`encounter_moods.gd`).
var costume := &""
## The dissolved rivals the others have already felt the loss of (see `encounter_moods.gd`).
var _mourned: Dictionary = {}
## The rivals a dialogue turned against a player character, each to that character: they attack it
## on their next turn. And what each rival asked for in vain. See `encounter_dialogues.gd`.
var _angered: Dictionary = {}
var _requests: Dictionary = {}
## The line announcing that disarray swapped the action being resolved, until its turn is out.
var _deflection_note := ""

## The Coal Vetch's own dice. Kept apart from [member rng] on purpose: an agent that may or may
## not appear must not shift every other roll of a seeded encounter.
var _vetch_rng := RandomNumberGenerator.new()
## The dice of a rival's reaction to being examined, kept apart for the same reason (see
## [method BaseActions.examine_reaction]).
var _reaction_rng := RandomNumberGenerator.new()
## The dialogues' dice, apart for the same reason.
var _dialogue_rng := RandomNumberGenerator.new()
## The dice of [member _own_energies], apart for the same reason.
var _variable_rng := RandomNumberGenerator.new()


## Prepares the encounter. Resets the agents, so set any [UiAgent] AFTER calling this.
func setup(
	player_individuals: Array, rival_individuals: Array, seed: int = 0, completed: Dictionary = {}
) -> void:
	players = player_individuals.duplicate()
	rivals = rival_individuals.duplicate()
	all_players = player_individuals.duplicate()
	all_rivals = rival_individuals.duplicate()
	completed_species = completed
	rng.seed = seed
	result = &""
	_refusing = null
	_refuse_next = false
	coal_vetch_present = rival_individuals.any(func(r): return r.is_coal_vetch_agent)
	_examine_counts.clear()
	_ability_rolled = false
	_pending_reactions.clear()
	_mourned.clear()
	_angered.clear()
	_requests.clear()
	_deflection_note = ""
	_vetch_rng.seed = seed ^ 0xC0A1
	_reaction_rng.seed = seed ^ 0xE7A3
	_dialogue_rng.seed = seed ^ 0xD1A6
	_variable_rng.seed = seed ^ 0xFA1B
	_own_energies.clear()
	_agents.clear()
	EncounterIndividual.tag_namesakes(all_players + all_rivals)
	timeline = EncounterTimeline.new()
	# "Turn order is defined at random when the encounter begins". Not cosmetic: position
	# decides which weakness each individual exposes, so a fixed order would freeze the
	# weaknesses too. Drawn from the seeded rng above — different every encounter, and
	# reproducible for a given seed.
	timeline.setup(players + rivals, rng)
	history = EncounterHistory.new(all_players, all_rivals)
	_collect_talents()


## Arms the teammate's refusals. `first_action` makes its very next action a refusal; after
## that, each action is refused with [member BalanceData.psy_teammate_refusal_chance], drawn
## from [member rng]. The manager knows no autoload, so the caller decides whether PSY allows it.
func enable_refusal(teammate: EncounterIndividual, first_action: bool) -> void:
	_refusing = teammate
	_refuse_next = first_action


func _collect_talents() -> void:
	_talents.clear()
	for bearer in players + rivals:
		if bearer.species == null or bearer.species.talent == &"":
			continue
		var talent_data := _load_talent(bearer.species.talent)
		if talent_data == null:
			continue
		# One script per bearer: a talent two of a side carry acts twice, which is how it stacks.
		_talents.append(TalentCatalog.script_for(talent_data, bearer))


## Loads a [TalentData] by slug. Talents share `data/abilities/` with the abilities but are
## a different type, so `as TalentData` yields null for an ability slug — which is exactly
## what should happen.
func _load_talent(slug: StringName) -> TalentData:
	if slug == &"":
		return null
	var path := ABILITY_DIR + String(slug) + ".tres"
	return load(path) as TalentData if ResourceLoader.exists(path) else null


## An individual's Talker chance as the encounter reads it: its variety's, plus the dungeon's
## [member talker_chance_bonus] (nothing for a variety that never talks), a share lower for every
## rival above the first PSY rung ([member BalanceData.psy_talker_malus], "rival's Talker chance
## is 10% less") and for a Coal Vetch agent ([member BalanceData.coal_vetch_talk_factor]). What
## a rival opening a Talk and the proxy for a Talk that works both read.
func talker_chance(individual: EncounterIndividual) -> float:
	var chance: float = individual.species.talker_chance if individual.species else 0.0
	if individual.is_player:
		return chance
	if chance > 0.0:
		chance = clampf(chance + talker_chance_bonus, 0.0, 1.0)
	if individual.is_coal_vetch_agent:
		chance *= BalanceData.current().coal_vetch_talk_factor
	if psy_above(1):
		chance *= 1.0 - clampf(BalanceData.current().psy_talker_malus, 0.0, 1.0)
	return chance


## Is the encounter's PSY strictly above rung `rung` of the doc's ladder?
func psy_above(rung: int) -> bool:
	return BalanceData.current().psy_above(psy_score, rung)


## Every line this class logs goes through here, so that none of them is ever written out
## in one language. See the LOG_* block in `translations/en.po`.
##
## A thin wrapper over `tr()` on purpose: [EncounterContext] and [TalentScript] are
## RefCounted and have no `tr()`, so they carry the same `_tr` over
## `TranslationServer.translate`. One name to grep for, across all three.
func _tr(key: String) -> String:
	return tr(key)


## Asks the map to reveal one hidden thing ([member map_reveal]). False when there is
## no map or nothing was left to reveal.
func reveal_on_map() -> bool:
	return map_reveal.is_valid() and bool(map_reveal.call())


## A log line from a talent rather than from a turn. Prefixed so the two are told apart.
func note_talent(line: String) -> void:
	_note(_tr("LOG_LINE_TALENT") % line)


func _note(line: String) -> void:
	encounter_log.append(line)
	line_noted.emit(line)


## Builds an individual from a species slug.
static func make_individual(
	species_id: StringName, is_player: bool, forlorn: bool = false
) -> EncounterIndividual:
	var sp: SpeciesData = load("res://data/species/%s.tres" % species_id)
	if sp == null:
		push_error("[EncounterManager] unknown species: %s" % species_id)
		return null
	return EncounterIndividual.new(sp, is_player, forlorn)


# --- Agents ---


## Gives an individual its own agent, in place of [member default_agent].
func set_agent(individual: EncounterIndividual, agent: EncounterAgent) -> void:
	_agents[individual] = agent


func agent_for(individual: EncounterIndividual) -> EncounterAgent:
	return _agents.get(individual, default_agent)


# --- What the agents may choose from ---


## Encounter abilities still in the individual's repertoire, INCLUDING the ones it cannot
## afford: the doc wants unusable actions greyed out, not hidden.
## See [method usable_abilities] for the ones actually playable.
func encounter_abilities(individual: EncounterIndividual) -> Array:
	var out: Array = []
	for aid in individual.ability_ids:
		var a := resolve_ability(aid)
		if a != null and a.type == GameEnums.AbilityType.ENCOUNTER and not individual.is_spent(a):
			out.append(a)
	return out


## What the individual can play right now. Drives the auto policy, and tells the menu when a
## turn is lost for want of anything to do.
func usable_abilities(individual: EncounterIndividual) -> Array:
	return encounter_abilities(individual).filter(func(a): return can_play(individual, a))


## Playable right now: neither spent nor unaffordable, not forbidden (`action_rules.gd`), and the
## ability's own condition is met — see [method AbilityScript.is_usable].
func can_play(individual: EncounterIndividual, ability: AbilityData) -> bool:
	if not individual.can_use(ability):
		return false
	var energy := ability_energy(ability, individual)
	if not ActionRules.allows(individual, EncounterAction.Kind.ABILITY, ability, energy):
		return false
	return EffectCatalog.script_for(ability).is_usable(_make_context(individual, ability, []))


## The ability's energy when `user` plays it now. Random is the round's energy, drawn once for
## everyone. Variable is the user's current weakness ("This Ability's energy corresponds to its
## user's current weakness"); for a user with no weakness it is random, drawn for each individual on
## its own and again every round. Without a user, Variable reads as the round's energy.
func ability_energy(ability: AbilityData, user: EncounterIndividual = null) -> GameEnums.Energy:
	if ability.energy == GameEnums.Energy.RANDOM:
		return _round_energy
	if ability.energy == GameEnums.Energy.VARIABLE:
		if user == null:
			return _round_energy
		var own := _weakness_now(user)
		return own if own != GameEnums.Energy.NONE else _own_energy(user)
	return ability.energy


func _weakness_now(individual: EncounterIndividual) -> GameEnums.Energy:
	return individual.active_weakness(
		timeline.position_of(individual) if timeline else GameEnums.TurnPosition.MIDDLE
	)


## Whether the restrictions and bans on `individual` allow this action. Passing always is. Only
## the rules are asked: whether an ability can be paid for or its condition is met is
## [method can_play]'s business, and an ability played without them still runs (and says so).
func action_allowed(individual: EncounterIndividual, action: EncounterAction) -> bool:
	if action.kind == EncounterAction.Kind.ABILITY and action.ability != null:
		var energy := ability_energy(action.ability, individual)
		return ActionRules.allows(individual, EncounterAction.Kind.ABILITY, action.ability, energy)
	return ActionRules.allows(individual, action.kind)


## Whether some action of this kind is allowed to `individual` — what the menu greys by.
func kind_allowed(individual: EncounterIndividual, kind: EncounterAction.Kind) -> bool:
	return ActionRules.allows_kind(individual, kind)


## Whether the ability is aimed at opponents, guessed from its tags. Only the scaffold of an
## unimplemented ability relies on it ([constant AbilityScript.Targeting.TAGS]).
func is_offensive(ability: AbilityData) -> bool:
	return (
		ability.tags.has("damage")
		or ability.tags.has("ETH loss")
		or ability.tags.has("change weakness")
		or ability.tags.has("limit actions")
	)


## Whom the player may pick for the ability, as its script declares
## ([method AbilityScript.targeting]). Empty when there is nothing to pick: the ability finds its
## own targets, and the menu plays it at once.
##
## One rule, shared by [AutoAgent] and the player's menu, so the two cannot drift.
func candidate_targets(individual: EncounterIndividual, ability: AbilityData) -> Array:
	var allies := allies_of(individual).filter(
		func(f): return f != individual and not f.is_dissolved()
	)
	var foes := living_opponents(individual)
	var script := EffectCatalog.script_for(ability)
	var pool: Array = []
	match script.targeting():
		AbilityScript.Targeting.RIVAL:
			pool = foes
		AbilityScript.Targeting.TEAM:
			pool = [individual] + allies
		AbilityScript.Targeting.TEAMMATE:
			pool = allies
		AbilityScript.Targeting.OTHER:
			pool = allies + foes
		AbilityScript.Targeting.ANYONE:
			pool = [individual] + allies + foes
		AbilityScript.Targeting.TAGS:  # the scaffold of an ability not written yet
			pool = foes if is_offensive(ability) else [individual]
	var ctx := _make_context(individual, ability, [])
	return pool.filter(func(f): return script.can_target(ctx, f))


func opponents_of(individual: EncounterIndividual) -> Array:
	return rivals if individual.is_player else players


## Opponents still standing — the targets of Talk, Examine and Give Object.
func living_opponents(individual: EncounterIndividual) -> Array:
	return opponents_of(individual).filter(func(f): return not f.is_dissolved())


## The base actions offered to an individual, AFTER its talents have had their say.
##
## Starts at ABILITY, TALK, EXAMINE. A talent may remove one and add FLEE or STEAL —
## run_away_2, steal and slick_merchant all do, through
## [method TalentScript.modify_menu]. An action a talent removed is ABSENT rather than
## greyed: the talent replaces it, it does not forbid it.
func menu_kinds(individual: EncounterIndividual) -> Array:
	var kinds: Array = [
		EncounterAction.Kind.ABILITY, EncounterAction.Kind.TALK, EncounterAction.Kind.EXAMINE
	]
	for t in _talents:
		if t.owner == individual:
			t.modify_menu(self, kinds)
	return kinds


## Who this individual may Talk to: living rivals, plus its own teammate if a talent allows it
## (Serene Waves, where talking to the teammate heals them). Never itself.
func talk_targets(individual: EncounterIndividual) -> Array:
	var targets := living_opponents(individual)
	for t in _talents:
		if t.owner == individual and t.allows_ally_talk(self):
			for a in allies_of(individual):
				if a != individual and not a.is_dissolved() and not targets.has(a):
					targets.append(a)
			break
	return targets


func allies_of(individual: EncounterIndividual) -> Array:
	return players if individual.is_player else rivals


func resolve_ability(aid: StringName) -> AbilityData:
	var path := ABILITY_DIR + String(aid) + ".tres"
	return load(path) as AbilityData if ResourceLoader.exists(path) else null


# --- The loop ---


## Starts the loop WITHOUT waiting for it, for callers that react to [signal ended] rather
## than to a return value — the encounter UI, which has to hand control back to its scene.
##
## GDScript refuses to call a coroutine without `await`; the dynamic call below is the way
## around that, deliberately isolated here. Prefer `await run()` when you can wait.
func start(max_rounds: int = 30) -> void:
	run.call(max_rounds)


## Runs the encounter to its end. A coroutine: it suspends on turns driven by a [UiAgent],
## and never suspends at all when every agent is automatic.
func run(max_rounds: int = 30) -> StringName:
	Moods.begin(self)
	for t in _talents:
		t.on_encounter_start(self)
	for _r in max_rounds:
		_begin_round()
		for individual in timeline.order.duplicate():
			if individual.has_left():
				continue
			# Before the skip below: a dissolved individual's effects still have to run out.
			_start_turn_of(individual)
			if individual.is_dissolved():
				continue
			await _take_turn(individual)
			Moods.note_fallen(self)
			var res := _check_end()
			if res != &"":
				return _finish(res)
		# Poison runs on rounds, like it runs on map turns: after everyone has played.
		if Afflictions.tick(self):
			Moods.note_fallen(self)
			var poisoned_res := _check_end()
			if poisoned_res != &"":
				return _finish(poisoned_res)
		Recurring.end_round(self)
		timeline.apply_pending()
	return _finish(&"timeout")


func _finish(res: StringName) -> StringName:
	result = res
	# End-of-encounter talents run BEFORE `ended` is emitted — Restore heals the duo, and the
	# UI writes DEN/ETH back to GameSession on that signal, so it has to see the healed
	# state, not the state before.
	for t in _talents:
		t.on_encounter_end(self, res)
	ended.emit(res)
	# AFTER the signal, so listeners still see the full state.
	_release_individuals()
	return res


## Also released when the manager is freed, because an encounter can be torn down before
## [method _finish] ever runs: the game quit while the player is choosing, or a dev harness
## that screenshots the moment of choice. Doing it only in [method _finish] leaked every
## cycle of an unfinished encounter — including an individual hurt by its own ability, which
## is its own [member EncounterIndividual.last_damager].
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_release_individuals()


## Breaks the reference cycles between individuals (see
## [method EncounterIndividual.release_cross_references]). Safe to call more than once.
func _release_individuals() -> void:
	for participant in all_players + all_rivals:
		participant.release_cross_references()
	_pending_reactions.clear()
	_mourned.clear()
	_angered.clear()
	_requests.clear()


func _begin_round() -> void:
	# Exposed because the doc wants the current round shown permanently in the log,
	# whatever the player has scrolled to.
	round_number += 1
	history.begin_round(round_number)
	if round_number > 1:  # what the start of the encounter did counts as the first round's
		for r in all_rivals:
			r.forget_felt()
	# One random energy for the whole round, shared by every Random ability.
	_round_energy = _random_energy()
	_draw_own_energies()
	Recurring.begin_round(self)


## `individual`'s turn begins: whatever effects it anchored count down one turn — see
## [EncounterIndividual] on how long an effect lasts.
func _start_turn_of(individual: EncounterIndividual) -> void:
	for participant in all_players + all_rivals:
		participant.on_turn_start(individual)
	Recurring.run(self, individual)
	if not individual.is_dissolved():
		ActionRules.draw_lost(self, individual)


func _take_turn(individual: EncounterIndividual) -> void:
	# A forced Talk is played without asking the agent, whatever the rules on the individual
	# forbid: being made to Talk is the stronger effect (Giving the Floor restricts everyone to
	# Fluid abilities AND makes its target Talk).
	var action := ActionRules.forced_talk_action(self, individual)
	var forced := action != null
	if forced:
		# Being made to Talk outranks a reaction to an Examine too: the turn is spent on it.
		_pending_reactions.erase(individual)
		_note(_tr("LOG_TALK_FORCED") % individual.display_name())
	else:
		# A rival that a dialogue angered attacks now; one examined since its last turn may react.
		# Either takes the place of what it would choose.
		action = Dialogues.attack_action(self, individual)
		if action == null:
			action = BaseActions.reaction_action(self, individual)
	if not forced and action == null:
		# The agent may be synchronous or a coroutine; `await` covers both.
		@warning_ignore("redundant_await")
		action = await agent_for(individual).decide(individual, self)
	if action == null:
		_note(_tr("LOG_NO_ACTION") % individual.display_name())
		return
	if not forced and not action_allowed(individual, action):
		# Agents and the menu never offer a forbidden action; one submitted anyway costs the turn.
		_emit_turn(
			individual,
			EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual]),
			[_tr("LOG_ACTION_REFUSED") % _action_name(action)]
		)
		return
	if individual == _refusing and _teammate_refuses():
		_emit_turn(
			individual,
			EncounterAction.of_kind(EncounterAction.Kind.PASS, [individual]),
			[_tr("LOG_TEAMMATE_REFUSES")]
		)
		return
	if not forced:
		action = Afflictions.disarrayed(self, individual, action)
	var dissolved_before := rivals.filter(func(f): return f.is_dissolved())
	_action_damage = 0
	var weakness_then := individual.active_weakness(timeline.position_of(individual))
	turn_started.emit(individual)
	await _resolve_action(individual, action)
	history.record_turn(individual, action, _action_damage, weakness_then)
	_react_to_action(individual, action)
	if individual.is_player:
		_award_dissolutions(dissolved_before)


## An action's name for the log: its ability's, or the menu's for a base action.
func _action_name(action: EncounterAction) -> String:
	if action.kind == EncounterAction.Kind.ABILITY and action.ability != null:
		return _tr(action.ability.name_key())
	return _tr(ActionRules.kind_key(action.kind))


## Does the teammate refuse the action it just chose? The first one it is asked for, once armed
## so, always; every later one by chance. The draw is skipped for the forced refusal, so a given
## seed stays reproducible either way.
func _teammate_refuses() -> bool:
	if _refuse_next:
		_refuse_next = false
		return true
	return rng.randf() < BalanceData.current().psy_teammate_refusal_chance


## "Use Ability – upon dissolving rival": rivals dissolved by THIS player turn yield their
## IFP. One brought down by another rival — through reflection or redirection —
## yields nothing, which is why the caller guards on `individual.is_player`.
func _award_dissolutions(dissolved_before: Array) -> void:
	for r in rivals:
		if r.is_dissolved() and not dissolved_before.has(r):
			ifp_earned.emit(
				r.species_id(), GameEnums.IfpAction.DISSOLVE_RIVAL, _is_forlorn(r), true, 1.0
			)


func _resolve_action(individual: EncounterIndividual, action: EncounterAction) -> void:
	match action.kind:
		EncounterAction.Kind.ABILITY:
			_resolve_ability(individual, action)
		EncounterAction.Kind.MEDITATE:
			BaseActions.meditate(self, individual, action)
		EncounterAction.Kind.TALK:
			await BaseActions.talk(self, individual, action)
		EncounterAction.Kind.EXAMINE:
			BaseActions.examine(self, individual, action)
		EncounterAction.Kind.USE_OBJECT:
			Objects.resolve_use(self, individual, action)
		EncounterAction.Kind.STEAL:
			Objects.resolve_steal(self, individual, action)
		EncounterAction.Kind.FLEE:
			await Departures.flee(self, individual, action)
		EncounterAction.Kind.PASS:
			# The doc's "…" action: passes the turn WITHOUT giving up your place.
			_emit_turn(individual, action, [_tr("LOG_PASS")])
		_:
			_emit_turn(individual, action, [_tr("LOG_ACTION_UNRESOLVED") % action.label()])


## Whether this individual's Run Away is behind a QTE: one of its talents says so, and it is a
## player character (a rival does not play one).
func flee_needs_qte(individual: EncounterIndividual) -> bool:
	if not individual.is_player:
		return false
	for t in _talents:
		if t.owner == individual and t.flee_needs_qte(self):
			return true
	return false


## What running away costs this individual in ETH — 0 unless one of its talents charges for
## it. The menu greys Run Away out when it cannot be paid.
func flee_cost(individual: EncounterIndividual) -> int:
	var cost := 0
	for t in _talents:
		if t.owner == individual:
			cost = maxi(cost, t.flee_eth_cost(self))
	return cost


# --- Leaving before the end ---


## Takes an individual out of the encounter: out of its side, out of the turn order. It keeps
## its DEN and ETH, and [method rival_report] tells exploration how it left.
##
## Does not end the encounter by itself — the loop checks for that after every turn, which is
## where a departure happens.
func withdraw(individual: EncounterIndividual, reason: StringName) -> void:
	if individual == null or individual.has_left() or individual.is_dissolved():
		return
	if not (players.has(individual) or rivals.has(individual)):
		return
	individual.departure = reason
	players.erase(individual)
	rivals.erase(individual)
	timeline.remove(individual)
	# It will have no next turn, so what was waiting for one ends now.
	for participant in all_players + all_rivals:
		participant.expire_anchored_to(individual)
	if not individual.is_player and reason == FLED:
		Moods.lost(self, individual)
	departed.emit(individual, reason)


## The way out through dialogue: the individual leaves the encounter without being dissolved.
##
## What a satisfied rival does (`encounter_dialogues.gd`), and what the encounter UI's debug key
## makes them all do. It may take others of its species along.
func pacify(individual: EncounterIndividual) -> void:
	withdraw(individual, PACIFIED)
	if individual != null and individual.departure == PACIFIED:
		Dialogues.spread_peace(self, individual)


## How each rival came out of the encounter, in the order [method setup] received them. This
## is what exploration writes back onto the group on the map.
##
## `outcome` is &"dissolved", [constant FLED], [constant PACIFIED], or &"stayed" for a rival
## still in the encounter when it ended — after a defeat, a flight or a timeout. An agent
## called in meanwhile is left out: it belongs to no group on the map, and goes with the encounter.
func rival_report() -> Array:
	return Departures.report(self)


## The factor on the IFP of an Examine of `target` by `individual`: its info bonus points, plus
## `extra_points` an ability puts on this one Examine (Halo Effect), as
## [method ExamineYield.factor_for] values them, times what each of its talents makes of it
## (Reconnaissance Glide).
func examine_factor(
	individual: EncounterIndividual, target: EncounterIndividual, extra_points := 0
) -> float:
	var info := ExamineYield.factor_for(individual.examine_bonus_points + extra_points)
	for t in _talents:
		if t.owner == individual:
			info = t.modify_examine_info(self, target, info)
	return info


## Examine Weakness: "a little info" on `other`, announced as one info fragment's worth of IFP
## through [signal ifp_earned]. Only a player character gathers it, and only on a rival: a
## rival has no encyclopaedia, and a teammate's page is not one to fill by striking its
## weakness. Returns whether anything was announced.
func gather_weakness_info(gatherer: EncounterIndividual, other: EncounterIndividual) -> bool:
	if not gatherer.is_player or other == null or not all_rivals.has(other):
		return false
	ifp_earned.emit(
		other.species_id(), GameEnums.IfpAction.WEAKNESS_INFO, _is_forlorn(other), true, 1.0
	)
	return true


## Whether this individual is its species' Forlorn variant.
func _is_forlorn(individual: EncounterIndividual) -> bool:
	return individual != null and individual.is_forlorn


func _first_target(action: EncounterAction) -> EncounterIndividual:
	for t in action.targets:
		if t is EncounterIndividual and not t.is_dissolved():
			return t
	return null


func _emit_turn(individual: EncounterIndividual, action: EncounterAction, lines: Array) -> void:
	var packed := PackedStringArray(lines)
	for l in packed:
		encounter_log.append(_tr("LOG_LINE") % [individual.display_name(), l])
	turn_taken.emit(individual, action, packed)
	_flush_deflection_note(individual)


## Announces the disarray swap held for the turn that has just been logged, if any.
func _flush_deflection_note(individual: EncounterIndividual) -> void:
	if _deflection_note == "":
		return
	affliction_noted.emit(individual, _deflection_note)
	_deflection_note = ""


func _resolve_ability(individual: EncounterIndividual, action: EncounterAction) -> void:
	if action.ability == null:
		_emit_turn(individual, action, [_tr("LOG_ABILITY_NOT_FOUND")])
		return
	var ability := action.ability
	# Captured BEFORE the effect runs, since it may change weaknesses on its way through.
	var exposed := EncounterIndividual.exposed_weaknesses(timeline)
	# Paid BEFORE the effect, so that an ability which restores ETH cannot refund itself.
	# Agents only ever offer what is affordable; pay_eth clamps at 0 regardless.
	var free := individual.consume_free_ability()
	if not free:
		individual.pay_eth(ability.eth_cost())
	var ctx := _make_context(individual, ability, action.targets)
	ctx.chosen_object = action.object_id
	if free:
		ctx.note(_tr("LOG_ABILITY_FREE"))
	EffectCatalog.script_for(ability).execute(ctx)
	_action_damage = ctx.damage_dealt
	history.hold_reached(ctx.reached)
	BaseActions.carry_out_examines(self, individual, ctx)
	for object_id in ctx.destroyed_objects:
		object_consumed.emit(object_id)
	individual.mark_used(ability)
	# Reuse (jézal) can hand a single-use ability back.
	if ability.single_use:
		for t in _talents:
			if t.owner == individual and t.wants_reuse(self, individual, ability):
				individual.clear_used(ability)
				note_talent(
					_tr("LOG_TALENT_REUSE") % [individual.display_name(), tr(ability.name_key())]
				)
				break
	# Examine Weakness (gélmi): a weakness was struck, of a chosen target or of one the ability found.
	var hit: Array = action.targets + ctx.reached
	for target in EncounterIndividual.weakness_struck(ctx.energy(), hit, exposed):
		for t in _talents:
			t.on_weakness_touched(self, individual, target, ability)
	for l in ctx.log_lines:
		encounter_log.append(_tr("LOG_LINE_ABILITY") % [individual.display_name(), ability.id, l])
	turn_taken.emit(individual, action, ctx.log_lines)
	_flush_deflection_note(individual)
	_announce_reactions(ctx.reactions_noted)
	Moods.see_through(self, individual, action.targets + ctx.reached)
	# A player character's Use Ability may call the Coal Vetch, while a rival is still standing to
	# go on with: after the ability, so that the agent is no target of it.
	if (
		not living_opponents(individual).is_empty()
		and CoalVetch.may_appear_on_ability(self, individual)
	):
		_note(CoalVetch.appears(self, VETCH_ABILITY))
	# Departures happen at the END of the turn — Opening up Closing's "the user flees at the end
	# of the turn" — so that the rest of the effect still sees everyone.
	for leaver in ctx.departures:
		withdraw(leaver, FLED)


## The context an effect runs in, for `individual` using `ability` on `targets`.
func _make_context(
	individual: EncounterIndividual, ability: AbilityData, targets: Array
) -> EncounterContext:
	var ctx := EncounterContext.new()
	ctx.ability = ability
	ctx.user = individual
	ctx.targets = targets
	ctx.all_individuals = timeline.living()
	ctx.timeline = timeline
	ctx.rng = rng
	ctx.completed_species = completed_species
	ctx.resolved_energy = (
		ability_energy(ability, individual) if ability != null else _round_energy
	)
	ctx.history = history
	ctx.inventory_view = inventory_view
	ctx.page_percent = page_percent
	ctx.recorded_abilities = recorded_abilities
	return ctx


## `individual`'s action has been resolved: whoever is watching is told, whatever the action was.
## Damage is told on its own, as it is dealt — see [method EncounterContext.deal_damage].
func _react_to_action(individual: EncounterIndividual, action: EncounterAction) -> void:
	var ctx := _make_context(individual, null, action.targets)
	ctx.fire(EncounterEvent.acted(individual, action, _action_damage))
	_announce_reactions(ctx.reactions_noted)


func _announce_reactions(noted: Array) -> void:
	for entry in noted:
		var reactor: EncounterIndividual = entry[0]
		var ability: AbilityData = entry[1]
		var lines: PackedStringArray = entry[2]
		BaseActions.carry_out_examines(self, reactor, entry[3])
		for l in lines:
			encounter_log.append(_tr("LOG_LINE_ABILITY") % [reactor.display_name(), ability.id, l])
		reaction_noted.emit(reactor, ability, lines)


## The encounter is over once one side has nobody standing left IN it — dissolved, or gone.
##
## - &"victory": every rival was dissolved. The only outcome that feeds the FDE counter.
## - &"pacified": the rivals are all gone, and at least one was talked out of it.
## - &"rivals_fled": the rivals are all gone, at least one by running away, none pacified.
## - &"fled": the player characters are all gone, and at least one ran away.
## - &"defeat": the player characters were all dissolved.
##
## Rivals are looked at first, as they always were: a turn that empties both sides counts
## for the player.
func _check_end() -> StringName:
	if rivals.all(func(f): return f.is_dissolved()):
		if all_rivals.all(func(f): return f.is_dissolved()):
			return &"victory"
		if all_rivals.any(func(f): return f.departure == PACIFIED):
			return &"pacified"
		return &"rivals_fled"
	if players.all(func(f): return f.is_dissolved()):
		if all_players.any(func(f): return f.departure == FLED):
			return &"fled"
		return &"defeat"
	return &""


func _random_energy(dice: RandomNumberGenerator = rng) -> GameEnums.Energy:
	return GameEnums.ELEMENTS[dice.randi_range(0, GameEnums.ELEMENTS.size() - 1)]


## Drawn for everyone as the round begins, weakness or not: a weakness can be lost mid-round, and
## the menu reads the energy as often as it likes without moving any dice.
func _draw_own_energies() -> void:
	_own_energies.clear()
	for individual in all_players + all_rivals:
		_own_energies[individual] = _random_energy(_variable_rng)


## `individual`'s own random energy this round. One that came in mid-round (the Coal Vetch) has
## its energy drawn when first asked for.
func _own_energy(individual: EncounterIndividual) -> GameEnums.Energy:
	if not _own_energies.has(individual):
		_own_energies[individual] = _random_energy(_variable_rng)
	return _own_energies[individual]
