## One individual in an encounter, player or rival: its state and the rules that govern it.
##
## A RefCounted logic object — combat state is kept apart from anything visual, which is
## what lets the whole encounter run headless.
##
## Which weakness is EXPOSED follows the individual's position in the turn order, and an
## ability can override it for a while. Base DEN and ETH come from `data/balance.tres`; the doc
## gives no per-species stats yet.
##
## [b]How long an effect lasts.[/b] In French *tour* is both the round and an individual's turn, and
## the doc uses both (settled 2026-12-30):
## - "this turn", "the current turn", "before the turn ends" is the ROUND being played, over once
##   everyone has played: [constant THIS_TURN], or [constant THIS_TURN_AND_NEXT];
## - "until their next turn", always written out, is an individual's own. The effect is ANCHORED to
##   that individual and lasts a number of its turns: [constant UNTIL_NEXT_TURN] ends it as the
##   anchor's next turn begins, 2 carries it through one more.
##
## [constant FOR_ENCOUNTER] never ends it — though another effect may overwrite it. What only
## starts "next turn" waits in [member next_round].
extends RefCounted

## It has just lost DEN. For the screen, which shows it; the rules go through the encounter history.
signal hurt(individual)

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const Mood := preload("res://scripts/moods/mood.gd")

var species: SpeciesData
var is_player: bool
## Whether it is its species' Forlorn variant: the stronger one, which yields more IFP once the
## ordinary page is complete and alone has the species' Forlorn ability.
var is_forlorn := false
var max_den: int
var max_eth: int
var den: int
var eth: int

## A rival's mood, or null for a player character. A rival met on the map brings the very object its
## member holds there, so what the encounter does to it is done for the map too.
var mood: Mood = null
## The mood events already felt this round: each moves the mood once a round at most.
var _felt: Dictionary = {}

## Abilities this individual can draw on. Players add what they have unlocked; rivals mostly
## have their native ones.
var ability_ids: Array[StringName] = []

## Multiplier on the NEXT damage taken — mitigation, amplification, or 0 for immunity.
## Spent on the next hit.
var next_damage_factor := 1.0

## Whether it is the Coal Vetch's agent (see `encounter_coal_vetch.gd`). An ordinary rival of
## its variety, page and IFP included, which only talks less.
var is_coal_vetch_agent := false
## Whether that agent was called in after the encounter began, rather than met on the map.
var called_in := false
## The lingering afflictions (poison, disarray) carried in from the map, or null. Duck-typed: the
## encounter only calls `has_poison`, `tick_poison`, `has_disarray` and `consume_move`, and knows
## nothing of where it comes from. It is the SAME object as the one on the map — every member
## of a side afflicted together holds one — so what the encounter spends of it is spent for the
## map too, and the manager ticks it once for all its holders, see
## `encounter_afflictions.gd`.
var affliction = null

## The objects it carries (slugs, one entry per object). Only a rival is given any, when it is
## spawned; a player character's belongings are the session's inventory, which the encounter
## engine does not know. Examine reveals them ([member objects_known]), Steal takes one, a rival
## uses them when Misty Secret makes it likelier, and Altruism's user pays with one.
var carried_objects: Array[StringName] = []
## Whether an Examine has revealed [member carried_objects] to the players.
var objects_known := false
## When set, the next damage taken goes to this individual instead (the generic redirection).
## Timed like any other effect, and spent by the hit it redirects; see [method redirect_damage].
## Victimism and Unavailability redirect EVERY hit: [member redirect_pool].
var redirect_to: EncounterIndividual = null

## A timed effect lasts until its anchor's next turn begins. See the class description.
const UNTIL_NEXT_TURN := 1
## A timed effect that ends with the round being played, or with the one after. Negative: rounds,
## where a positive number is the anchor's own turns.
const THIS_TURN := -1
const THIS_TURN_AND_NEXT := -2
## A timed effect that never runs out on its own.
const FOR_ENCOUNTER := 0

# --- Timed state: each field set through a method below, which arms its timer ---
var immune_energies: Array = []  ## The energies it is immune to this turn
## Immune to EVERYTHING except this energy. NONE means the rule is off.
var immune_all_except := GameEnums.Energy.NONE
var fully_immune := false  ## Immune to ALL damage this turn
var den_locked := false  ## Cannot lose DEN
var den_frozen := false  ## Can neither lose nor gain DEN (Isotropy)
var eth_locked := false  ## Cannot lose ETH
## Per-energy damage multipliers for this turn (Warning, Glaciation).
var energy_damage_factor: Dictionary = {}
## Takes half of the damage and sends the attacker the other half (Reflux).
var reflect_to_attacker := false
var weakness_locked := false  ## Weakness cannot be changed (Isotropy)
## What it conceals, and from which side: "weakness:players", "den:rivals"... See [method conceal].
var concealed: Dictionary = {}
## The last RIVAL that cost this individual DEN or ETH (Cold Wave). What it lost to itself or to
## its own side does not count; who did what, and when, is in `encounter_history.gd`.
var last_damager: EncounterIndividual = null
## Bonus on damage this individual DEALS (Meditate). Added alongside the per-condition
## modifiers in [method EncounterContext._apply_modifiers].
var outgoing_damage_bonus := 0.0

## Abilities this individual is waiting to react with (id -> AbilityData): Victimism punishing a
## rival that Talks, Homeostasis paying out when it is hurt. Each lasts like any timed effect, and
## it is the encounter that asks them, see [method AbilityScript.react]. A resource per ability,
## never an individual, so no cycle forms.
var reactions: Dictionary = {}

## How much likelier this individual is to pick a base action when an AutoAgent plays it, as
## entries of [kind, bonus, focus instance id or 0, serial, ability id]. See
## [method add_action_weight].
## Never a reference to the focus itself, so that no cycle forms.
var action_weights: Array = []

## Why this individual left the encounter before its end — [constant EncounterManager.FLED]
## or [constant EncounterManager.PACIFIED] — or &"" while it is still in it. Set by
## [method EncounterManager.withdraw], and only there.
##
## Leaving is not being dissolved: the individual comes out with whatever DEN it has left,
## and in exploration it carries on with it.
var departure := &""

# --- What a few abilities do to the damage it takes: set and read by `damage_rules.gd` ---

## Who takes every hit aimed at it in its place, drawn anew each time.
enum Redirect { NOBODY, ANYONE, TEAMMATE }
var redirect_pool := Redirect.NOBODY
## Multiplier on all the damage it takes this turn (Dodge Blur sets it on everyone).
var turn_damage_factor := 1.0
## Energy -> multiplier on the next hit of one of these energies, which spends them all (Barrier).
## Like [member next_damage_factor], it waits for that hit however long it takes.
var next_energy_factors: Dictionary = {}
## Energy -> the chance that each of its hits is doubled (Commendation).
var doubling_chances: Dictionary = {}

# --- Deflection, Tactical Retreat, Self-Denial ---

## Multiplier on the damage it takes whose energy matches its own exposed weakness (Deflection
## sets it on everyone). 1.0 means nothing is amplified. Timed like any other effect.
var weakness_damage_factor := 1.0
## Energies whose damage it turns into ETH instead of taking it (Tactical Retreat).
var eth_from_energies: Array = []
## Effects that act at the start of each of its turns until something clears them (Self-Denial's
## drain): ability id -> [the AbilityData, instance id of whoever applied it, what the ability
## keeps]. An instance id and not the individual, so that no reference cycle can form. They are
## never timed: what ends one is [method AbilityScript.on_meditated], or the end of the encounter.
var recurring: Dictionary = {}

## What it used that only takes effect as the next round begins ("next turn", Business Card), one
## entry each: [the AbilityData, the instance ids of whom it is for, what the ability kept]. Ids for
## the same reason. See `OneOffs.at_next_turn` and [method AbilityScript.next_turn].
var next_round: Array = []

var _used_single: Dictionary = {}  ## ability id -> true, once its single use is spent
## Whether the weakness exposed is one an ability gave, rather than that of its position.
var weakness_overridden := false
var _weakness_energy := GameEnums.Energy.NONE  ## The weakness forced for now
## Timers of the timed state: key (see [method _expire]) -> [anchor instance id, turns left].
## An instance id rather than the anchor itself, so that no reference cycle can form; 0, which is no
## one's, for an effect that counts rounds.
var _timers: Dictionary = {}
var _weight_serial := 0  ## Names the timer of each action weight


func _init(p_species: SpeciesData, p_is_player: bool, p_forlorn: bool = false) -> void:
	species = p_species
	is_player = p_is_player
	is_forlorn = p_forlorn and not p_is_player
	var balance := BalanceData.current()
	max_den = balance.base_den
	max_eth = balance.base_eth
	if is_forlorn:
		max_den = roundi(max_den * balance.forlorn_den_factor)
		max_eth = roundi(max_eth * balance.forlorn_eth_factor)
	den = max_den
	eth = max_eth
	if not is_player:
		mood = Mood.starting(species)
	if species:
		_populate_abilities()


## Native abilities, plus whatever the encyclopaedia unlocked.
## Filtering to ENCOUNTER type happens later, when the manager offers a choice.
##
## A player character only has the abilities the player has revealed in the encyclopaedia (see
## [method GameSession.usable_abilities]); a rival has all of its species', the Forlorn ability
## included: an ordinary rival "rarely" uses it (design doc, "Rivals"; see `rival_tactics.gd`).
func _populate_abilities() -> void:
	if is_player:
		ability_ids.append_array(GameSession.usable_abilities(species.id))
		return
	var seen := {}
	for list in [
		species.origin_abilities,
		species.also_used_abilities,
		species.encyclopaedia_abilities,
		[species.forlorn_ability],
	]:
		for aid in list:
			if aid == &"":
				continue
			if not seen.has(aid):
				seen[aid] = true
				ability_ids.append(aid)


## The number that tells it from others of its variety in this encounter, or "". Set by the
## manager, see [method EncounterManager.setup].
var name_tag := ""


func species_id() -> StringName:
	return species.id if species else &""


func display_name() -> String:
	var text := String(TranslationServer.translate(species.name_key())) if species else "?"
	return text if name_tag == "" else "%s %s" % [text, name_tag]


func is_dissolved() -> bool:
	return den <= 0


## Whether it left the encounter before the end, fleeing or pacified.
func has_left() -> bool:
	return departure != &""


## The weakness currently exposed: the one for this position, unless overridden.
func active_weakness(position: GameEnums.TurnPosition) -> GameEnums.Energy:
	if weakness_overridden:
		return _weakness_energy
	return species.weakness_for(position) if species else GameEnums.Energy.NONE


## Forces the exposed weakness, anchored to `anchor` (itself when null) for `turns` of the
## anchor's turns. Refused while the weakness is locked (Isotropy), unless `through_lock` (Social
## Capital), which leaves the lock on. NONE means "no weakness at all". True if it took.
func override_weakness(
	energy: GameEnums.Energy,
	anchor: EncounterIndividual = null,
	turns := UNTIL_NEXT_TURN,
	through_lock := false
) -> bool:
	if weakness_locked and not through_lock:
		return false
	weakness_overridden = true
	_weakness_energy = energy
	_arm("weakness", anchor, turns)
	return true


## Drops the override, back to the weakness the position implies.
func reset_weakness() -> void:
	if not weakness_locked:
		_expire("weakness")


func lock_weakness(anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN) -> void:
	weakness_locked = true
	_arm("weakness_locked", anchor, turns)


## Conceals its "weakness" or its "den" from one side: the players', or the rivals'. That side may
## be its own (Gaslighting). What sees through it is `encounter_sight.gd`'s business.
func conceal(
	what: String, from_players: bool, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	var key := "%s:%s" % [what, "players" if from_players else "rivals"]
	concealed[key] = true
	_arm("concealed:" + key, anchor, turns)


func add_immunity(
	energy: GameEnums.Energy, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	if not immune_energies.has(energy):
		immune_energies.append(energy)
	_arm("immune:%d" % energy, anchor, turns)


func set_immune_all_except(
	energy: GameEnums.Energy, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	immune_all_except = energy
	_arm("immune_all_except", anchor, turns)


func set_fully_immune(anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN) -> void:
	fully_immune = true
	_arm("fully_immune", anchor, turns)


func lock_den(anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN) -> void:
	den_locked = true
	_arm("den_locked", anchor, turns)


## DEN can go neither down nor up (Isotropy).
func freeze_den(anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN) -> void:
	den_frozen = true
	_arm("den_frozen", anchor, turns)


func lock_eth(anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN) -> void:
	eth_locked = true
	_arm("eth_locked", anchor, turns)


## Multiplies what one energy does to it. Factors from several effects multiply together.
func scale_energy_damage(
	energy: GameEnums.Energy,
	factor: float,
	anchor: EncounterIndividual = null,
	turns := UNTIL_NEXT_TURN
) -> void:
	energy_damage_factor[energy] = energy_damage_factor.get(energy, 1.0) * factor
	_arm("factor:%d" % energy, anchor, turns)


func set_reflect(anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN) -> void:
	reflect_to_attacker = true
	_arm("reflect", anchor, turns)


## Sends the next damage it takes to `to` instead. The first hit spends it; if none comes, it
## runs out like any timed effect.
func redirect_damage(
	to: EncounterIndividual, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	redirect_to = to
	_arm("redirect", anchor, turns)


## Who takes a hit aimed at it, spending the redirection if there is one. A redirection to an
## individual that is no longer in a state to take it falls back on this one.
func take_redirection() -> EncounterIndividual:
	var to := redirect_to
	if to == null:
		return self
	_expire("redirect")
	return self if to.has_left() or to.is_dissolved() else to


## Immune to this energy for the turn.
func is_immune_to(energy: GameEnums.Energy) -> bool:
	if fully_immune:
		return true
	if energy in immune_energies:
		return true
	if immune_all_except != GameEnums.Energy.NONE and energy != immune_all_except:
		return true
	return false


## A damage bonus for its NEXT turn (Meditate: "damage +Y % until next turn").
##
## Two turns of its own, because Meditate spends the current one: the bonus has to be there
## when it next acts, and gone the turn after.
func grant_next_turn_damage_bonus(bonus: float) -> void:
	outgoing_damage_bonus = bonus
	_arm("outgoing_bonus", self, 2)


# --- Next-turn modifiers ---
#
# An effect that changes what the individual's own NEXT action does: the ability that costs
# nothing, the Talk that yields as much as an Examine, damage a tier higher, a Talk that yields
# less. Timed like the others. The first two are also SPENT by the action they change, and
# expire unspent when their window closes; the encounter reads them, see the "Next-turn
# modifiers" block of [EncounterManager].

## Its next ability costs no ETH (Self-Forgiveness). Spent by [method consume_free_ability].
var free_next_ability := false
## Its next Talk yields as much IFP as an Examine would (Active Listening). Spent by
## [method consume_talk_as_examine].
var talk_as_examine := false
## How many damage tiers up what it DEALS goes (Priming). Applied by
## [method EncounterContext.deal_damage].
var damage_tier_steps := 0
## Multiplier on the IFP its Talk yields (Bystander Effect). 1.0 means no change.
var talk_info_factor := 1.0
## The same for the rest of the encounter, except on a Talk made with Active Listening: Hardening's
## penalty. Set rather than multiplied, so that using it again adds nothing.
var talk_penalty_factor := 1.0
## How many steps stronger its next Meditate is (Catatonia): more ETH, a larger damage bonus.
## Spent by [method consume_meditate_boost].
var meditate_boost_steps := 0
## Info bonus on the Examines it makes while the bonus lasts (Priming, Catatonia, Bystander
## Effect...): each point raises the IFP of an Examine by `examine_bonus_step`. Not spent by an
## Examine, since the window is one turn of its own at most. Read by
## [method EncounterManager.examine_factor].
var examine_bonus_points := 0
## The sources of [member examine_bonus_points], each with its own timer: serial -> points. Two
## abilities that grant a bonus each run out on their own schedule.
var _examine_bonuses: Dictionary = {}
var _examine_bonus_serial := 0


## Makes the NEXT ability free. Two turns of its own, like [method grant_next_turn_damage_bonus]:
## the current turn is spent, the modifier is there for the next, and gone the one after.
func grant_free_next_ability() -> void:
	free_next_ability = true
	_arm("next_turn:free_ability", self, 2)


## Spends the free ability. True if one was pending.
func consume_free_ability() -> bool:
	if not free_next_ability:
		return false
	_expire("next_turn:free_ability")
	return true


## Makes the NEXT Talk count as an Examine for IFP. Two turns of its own, as above.
func grant_talk_as_examine() -> void:
	talk_as_examine = true
	_arm("next_turn:talk_as_examine", self, 2)


## Spends the Talk bonus. True if one was pending.
func consume_talk_as_examine() -> bool:
	if not talk_as_examine:
		return false
	_expire("next_turn:talk_as_examine")
	return true


## Makes the NEXT Meditate `steps` steps stronger. Two turns of its own, as above: gone the turn
## after if it never Meditated.
func grant_meditate_boost(steps: int) -> void:
	meditate_boost_steps = steps
	_arm("next_turn:meditate_boost", self, 2)


## Spends the boost and says how many steps it was; 0 if none was pending.
func consume_meditate_boost() -> int:
	var steps := meditate_boost_steps
	if steps > 0:
		_expire("next_turn:meditate_boost")
	return steps


## Adds `points` of info bonus to its Examines until `anchor`'s next turn, or for `turns` of it.
## Points from several sources add up, and each source runs out on its own timer.
func grant_examine_bonus_points(
	points: int, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	_examine_bonus_serial += 1
	_examine_bonuses[_examine_bonus_serial] = points
	examine_bonus_points += points
	_arm("next_turn:examine_bonus:%d" % _examine_bonus_serial, anchor, turns)


## Damage dealt goes `steps` tiers up until `anchor`'s next turn.
func step_up_damage_tier(
	steps: int, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	damage_tier_steps += steps
	_arm("next_turn:damage_tier", anchor, turns)


## Multiplies the IFP its Talk yields until `anchor`'s next turn. Factors multiply together.
func scale_talk_info(
	factor: float, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	talk_info_factor *= factor
	_arm("next_turn:talk_info", anchor, turns)


func _expire_next_turn(key: String) -> void:
	match key.get_slice(":", 1):
		"free_ability":
			free_next_ability = false
		"talk_as_examine":
			talk_as_examine = false
		"damage_tier":
			damage_tier_steps = 0
		"talk_info":
			talk_info_factor = 1.0
		"meditate_boost":
			meditate_boost_steps = 0
		"examine_bonus":
			_examine_bonuses.erase(int(key.get_slice(":", 2)))
			examine_bonus_points = 0
			for points in _examine_bonuses.values():
				examine_bonus_points += points


## Starts watching with `ability`: whatever it reacts to, until `anchor`'s next turn begins or for
## as long as `turns` says.
func watch(
	ability: AbilityData, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	reactions[ability.id] = ability
	_arm("reaction:%s" % ability.id, anchor, turns)


## Stops watching with `ability` at once, before its window would have run out.
func unwatch(ability: AbilityData) -> void:
	reactions.erase(ability.id)
	_timers.erase("reaction:%s" % ability.id)


# --- What it may do: restrictions, bans, lost actions, a forced Talk ---
#
# The state only. What reads and changes it is `action_rules.gd`, kept apart for size: the rules
# are timed with the other effects, under "rule:<key>" timers.

## The rules narrowing what it may do: "rule:<key>" -> ActionRules.Rule.
var action_rules: Dictionary = {}
## Actions it will lose on its next turn, drawn as that turn begins.
var pending_lost_actions := 0
## Whether its next action is a Talk, and the instance id of whom to (0: anyone). An id rather
## than the individual, so that no reference cycle forms.
var forced_talk := false
var forced_talk_to := 0
## Names the rules that are not given a key of their own.
var rule_serial := 0

# --- Action weights: rivals Talking, Meditating or using objects "more often" ---


## Makes this individual likelier to pick `kind` (TALK, MEDITATE or USE_OBJECT) by `bonus`, a
## probability added on top of what it already has, until `anchor`'s next turn begins (or for the
## whole encounter with [constant FOR_ENCOUNTER]). With a `focus`, the Talk it picks is aimed at
## that individual when it can be (Business Card: "Talk to it more often"). Bonuses add up;
## `source` is the ability it comes from, for those that do not add up with themselves.
func add_action_weight(
	kind: int,
	bonus: float,
	anchor: EncounterIndividual = null,
	turns := UNTIL_NEXT_TURN,
	focus: EncounterIndividual = null,
	source := &""
) -> void:
	_weight_serial += 1
	var focus_id := focus.get_instance_id() if focus != null else 0
	action_weights.append([kind, bonus, focus_id, _weight_serial, source])
	_arm("weight:%d" % _weight_serial, anchor, turns)


## The probability currently added to `kind`, all its weights together.
func action_bonus(kind: int) -> float:
	var total := 0.0
	for w in action_weights:
		if w[0] == kind:
			total += w[1]
	return total


## Whom a Talk should be aimed at, if some weight asks for someone in particular among
## `candidates`; null otherwise.
func weight_focus(kind: int, candidates: Array):
	for w in action_weights:
		if w[0] == kind and w[2] != 0:
			for c in candidates:
				if c.get_instance_id() == w[2]:
					return c
	return null


func _expire_action_weight(serial: int) -> void:
	for i in range(action_weights.size()):
		if action_weights[i][3] == serial:
			action_weights.remove_at(i)
			return


## A turn begins — `individual`'s. Everything anchored to it counts down one turn, and what
## runs out expires. The manager calls this on EVERY individual at the start of each turn,
## including the turns a dissolved individual skips, so that its effects still run out.
func on_turn_start(individual: EncounterIndividual) -> void:
	_count_down(individual.get_instance_id())


## Counts down one turn of the individual with this instance id; 0 is a round, over once everyone
## has played (`encounter_recurring.gd`).
func _count_down(id: int) -> void:
	for key in _timers.keys():
		var timer: Array = _timers[key]
		if timer[0] != id:
			continue
		timer[1] -= 1
		if timer[1] <= 0:
			_expire(key)


## Ends at once every effect anchored to `individual` — which left the encounter, and so will
## never have the next turn they were waiting for.
func expire_anchored_to(individual: EncounterIndividual) -> void:
	var id := individual.get_instance_id()
	for key in _timers.keys():
		if _timers[key][0] == id:
			_expire(key)


## Multiplies the damage matching its exposed weakness. Set rather than multiplied: using
## Deflection twice still doubles, it does not quadruple.
func amplify_weakness_damage(
	factor: float, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	weakness_damage_factor = factor
	_arm("weakness_damage_factor", anchor, turns)


## Turns this energy's damage into ETH instead of DEN (Tactical Retreat).
func convert_damage_to_eth(
	energy: GameEnums.Energy, anchor: EncounterIndividual = null, turns := UNTIL_NEXT_TURN
) -> void:
	if not eth_from_energies.has(energy):
		eth_from_energies.append(energy)
	_arm("eth_from:%d" % energy, anchor, turns)


func converts_to_eth(energy: GameEnums.Energy) -> bool:
	return eth_from_energies.has(energy)


## Starts a recurring effect, applied by `source`, with what the ability needs to keep about it.
## One per ability: using it again refreshes it.
func add_recurring(ability: AbilityData, source: EncounterIndividual, kept := {}) -> void:
	recurring[ability.id] = [ability, source.get_instance_id() if source != null else 0, kept]


## Puts back a field of the block above whose timer ran out. True if `key` was one of theirs.
func _expire_extra(key: String) -> bool:
	if key.begins_with("rule:"):
		action_rules.erase(key)
		return true
	if key.begins_with("eth_from:"):
		eth_from_energies.erase(int(key.get_slice(":", 1)))
		return true
	if key.begins_with("concealed:"):
		concealed.erase(key.trim_prefix("concealed:"))
		return true
	if key.begins_with("doubling:"):
		doubling_chances.erase(int(key.get_slice(":", 1)))
		return true
	match key:
		"weakness_damage_factor":
			weakness_damage_factor = 1.0
		"turn_damage_factor":
			turn_damage_factor = 1.0
		"redirect_pool":
			redirect_pool = Redirect.NOBODY
		_:
			return false
	return true


func _arm(key: String, anchor: EncounterIndividual, turns: int) -> void:
	if turns == FOR_ENCOUNTER:
		_timers.erase(key)
		return
	if turns < 0:
		_timers[key] = [0, -turns]
		return
	var who := anchor if anchor != null else self
	_timers[key] = [who.get_instance_id(), turns]


## Puts one timed field back to rest. Direct assignment on purpose: a timer that runs out
## ends the weakness override even while a lock is on, since the two run out together.
func _expire(key: String) -> void:
	_timers.erase(key)
	if _expire_extra(key):
		return
	if key.begins_with("immune:"):
		immune_energies.erase(int(key.get_slice(":", 1)))
		return
	if key.begins_with("factor:"):
		energy_damage_factor.erase(int(key.get_slice(":", 1)))
		return
	if key.begins_with("weight:"):
		_expire_action_weight(int(key.get_slice(":", 1)))
		return
	if key.begins_with("reaction:"):
		reactions.erase(StringName(key.get_slice(":", 1)))
		return
	if key.begins_with("next_turn:"):
		_expire_next_turn(key)
		return
	match key:
		"weakness":
			weakness_overridden = false
		"weakness_locked":
			weakness_locked = false
		"immune_all_except":
			immune_all_except = GameEnums.Energy.NONE
		"fully_immune":
			fully_immune = false
		"den_locked":
			den_locked = false
		"den_frozen":
			den_frozen = false
		"eth_locked":
			eth_locked = false
		"reflect":
			reflect_to_attacker = false
		"redirect":
			redirect_to = null
		"outgoing_bonus":
			outgoing_damage_bonus = 0.0


func apply_damage(amount: int) -> void:
	if den_locked or den_frozen:
		return
	var before := den
	den = maxi(den - amount, 0)
	if den < before:
		hurt.emit(self)
		_feel_damage()


# --- Mood ---


## Something happened that moves this individual's mood: `event` is a key of
## [member BalanceData.mood_events]. Once per round for each event; nothing for a player character,
## which has no mood, or for one that is no longer there to feel it.
func feel(event: StringName) -> void:
	if mood == null or _felt.has(event) or is_dissolved() or has_left():
		return
	_felt[event] = true
	mood.shift(BalanceData.current().mood_events.get(event, Vector2i.ZERO))


## A round begins: every event may be felt again.
func forget_felt() -> void:
	_felt.clear()


func _feel_damage() -> void:
	if mood == null:
		return
	feel(&"takes_damage")
	if not mood.under_half and den * 2 < max_den:
		mood.under_half = true
		feel(&"under_half")
	if not mood.under_quarter and den * 4 < max_den:
		mood.under_quarter = true
		feel(&"under_quarter")


## ETH lost to someone else's ability. Blocked by [member eth_locked].
func drain_eth(amount: int) -> void:
	if eth_locked:
		return
	eth = maxi(eth - amount, 0)


## Paying for one's own ability, which is voluntary — so it deliberately ignores
## [member eth_locked]. That lock exists to protect against enemy drain, not to make
## abilities free.
func pay_eth(amount: int) -> void:
	eth = maxi(eth - amount, 0)


func recover_den(amount: int) -> void:
	if den_frozen:
		return
	den = mini(den + amount, max_den)


func recover_eth(amount: int) -> void:
	eth = mini(eth + amount, max_eth)


## Seeds current DEN/ETH from persistent state.
##
## The integration point with [GameSession]: called for PLAYER individuals so that damage
## taken in earlier encounters is not forgotten between them.
func load_persistent_state(p_den: int, p_eth: int) -> void:
	den = clampi(p_den, 0, max_den)
	eth = clampi(p_eth, 0, max_eth)


## Whether a single-use ability has already been spent this encounter.
func is_spent(ability: AbilityData) -> bool:
	return ability.single_use and _used_single.has(ability.id)


func can_afford(ability: AbilityData) -> bool:
	return free_next_ability or eth >= ability.eth_cost()


## Playable right now: neither spent nor unaffordable.
func can_use(ability: AbilityData) -> bool:
	return not is_spent(ability) and can_afford(ability)


func mark_used(ability: AbilityData) -> void:
	if ability.single_use:
		_used_single[ability.id] = true


## Un-spends a single-use ability, making it available again this encounter. Used by the
## Reuse talent (jézal).
func clear_used(ability: AbilityData) -> void:
	_used_single.erase(ability.id)


## Tells apart individuals of one variety among `everyone`: each gets a number after its name, in
## the order given. A variety present once keeps its bare name.
static func tag_namesakes(everyone: Array) -> void:
	var by_species := {}
	for f in everyone:
		if not by_species.has(f.species_id()):
			by_species[f.species_id()] = []
		by_species[f.species_id()].append(f)
	for group in by_species.values():
		for n in group.size():
			group[n].name_tag = str(n + 1) if group.size() > 1 else ""


## The weakness everyone still standing in `timeline` exposes now, by individual.
static func exposed_weaknesses(timeline) -> Dictionary:
	var out := {}
	for individual in timeline.living():
		out[individual] = individual.active_weakness(timeline.position_of(individual))
	return out


## Those of `targets` whose weakness, as [method exposed_weaknesses] gave it, is `energy`; each of
## them once, however often it was hit.
static func weakness_struck(energy: GameEnums.Energy, targets: Array, exposed: Dictionary) -> Array:
	var out: Array = []
	if energy == GameEnums.Energy.NONE:
		return out
	for target in targets:
		if exposed.get(target) == energy and not out.has(target):
			out.append(target)
	return out


## Breaks the references to OTHER individuals ([member last_damager], [member redirect_to]).
## Call it once the encounter is over.
##
## Necessary, not merely tidy: two individuals that have hit each other point at each other,
## which is a RefCounted CYCLE, and Godot does not collect cycles. The individuals of a
## finished encounter would stay in memory — along with their [SpeciesData] — until the
## game closed. Both fields are transient combat state that is never displayed, so
## clearing them afterwards costs nothing.
func release_cross_references() -> void:
	last_damager = null
	redirect_to = null
