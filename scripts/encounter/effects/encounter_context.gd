## What an ability's effect is given to work with.
##
## The single seam between the effects — 111 small scripts — and the state of the
## encounter: the individuals, the turn order, the UI. Effects never touch that state
## directly; they ask this, and this applies the rules.
##
## Which is where the rules live: the per-condition damage modifiers, the weakness a
## position exposes, mitigation and immunity, redirection. Written once here rather than
## 111 times over there.
##
## Every timed effect set through here is anchored to the USER and lasts until its next turn,
## unless the call says otherwise — `turns` for longer, `anchor` for the rare effect the doc
## times on its target ("until THEIR next turn"). See [EncounterIndividual].
class_name EncounterContext
extends RefCounted

const EncounterEvent := preload("res://scripts/encounter/encounter_event.gd")
const EncounterHistory := preload("res://scripts/encounter/encounter_history.gd")

## The amount [method recover_actions] is given for "all their actions".
const ALL_ACTIONS := 99


## Damage added per condition met — weakness struck, shared Spiricosm, completed page,
## same species. Conditions add up before being applied. Tuned in `data/balance.tres`.
static func _modifier_per_condition() -> float:
	return BalanceData.current().modifier_per_condition


## Asks the UI for something only it can do — Tumult moving its elements, Anodyne Excess
## hiding the rivals' stats.
signal ui_requested(kind: StringName, data: Dictionary)

var ability: AbilityData
var user  ## The EncounterIndividual using the ability
var targets: Array = []  ## The EncounterIndividuals it is aimed at
var all_individuals: Array = []  ## Everyone, for the encounter-wide effects (Tumult)
var timeline: EncounterTimeline
var rng: RandomNumberGenerator

## The ability's energy for this turn, with Random and Variable already resolved.
var resolved_energy := GameEnums.Energy.NONE
## Species whose encyclopaedia page is complete — one of the damage conditions.
var completed_species: Dictionary = {}
## Forced energy, for abilities that take on the user's own weakness. NONE means off.
var energy_override := GameEnums.Energy.NONE

## Individuals the effect made flee. The manager takes them out of the encounter once the
## turn is over; the context only collects them, since it cannot reach the manager.
var departures: Array = []

## What the players own (slug -> count), if the encounter was given a way to tell; see
## [member EncounterManager.inventory_view]. Empty Callable otherwise.
var inventory_view: Callable = Callable()

## The object a player character picked for an ability that destroys one, &"" when none was
## picked: see [method AbilityScript.picks_object].
var chosen_object := &""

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
## reacting, its ability, the lines]. The manager announces them once the turn's own lines are out.
var reactions_noted: Array = []

## What has happened in the encounter so far — the manager's own, shared by every context of it.
## Abilities query it directly (`ctx.history.times_used(...)`): this class has no room left for a
## method per question. A context built by hand, as the checks do, has an empty one.
var history := EncounterHistory.new()


func note(line: String) -> void:
	log_lines.append(line)


# --- Damage: modifiers, mitigation, redirection ---


func deal_damage(target, base_amount: int) -> void:
	if base_amount <= 0:
		return
	base_amount = _stepped_up(base_amount)
	var victim = target
	if victim is EncounterIndividual:
		victim = victim.take_redirection()
	if victim is EncounterIndividual and victim.is_immune_to(_effective_energy()):
		note(_tr("LOG_IMMUNE") % _name(victim))
		return
	var amount := _apply_modifiers(victim, base_amount)
	if victim is EncounterIndividual:
		amount = ceili(
			(
				amount
				* victim.next_damage_factor
				* victim.energy_damage_factor.get(_effective_energy(), 1.0)
				* _weakness_amplification(victim)
			)
		)
		victim.next_damage_factor = 1.0
		if _converted_to_eth(victim, amount):
			return
		# A locked or frozen DEN takes nothing, and then there is nothing to count, reflect or
		# react to.
		if amount > 0 and (victim.den_locked or victim.den_frozen):
			note(_tr("LOG_DAMAGE_BLOCKED") % _name(victim))
			return
		_hurt(victim, user, amount)
		damage_dealt += amount
		if user is EncounterIndividual and amount > 0:
			victim.last_damager = user
			if victim.reflect_to_attacker and user != victim:
				_hurt(user, victim, amount)  # Reflux: as much goes back to the attacker
	note(_tr("LOG_DAMAGE") % [amount, _name(victim)])
	if victim is EncounterIndividual and amount > 0 and not in_reaction:
		fire(EncounterEvent.damaged(victim, user if user is EncounterIndividual else null, amount))


## Conditions add up, then the user's own outgoing bonus if it meditated last turn, and
## the result is rounded up.
func _apply_modifiers(target, base_amount: int) -> int:
	if not (target is EncounterIndividual) or not (user is EncounterIndividual):
		return base_amount
	var conditions := 0
	var energy := _effective_energy()
	var pos: GameEnums.TurnPosition = (
		timeline.position_of(target) if timeline else GameEnums.TurnPosition.MIDDLE
	)
	if energy != GameEnums.Energy.NONE and energy == target.active_weakness(pos):
		conditions += 1
	if user.species and target.species and user.species.spiricosm == target.species.spiricosm:
		conditions += 1
	if completed_species.has(target.species_id()):
		conditions += 1
	if user.species_id() == target.species_id():
		conditions += 1
	return ceili(
		base_amount * (1.0 + _modifier_per_condition() * conditions + user.outgoing_damage_bonus)
	)


func _effective_energy() -> GameEnums.Energy:
	if energy_override != GameEnums.Energy.NONE:
		return energy_override
	if ability and ability.energy in [GameEnums.Energy.RANDOM, GameEnums.Energy.VARIABLE]:
		return resolved_energy
	return ability.energy if ability else GameEnums.Energy.NONE


# --- Reactions ---


## From now until the user's next turn, the ability is asked about what happens — see
## [method AbilityScript.react].
func watch_reactions() -> void:
	if user is EncounterIndividual and ability != null:
		user.watch(ability, _anchor(null))


## Tells every individual that is watching, and notes what each did in [member reactions_noted].
func fire(event) -> void:
	# What an individual did on its way out, or while being dissolved, concerns no one any more.
	if event.is_action() and (event.actor.has_left() or event.actor.is_dissolved()):
		return
	for watcher in all_individuals:
		if watcher.is_dissolved() or watcher.has_left() or watcher.reactions.is_empty():
			continue
		for reacting in watcher.reactions.values():
			var sub := _reaction_context(watcher, reacting, event.actor)
			EffectCatalog.script_for(reacting).react(sub, event)
			if not sub.log_lines.is_empty():
				reactions_noted.append([watcher, reacting, sub.log_lines])


## The context a reaction runs in: the ability's own, with its owner as the user and the one who
## acted as its target.
func _reaction_context(owner, reacting: AbilityData, actor) -> EncounterContext:
	var c := EncounterContext.new()
	c.ability = reacting
	c.user = owner
	c.targets = [actor] if actor != null else []
	c.all_individuals = all_individuals
	c.timeline = timeline
	c.rng = rng
	c.completed_species = completed_species
	c.resolved_energy = resolved_energy
	c.in_reaction = true
	c.history = history
	return c


# --- One-offs: Deflection and Tactical Retreat bite here; see one_off_rules.gd for the rest ---


## What the victim's weakness does to this energy's damage: its factor if they match, else 1.
func _weakness_amplification(victim) -> float:
	var energy := _effective_energy()
	if energy == GameEnums.Energy.NONE or not (victim is EncounterIndividual):
		return 1.0
	return victim.weakness_damage_factor if energy == weakness_of(victim) else 1.0


## Whether `amount` of damage was turned into ETH rather than taken. One DEN avoided is one ETH
## gained, the doc giving no rate.
func _converted_to_eth(victim, amount: int) -> bool:
	if not (victim is EncounterIndividual) or not victim.converts_to_eth(_effective_energy()):
		return false
	victim.recover_eth(amount)
	note(_tr("LOG_DAMAGE_TO_ETH") % [_name(victim), amount])
	return true


# --- Other mutations ---


func drain_eth(target, amount: int) -> void:
	if target is EncounterIndividual:
		target.drain_eth(amount)
		if user is EncounterIndividual and user != target:
			target.last_damager = user
	note(_tr("LOG_ETH_DRAINED") % [_name(target), amount])


## The object the user would pay with, or &"" when it has none: a rival's own, first in its list,
## else a player character's, the one it picked ([member chosen_object]; none if the players no
## longer own it), or with no pick (headless play) one from the stack the players hold most of, the
## cheapest to lose, ties to the first slug.
func _object_to_destroy() -> StringName:
	if not (user is EncounterIndividual):
		return &""
	if not user.is_player:
		return user.carried_objects[0] if not user.carried_objects.is_empty() else &""
	if not inventory_view.is_valid():
		return &""
	var owned: Dictionary = inventory_view.call()
	if chosen_object != &"":
		var left := int(owned.get(chosen_object, 0)) - destroyed_objects.count(chosen_object)
		return chosen_object if left > 0 else &""
	var best := &""
	var best_count := 0
	var slugs := owned.keys()
	slugs.sort()
	for id in slugs:
		var spent := destroyed_objects.count(id)
		if int(owned[id]) - spent > best_count:
			best = id
			best_count = int(owned[id]) - spent
	return best


## Destroys the object the user would pay with: off a rival, now; out of the players' inventory
## once the effect is over. Returns its slug, &"" when there was none. With `only_name`, names it
## and destroys nothing.
func destroy_object(only_name := false) -> StringName:
	var id := _object_to_destroy()
	if id == &"" or only_name:
		return id
	if user.is_player:
		destroyed_objects.append(id)
	else:
		user.carried_objects.erase(id)  # erases the first one only
	return id


func recover_den(target, amount: int) -> void:
	if target is EncounterIndividual:
		var before: int = target.den
		target.recover_den(amount)
		_helped(target, EncounterHistory.AidKind.DEN, target.den - before)
	note(_tr("LOG_DEN_RECOVERED") % [_name(target), amount])


func recover_eth(target, amount: int) -> void:
	if target is EncounterIndividual:
		var before: int = target.eth
		target.recover_eth(amount)
		_helped(target, EncounterHistory.AidKind.ETH, target.eth - before)
	note(_tr("LOG_ETH_RECOVERED") % [_name(target), amount])


## Swaps the target's exposed weakness for another, at random — never the same one.
func change_weakness(target, turns := EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	if target is EncounterIndividual:
		var energy := _random_energy_other_than(weakness_of(target))
		if not target.override_weakness(energy, _anchor(null), turns):
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
	note(_tr("LOG_WEAKNESS_CHANGED") % _name(target))


## Multiplies the target's next incoming damage; 0 is immunity.
func modify_damage(target, factor: float) -> void:
	if target is EncounterIndividual:
		target.next_damage_factor = factor
	note(_tr("LOG_NEXT_DAMAGE_FACTOR") % [_name(target), factor])


func redirect_next_damage(from_target, to_target) -> void:
	if from_target is EncounterIndividual and to_target is EncounterIndividual:
		from_target.redirect_damage(to_target, _anchor(null))
	note(_tr("LOG_DAMAGE_REDIRECTED") % [_name(from_target), _name(to_target)])


# Stubs, waiting on systems that do not exist: actions, dialogue, information gain.
# They log what would have happened so the mechanic is at least visible. See
# docs/roadmap.md.
func limit_actions(target, amount: int) -> void:
	if amount == 1:
		note(_tr("LOG_ACTION_LOST") % _name(target))
	else:
		note(_tr("LOG_ACTIONS_LOST") % [_name(target), amount])


func recover_actions(target, amount: int) -> void:
	if amount >= ALL_ACTIONS:
		note(_tr("LOG_ALL_ACTIONS_GAINED") % _name(target))
	elif amount == 1:
		note(_tr("LOG_ACTION_GAINED") % _name(target))
	else:
		note(_tr("LOG_ACTIONS_GAINED") % [_name(target), amount])


func force_talk(target) -> void:
	note(_tr("LOG_FORCED_TO_TALK") % _name(target))


func change_turn_order(_payload: Dictionary = {}) -> void:
	if timeline and rng:
		timeline.request_shuffle(rng)
	note(_tr("LOG_TURN_ORDER_SHUFFLED"))


## Sends the target to the back of next turn's order.
func move_to_last(target) -> void:
	if timeline:
		timeline.request_move_last(target)
	note(_tr("LOG_MOVED_LAST") % _name(target))


## Brings the target to the front of next turn's order.
func move_to_first(target) -> void:
	if timeline:
		timeline.request_move_first(target)
	note(_tr("LOG_MOVED_FIRST") % _name(target))


## Plumbing towards the UI, and deliberately silent: the effect calling it has already
## logged whatever the player should read. Logging the internal tag and its dictionary
## only cluttered the encounter log.
func request_ui(kind: StringName, data: Dictionary = {}) -> void:
	ui_requested.emit(kind, data)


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
	return who is EncounterIndividual and who.is_player != _user_is_player()


## Whether `who` is on the user's side, the user excepted.
func is_ally(who) -> bool:
	return who is EncounterIndividual and who != user and who.is_player == _user_is_player()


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
	for f in _living_order():
		if f.is_player != _user_is_player():
			return f
	return null


func last_opponent_in_order():
	var found = null
	for f in _living_order():
		if f.is_player != _user_is_player():
			found = f
	return found


func _living_order() -> Array:
	return timeline.living() if timeline else all_individuals


func _user_is_player() -> bool:
	return user is EncounterIndividual and user.is_player


# --- Damage tiers ---


## Named damage tiers. The figures live in `data/balance.tres`.
func dmg(tier: StringName) -> int:
	return BalanceData.current().damage(tier)


## The ability's own damage if the doc gives a number, otherwise the "normal" tier.
func base_damage() -> int:
	return ability.base_damage if ability and ability.base_damage > 0 else dmg(&"normal")


# --- Weakness ---


func set_weakness(
	target, energy: GameEnums.Energy, turns := EncounterIndividual.UNTIL_NEXT_TURN, anchor = null
) -> void:
	if target is EncounterIndividual:
		if not target.override_weakness(energy, _anchor(anchor), turns):
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
	note(_tr("LOG_WEAKNESS_SET") % [_name(target), _energy_name(energy)])


func remove_weakness(target, turns := EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	set_weakness(target, GameEnums.Energy.NONE, turns)


func reset_weakness(target) -> void:
	if target is EncounterIndividual:
		if target.weakness_locked:
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
		target.reset_weakness()
	note(_tr("LOG_WEAKNESS_RESET") % _name(target))


## Trades two individuals' exposed weaknesses (Dark Gambit, Dark Caroussel).
func swap_weakness(a, b) -> void:
	if a is EncounterIndividual and b is EncounterIndividual:
		if a.weakness_locked or b.weakness_locked:
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(a if a.weakness_locked else b))
			return
		var wa := weakness_of(a)
		var wb := weakness_of(b)
		a.override_weakness(wb, _anchor(null))
		b.override_weakness(wa, _anchor(null))
	note(_tr("LOG_WEAKNESS_SWAPPED") % [_name(a), _name(b)])


func lock_weakness(target) -> void:
	if target is EncounterIndividual:
		target.lock_weakness(_anchor(null))


func hide_weakness(target, turns := EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	if target is EncounterIndividual:
		target.hide_weakness(_anchor(null), turns)
	note(_tr("LOG_WEAKNESS_HIDDEN") % _name(target))


# --- Immunities and locks ---


func grant_immunity(target, energies: Array) -> void:
	if target is EncounterIndividual:
		for e in energies:
			target.add_immunity(e, _anchor(null))
	var names: Array = []
	for e in energies:
		names.append(_energy_name(e))
	note(_tr("LOG_IMMUNITY") % [_name(target), ", ".join(names)])


## Immune to everything EXCEPT this energy.
func grant_immunity_except(target, energy: GameEnums.Energy) -> void:
	if target is EncounterIndividual:
		target.set_immune_all_except(energy, _anchor(null))
	note(_tr("LOG_IMMUNITY_EXCEPT") % [_name(target), _energy_name(energy)])


## Multiplies what one energy does to the target this turn.
func set_energy_damage_factor(target, energy: GameEnums.Energy, factor: float) -> void:
	if target is EncounterIndividual:
		target.scale_energy_damage(energy, factor, _anchor(null))
	note(_tr("LOG_ENERGY_DAMAGE_FACTOR") % [_energy_name(energy), _name(target), factor])


## Multiplies ALL damage the target takes until the user's next turn — every energy, and
## none. [method modify_damage] is the one-hit version.
func scale_all_damage(target, factor: float) -> void:
	if target is EncounterIndividual:
		for e in _ENERGY_KEYS:
			target.scale_energy_damage(e, factor, _anchor(null))
	note(_tr("LOG_ALL_DAMAGE_FACTOR") % [_name(target), factor])


## The last of the user's own side in the turn order.
func last_of_team_in_order():
	var found = null
	for f in _living_order():
		if f.is_player == _user_is_player():
			found = f
	return found


func lock_den(target) -> void:
	if target is EncounterIndividual:
		target.lock_den(_anchor(null))


## DEN can go neither down nor up (Isotropy).
func freeze_den(target) -> void:
	if target is EncounterIndividual:
		target.freeze_den(_anchor(null))


func lock_eth(target) -> void:
	if target is EncounterIndividual:
		target.lock_eth(_anchor(null))


func grant_reflect(target) -> void:
	if target is EncounterIndividual:
		target.set_reflect(_anchor(null))
	note(_tr("LOG_REFLECT") % _name(target))


func grant_full_immunity(target) -> void:
	if target is EncounterIndividual:
		target.set_fully_immune(_anchor(null))
	note(_tr("LOG_IMMUNITY_FULL") % _name(target))


## Narrows what the target may do. The action system does not exist; this logs.
##
## `allowed` carries TRANSLATION KEYS, never text: the UI_ENCOUNTER_ACTION_* the menu
## already uses, and the LOG_RESTRICT_* fragments for whatever the design doc phrases in
## prose. [method abilities_of_key] builds the energy-dependent ones.
##
## With `banned`, `allowed` is the other way round: what the design doc phrases as a ban, naming
## what the target may no longer use.
func restrict_to(target, allowed: Array, banned := false) -> void:
	note(_tr("LOG_FORBIDDEN" if banned else "LOG_RESTRICTED") % [_name(target), _labels(allowed)])


func _labels(keys: Array) -> String:
	var labels: Array = []
	for key in keys:
		labels.append(_tr(key))
	return ", ".join(labels)


## The [method restrict_to] fragment for "abilities of this energy". Separate from
## [method _energy_name] because the two registers differ: a fragment is a label ("Heat
## abilities"), an energy name flows inside a sentence ("weakness of ravbak: heat").
func abilities_of_key(energy: GameEnums.Energy) -> String:
	return _ABILITIES_OF_KEYS.get(energy, "LOG_RESTRICT_ABILITIES_HEAT")


## Makes an individual flee the encounter ALONE — Ghosting, Opening up Closing. Its side
## carries on without it. It leaves at the end of the turn, and not at all if it is dissolved
## by then.
func flee(target) -> void:
	note(_tr("LOG_FLEES") % _name(target))
	if target is EncounterIndividual and not departures.has(target):
		departures.append(target)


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
	for f in all_individuals:
		if f.is_dissolved():
			continue
		var w = f.active_weakness(
			timeline.position_of(f) if timeline else GameEnums.TurnPosition.MIDDLE
		)
		if w == GameEnums.Energy.NONE:
			continue
		counts[w] = counts.get(w, 0) + 1
		best = maxi(best, counts[w])
	return best


func weakness_of(individual) -> GameEnums.Energy:
	if individual is EncounterIndividual:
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


# --- Writing the encounter history ---


## `victim` loses `amount` DEN to `attacker`, and the history says how much it really lost.
func _hurt(victim, attacker, amount: int) -> void:
	var before: int = victim.den
	victim.apply_damage(amount)
	history.record_hurt(victim, attacker, before - victim.den)


## The user's recovery of `target` was help, if it was someone else's and gained anything.
func _helped(target, kind: EncounterHistory.AidKind, gained: int) -> void:
	history.record_aid(user, target, kind, gained)


# --- Helpers ---


func _random_energy_other_than(current: GameEnums.Energy) -> GameEnums.Energy:
	var pool := [
		GameEnums.Energy.HEAT,
		GameEnums.Energy.FLUID,
		GameEnums.Energy.CRYSTAL,
		GameEnums.Energy.ARCANE,
		GameEnums.Energy.TOXIC
	]
	pool.erase(current)
	return pool[rng.randi_range(0, pool.size() - 1)] if rng else pool[0]


## Whose next turn a timed effect waits for: the given anchor, or else the user.
func _anchor(anchor) -> EncounterIndividual:
	if anchor is EncounterIndividual:
		return anchor
	return user if user is EncounterIndividual else null


func _name(target) -> String:
	if target is EncounterIndividual:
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


# --- Next-turn modifiers ---


## The base damage after the user's tier steps (Priming). Applies to anything the user deals.
func _stepped_up(base_amount: int) -> int:
	if not (user is EncounterIndividual):
		return base_amount
	for i in user.damage_tier_steps:
		base_amount = BalanceData.current().step_up_damage(base_amount)
	return base_amount
