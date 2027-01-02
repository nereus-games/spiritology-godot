## The ground floor of [EncounterContext]: what an effect is given — the individuals, the turn
## order, what the effect has done so far — and the questions it may ask of them: who is on which
## side, how much a damage tier is worth, which weakness an individual exposes.
##
## [EncounterContext] is the class effects use; the split only keeps each file to one concern.
## No `class_name` (the CLI class-cache trap): extended by path.
extends RefCounted

const _EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const _EncounterTimeline := preload("res://scripts/encounter/encounter_timeline.gd")

const EncounterEvent := preload("res://scripts/encounter/encounter_event.gd")
const EncounterHistory := preload("res://scripts/encounter/encounter_history.gd")
const EncounterSight := preload("res://scripts/encounter/encounter_sight.gd")

## The amount [method recover_actions] is given for "all their actions".
const ALL_ACTIONS := 99


## Damage added per condition met — weakness struck, shared Spiricosm, completed page,
## same species. Conditions add up before being applied. Tuned in `data/balance.tres`.
static func _modifier_per_condition() -> float:
	return BalanceData.current().modifier_per_condition


var ability: AbilityData
var user  ## The EncounterIndividual using the ability
var targets: Array = []  ## The EncounterIndividuals it is aimed at
## Everyone the effect acted on, aimed at or not: an ability that picks its own targets has no
## [member targets]. May hold the same one several times.
var reached: Array = []
var all_individuals: Array = []  ## Everyone, for the encounter-wide effects (Tumult)
var timeline: _EncounterTimeline
var rng: RandomNumberGenerator

## The ability's energy for this turn, with Random and Variable already resolved.
var resolved_energy := GameEnums.Energy.NONE
## Species whose encyclopaedia page is complete — one of the damage conditions.
var completed_species: Dictionary = {}
## The percentage of a species' encyclopaedia page, by its id; see
## [member EncounterManager.page_percent]. Empty Callable when the encounter was given none.
var page_percent: Callable = Callable()
## Forced energy, for abilities that take on the user's own weakness. NONE means off.
var energy_override := GameEnums.Energy.NONE

## How many abilities the players' encyclopaedia has revealed (Tiresome Listing); see
## [member EncounterManager.recorded_abilities]. Empty Callable when the encounter was given none.
var recorded_abilities: Callable = Callable()

## Whether the damage dealt escapes Dodge Blur's halving, which spares the ability's own: it is
## "all OTHER damages" that are halved.
var spares_turn_factor := false

## Individuals the effect made flee. The manager takes them out of the encounter once the
## turn is over; the context only collects them, since it cannot reach the manager.
var departures: Array = []

## What the players own (slug -> count), if the encounter was given a way to tell; see
## [member EncounterManager.inventory_view]. Empty Callable otherwise.
var inventory_view: Callable = Callable()

## The object a player character picked for an ability that destroys one, &"" when none was
## picked: see [method AbilityScript.picks_object].
var chosen_object := &""

## What the user chose among the ability's options, null when it chose nothing; read through
## `ability_choices.gd`.
var choice = null
## What "randomly preselected" options are drawn from: one value for each ability, user and round.
var choice_seed := 0

## Objects of the players' inventory this effect destroyed. Like [member departures], only
## collected: the manager announces them once the effect is over, and the UI removes them.
var destroyed_objects: Array[StringName] = []

## What this effect did, in readable lines. Reaches the player through the encounter log.
var log_lines: PackedStringArray = PackedStringArray()

## The damage this effect dealt, after every modifier and whoever took it. Redirected damage
## counts, the damage a reflection sends back does not. Read by the abilities that react to an
## action having dealt none.
var damage_dealt := 0

## Whether this context belongs to a REACTION rather than to a turn. A reaction's damage does not
## set off other reactions, which keeps one from chaining into another without end.
var in_reaction := false

## The Examines this effect makes of other individuals, one entry each: [the target, the info
## bonus points]. The manager carries them out once the effect is over (see `examine_yield.gd`).
var examines: Array = []

## What the reactions that fired while this effect ran said, one entry each: [the individual
## reacting, its ability, the lines, the reaction's context]. The manager announces them, and
## carries out the Examines they made, once the turn's own lines are out.
var reactions_noted: Array = []

## What has happened in the encounter so far — the manager's own, shared by every context of it.
## Abilities query it directly (`ctx.history.times_used(...)`): this class has no room left for a
## method per question. A context built by hand, as the checks do, has an empty one.
var history := EncounterHistory.new()
## What each side sees of the encounter, the manager's own too: "whose weakness they can't see".
var sight := EncounterSight.new()


func note(line: String) -> void:
	log_lines.append(line)


# --- Targeting ---


## The user's own side, still standing, itself included.
func team() -> Array:
	return all_individuals.filter(
		func(f): return f.is_player == _user_is_player() and not f.is_dissolved()
	)


## The user's side, itself excluded.
func allies() -> Array:
	return team().filter(func(f): return f != user)


## Opponents still standing.
func opponents() -> Array:
	return all_individuals.filter(
		func(f): return f.is_player != _user_is_player() and not f.is_dissolved()
	)


## Whether `who` stands on the other side from the user.
func is_opponent(who) -> bool:
	return who is _EncounterIndividual and who.is_player != _user_is_player()


## Whether `who` is on the user's side, the user excepted.
func is_ally(who) -> bool:
	return who is _EncounterIndividual and who != user and who.is_player == _user_is_player()


## Everyone else still standing, on either side.
func others() -> Array:
	return all_individuals.filter(func(f): return f != user and not f.is_dissolved())


func random_of(arr: Array):
	return (
		arr[rng.randi_range(0, arr.size() - 1)]
		if rng and not arr.is_empty()
		else (arr[0] if not arr.is_empty() else null)
	)


func random_opponent():
	return random_of(opponents())


## The target the manager designated, or a random opponent if it named none.
func primary():
	return targets[0] if not targets.is_empty() else random_opponent()


## The first designated target still standing, or `fallback` when there is none — an automatic
## agent that named nobody, or an ability forced without a choice.
func chosen_or(fallback):
	for t in targets:
		if t is _EncounterIndividual and not t.is_dissolved():
			return t
	return fallback


## n opponents drawn at random, optionally without repeats.
func random_opponents(n: int, allow_repeat := true) -> Array:
	var pool := opponents()
	var out: Array = []
	for _i in n:
		if pool.is_empty():
			break
		var pick = random_of(pool)
		out.append(pick)
		if not allow_repeat:
			pool.erase(pick)
	return out


## The opponent standing first, or last, in the turn order.
func first_opponent_in_order():
	for participant in _living_order():
		if participant.is_player != _user_is_player():
			return participant
	return null


func last_opponent_in_order():
	var found = null
	for participant in _living_order():
		if participant.is_player != _user_is_player():
			found = participant
	return found


func _living_order() -> Array:
	return timeline.living() if timeline else all_individuals


func _user_is_player() -> bool:
	return user is _EncounterIndividual and user.is_player


# --- Damage tiers ---


## Named damage tiers. The figures live in `data/balance.tres`.
func dmg(tier: StringName) -> int:
	return BalanceData.current().damage(tier)


## The ability's own damage if the doc gives a number, otherwise the "normal" tier.
func base_damage() -> int:
	return ability.base_damage if ability and ability.base_damage > 0 else dmg(&"normal")


# --- Counting and asking ---


## How many standing individuals come from a given Spiricosm.
func count_natives(spiricosm: GameEnums.Spiricosm) -> int:
	return (
		all_individuals
		. filter(
			func(f): return not f.is_dissolved() and f.species and f.species.spiricosm == spiricosm
		)
		. size()
	)


## The size of the largest group exposing the same weakness.
func largest_same_weakness_group() -> int:
	var counts := {}
	var best := 0
	for participant in all_individuals:
		if participant.is_dissolved():
			continue
		var w = participant.active_weakness(
			timeline.position_of(participant) if timeline else GameEnums.TurnPosition.MIDDLE
		)
		if w == GameEnums.Energy.NONE:
			continue
		counts[w] = counts.get(w, 0) + 1
		best = maxi(best, counts[w])
	return best


func weakness_of(individual) -> GameEnums.Energy:
	if individual is _EncounterIndividual:
		return individual.active_weakness(
			timeline.position_of(individual) if timeline else GameEnums.TurnPosition.MIDDLE
		)
	return GameEnums.Energy.NONE


## Forces the ability's effective energy — for the ones that take on the user's own
## weakness. Changes both the damage conditions and which immunities apply.
func set_energy(energy: GameEnums.Energy) -> void:
	energy_override = energy


## The energy actually in play, override and Random/Variable resolved.
func energy() -> GameEnums.Energy:
	return _effective_energy()


# --- Helpers ---


## The energy the effect strikes with: an override, else the ability's, with Random and Variable
## resolved for the round.
func _effective_energy() -> GameEnums.Energy:
	if energy_override != GameEnums.Energy.NONE:
		return energy_override
	if ability and ability.energy in [GameEnums.Energy.RANDOM, GameEnums.Energy.VARIABLE]:
		return resolved_energy
	return ability.energy if ability else GameEnums.Energy.NONE


func _random_energy_other_than(current: GameEnums.Energy) -> GameEnums.Energy:
	var pool := GameEnums.ELEMENTS.duplicate()
	pool.erase(current)
	return pool[rng.randi_range(0, pool.size() - 1)] if rng else pool[0]


## Whose next turn a timed effect waits for: the given anchor, or else the user.
func _anchor(anchor) -> _EncounterIndividual:
	if anchor is _EncounterIndividual:
		return anchor
	return user if user is _EncounterIndividual else null


func _name(target) -> String:
	if target is _EncounterIndividual:
		return target.display_name()
	return str(target)


## The energy names the log spells out; the enum would otherwise print as a bare integer.
const _ENERGY_KEYS := {
	GameEnums.Energy.HEAT: "TERM_ENERGY_HEAT",
	GameEnums.Energy.FLUID: "TERM_ENERGY_FLUID",
	GameEnums.Energy.CRYSTAL: "TERM_ENERGY_CRYSTAL",
	GameEnums.Energy.ARCANE: "TERM_ENERGY_ARCANE",
	GameEnums.Energy.TOXIC: "TERM_ENERGY_TOXIC",
	GameEnums.Energy.RANDOM: "TERM_ENERGY_RANDOM",
	GameEnums.Energy.VARIABLE: "TERM_ENERGY_VARIABLE",
	GameEnums.Energy.NONE: "TERM_ENERGY_NONE",
}

## The [method restrict_to] fragment naming this energy's abilities, per energy. Only the
## five real energies have one: Random and Variable resolve before an ability restricts
## anything, and NONE restricts nothing.
const _ABILITIES_OF_KEYS := {
	GameEnums.Energy.HEAT: "LOG_RESTRICT_ABILITIES_HEAT",
	GameEnums.Energy.FLUID: "LOG_RESTRICT_ABILITIES_FLUID",
	GameEnums.Energy.CRYSTAL: "LOG_RESTRICT_ABILITIES_CRYSTAL",
	GameEnums.Energy.ARCANE: "LOG_RESTRICT_ABILITIES_ARCANE",
	GameEnums.Energy.TOXIC: "LOG_RESTRICT_ABILITIES_TOXIC",
}


func _energy_name(e: GameEnums.Energy) -> String:
	return String(TranslationServer.translate(_ENERGY_KEYS.get(e, "TERM_ENERGY_NONE")))


## Every line this class logs goes through here, so that none of them is ever written out
## in one language. See the LOG_* block in `translations/en.po`.
func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))
