## What has happened in an encounter, round by round: who did what to whom, what hurt whom, who
## helped whom, and how often each ability was used.
##
## Kept by [EncounterManager], which records each turn as it resolves, and written to by
## [EncounterContext] for the two things it applies itself — damage and recoveries. Abilities
## read it through [member EncounterContext.history], never the manager.
##
## [b]"Turn" means the round.[/b] The doc's *tour* is both, and every unit here is the round: an
## individual acts once per round, so "its last turn" is its action in an earlier round, and
## "this turn or the previous one" is [constant RECENT_ROUNDS] rounds.
##
## It holds individuals, but none of them holds it, so no reference cycle forms; it dies with
## the manager that owns it.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

## "Recently", in rounds: the current one and the one before. The doc says "this turn or the
## previous one" for damage and just "recently" for aid; the aid follows the damage.
const RECENT_ROUNDS := 2

## What a recovery or a gift was made of.
enum AidKind { ETH, DEN, OBJECT }

## The round being played; 0 before the first.
var round_number := 0

var _turns: Array = []
var _hurts: Array = []
## ETH lost to an ability, as [Hurt]s: apart, since "damage" is DEN.
var _eth_losses: Array = []
## How many individuals each side began the encounter with: is_player -> count.
var _side_sizes: Dictionary = {}
var _aids: Array = []
## Whom the ability being resolved reached, and its energy, until its turn is recorded.
var _held_reached: Array = []
var _held_energy := GameEnums.Energy.NONE


## One individual's turn: what it did, to whom, how much damage that dealt, and the weakness it
## was exposing as the turn began.
class Turn:
	extends RefCounted
	var round_number := 0
	var actor: EncounterIndividual = null
	var kind := EncounterAction.Kind.PASS
	## The ability's id for [constant EncounterAction.Kind.ABILITY], otherwise &"".
	var ability_id := &""
	## The energy that ability had then: a Random or Variable one's changes.
	var energy := GameEnums.Energy.NONE
	var targets: Array = []
	## Everyone its ability acted on, aimed at or not: many abilities name no target.
	var reached: Array = []
	var damage_dealt := 0
	var weakness := GameEnums.Energy.NONE

	## The same kind of action, and the same ability if it was one. Passing is not an action: it
	## is the doc's "…", what an individual does when it does nothing.
	func same_action_as(other: Turn) -> bool:
		return (
			kind != EncounterAction.Kind.PASS
			and kind == other.kind
			and (ability_id == other.ability_id)
		)

	## Another kind of action, or an ability of another energy. Passing is no action.
	func differs_from(other: Turn) -> bool:
		return kind != EncounterAction.Kind.PASS and (kind != other.kind or energy != other.energy)


## DEN lost: `victim` was hurt by `actor` (null when nobody is to blame).
class Hurt:
	extends RefCounted
	var round_number := 0
	var victim: EncounterIndividual = null
	var actor: EncounterIndividual = null
	var amount := 0

	## Dealt by someone on the victim's own side, the victim itself excepted.
	func by_teammate() -> bool:
		return actor != null and actor != victim and actor.is_player == victim.is_player


## `helper` gave `recipient` ETH, DEN or an object.
class Aid:
	extends RefCounted
	var round_number := 0
	var helper: EncounterIndividual = null
	var recipient: EncounterIndividual = null
	var kind := AidKind.ETH
	var amount := 0


func _init(players: Array = [], rivals: Array = []) -> void:
	_side_sizes = {true: players.size(), false: rivals.size()}


# --- Recording ---


func begin_round(number: int) -> void:
	round_number = number


## Keeps whom the ability being resolved reached, and its energy, for the turn about to be recorded.
func hold_ability(reached: Array, energy: GameEnums.Energy) -> void:
	_held_reached = reached.duplicate()
	_held_energy = energy


## Records a resolved turn. An object handed to someone else is an aid as well.
func record_turn(
	actor: EncounterIndividual,
	action: EncounterAction,
	damage_dealt: int,
	weakness: GameEnums.Energy
) -> void:
	var t := Turn.new()
	t.round_number = round_number
	t.actor = actor
	t.kind = action.kind
	t.ability_id = action.ability.id if action.ability != null else &""
	t.targets = action.targets.duplicate()
	t.reached = _held_reached
	_held_reached = []
	t.energy = _held_energy
	_held_energy = GameEnums.Energy.NONE
	t.damage_dealt = damage_dealt
	t.weakness = weakness
	_turns.append(t)
	if action.kind == EncounterAction.Kind.USE_OBJECT and not action.targets.is_empty():
		record_aid(actor, action.targets[0], AidKind.OBJECT, 0)


func record_hurt(victim, actor, amount: int) -> void:
	_record_loss(_hurts, victim, actor, amount)


func record_eth_loss(victim, actor, amount: int) -> void:
	_record_loss(_eth_losses, victim, actor, amount)


func _record_loss(list: Array, victim, actor, amount: int) -> void:
	if not (victim is EncounterIndividual) or amount <= 0:
		return
	var h := Hurt.new()
	h.round_number = round_number
	h.victim = victim
	h.actor = actor if actor is EncounterIndividual else null
	h.amount = amount
	list.append(h)


## Only a recovery by someone else counts as help: an individual recovering by itself is not
## helping anybody. `amount` is what was actually gained (0 for an object).
func record_aid(helper, recipient, kind: AidKind, amount: int) -> void:
	if not (helper is EncounterIndividual) or not (recipient is EncounterIndividual):
		return
	if helper == recipient or (kind != AidKind.OBJECT and amount <= 0):
		return
	var a := Aid.new()
	a.round_number = round_number
	a.helper = helper
	a.recipient = recipient
	a.kind = kind
	a.amount = amount
	_aids.append(a)


# --- Turns and abilities ---


## How many turns everyone has finished playing.
func completed_rounds() -> int:
	return maxi(round_number - 1, 0)


## How many rivals `who` had when the encounter began, whoever has left or come in since.
func rivals_at_start(who: EncounterIndividual) -> int:
	return _side_sizes[not who.is_player]


## Whether `who` has taken any action so far. Passing is none.
func has_acted(who) -> bool:
	return _turns.any(func(t): return t.actor == who and t.kind != EncounterAction.Kind.PASS)


## The individual `who` Talked to in the round before this one, or null if it did something else.
func talked_to_last_round(who) -> EncounterIndividual:
	var t := previous_turn(who)
	if t == null or t.round_number != round_number - 1 or t.targets.is_empty():
		return null
	return t.targets[0] if t.kind == EncounterAction.Kind.TALK else null


## The round in which someone last used the ability on `target`, or 0.
func last_round_used_on(target, ability_id: StringName) -> int:
	for i in range(_turns.size() - 1, -1, -1):
		var t: Turn = _turns[i]
		if t.ability_id == ability_id and t.targets.has(target):
			return t.round_number
	return 0


## Whether `who` has used one same ability twice in the encounter so far: Self-Disclosure's
## condition.
func repeated_an_ability(who) -> bool:
	return _turns.any(
		func(t): return t.actor == who and t.ability_id != &"" and times_used(who, t.ability_id) > 1
	)


## How many times `who` used the ability, in the encounter so far.
func times_used(who, ability_id: StringName) -> int:
	var n := 0
	for t in _turns:
		if t.actor == who and t.kind == EncounterAction.Kind.ABILITY and t.ability_id == ability_id:
			n += 1
	return n


## How many abilities `who` used, whichever they were.
func abilities_used(who) -> int:
	var n := 0
	for t in _turns:
		if t.actor == who and t.kind == EncounterAction.Kind.ABILITY:
			n += 1
	return n


## The last `n` different abilities `who` used, most recent first.
func last_abilities(who, n: int) -> Array:
	var out: Array = []
	for i in range(_turns.size() - 1, -1, -1):
		var t: Turn = _turns[i]
		if t.actor == who and t.kind == EncounterAction.Kind.ABILITY and not out.has(t.ability_id):
			out.append(t.ability_id)
			if out.size() >= n:
				break
	return out


## `who`'s most recent use of the ability, or null.
func last_use(who, ability_id: StringName) -> Turn:
	for i in range(_turns.size() - 1, -1, -1):
		var t: Turn = _turns[i]
		if t.actor == who and t.kind == EncounterAction.Kind.ABILITY and t.ability_id == ability_id:
			return t
	return null


## `who`'s turn in the round being played, or null if it has not acted yet.
func turn_this_round(who) -> Turn:
	for i in range(_turns.size() - 1, -1, -1):
		var t: Turn = _turns[i]
		if t.round_number < round_number:
			return null
		if t.actor == who:
			return t
	return null


## Whether `who` has used an action on `other` this round: aimed at it, or an ability that reached
## it.
func acted_on_this_round(who, other) -> bool:
	var t := turn_this_round(who)
	return t != null and (t.targets.has(other) or t.reached.has(other))


## `who`'s latest turn from a round before this one, or null.
func previous_turn(who) -> Turn:
	for i in range(_turns.size() - 1, -1, -1):
		var t: Turn = _turns[i]
		if t.actor == who and t.round_number < round_number:
			return t
	return null


## Who among `others` was the last, this round or the one before, to act differently from `who`'s
## own last action: see [method Turn.differs_from]. Null when none did, or `who` never acted.
func last_to_differ(who, others: Array) -> EncounterIndividual:
	var own: Turn = null
	for t in _turns:
		if t.actor == who and t.kind != EncounterAction.Kind.PASS:
			own = t
	if own == null:
		return null
	for i in range(_turns.size() - 1, -1, -1):
		var t: Turn = _turns[i]
		if not _is_recent(t.round_number):
			return null
		if others.has(t.actor) and t.differs_from(own):
			return t.actor
	return null


## Whether `who` exposes, now, the weakness it exposed on its previous turn. Having none is not
## having a weakness, so it never counts.
func repeated_weakness(who, weakness_now: GameEnums.Energy) -> bool:
	var before := previous_turn(who)
	return (
		before != null and weakness_now != GameEnums.Energy.NONE and before.weakness == weakness_now
	)


## Whether `who` took the same action this round as on its previous turn. One that has not acted
## yet this round has no action to compare, and does not repeat.
func repeated_action(who) -> bool:
	var now := turn_this_round(who)
	var before := previous_turn(who)
	return now != null and before != null and now.same_action_as(before)


## Whether `who` has taken any kind of action twice in the encounter so far: Deflection's condition.
## Using an ability is one kind, whichever the ability; passing is no action. The turn being decided
## is not recorded yet.
func repeated_any_action(who) -> bool:
	var seen := {}
	for t in _turns:
		if t.actor != who or t.kind == EncounterAction.Kind.PASS:
			continue
		if seen.has(t.kind):
			return true
		seen[t.kind] = true
	return false


# --- Damage ---


## Whether `who` lost DEN this round or the one before.
func hurt_recently(who) -> bool:
	for h in _hurts:
		if h.victim == who and _is_recent(h.round_number):
			return true
	return false


## Whether `who` lost DEN to its own side in that time — a teammate's doing, not its own.
func hurt_recently_by_teammate(who) -> bool:
	for h in _hurts:
		if h.victim == who and _is_recent(h.round_number) and h.by_teammate():
			return true
	return false


## Whether `who` lost DEN or ETH to another individual in that time, on whichever side; to `culprit`
## in particular, if one is given.
func cost_recently(who, culprit = null) -> bool:
	for h in _hurts + _eth_losses:
		if h.victim != who or h.actor == null or h.actor == who or not _is_recent(h.round_number):
			continue
		if culprit == null or h.actor == culprit:
			return true
	return false


# --- Help ---


## Whether someone helped a member of the side — a player side when `players` — recently:
## recovering ETH or DEN thanks to another individual, or being given an object.
func side_helped_recently(players: bool) -> bool:
	for a in _aids:
		if a.recipient.is_player == players and _is_recent(a.round_number):
			return true
	return false


func _is_recent(round_of: int) -> bool:
	return round_of > round_number - RECENT_ROUNDS
