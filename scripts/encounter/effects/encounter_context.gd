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
## A weakness changed through here is changed for the current turn, and every other timed effect is
## anchored to the USER and lasts until its next turn, unless the call says otherwise: `turns` for
## how long, `anchor` for what the doc times on its target ("until THEIR next turn"). See
## [EncounterIndividual].
extends "res://scripts/encounter/effects/encounter_context_status.gd"

const DamageRules := preload("res://scripts/encounter/effects/damage_rules.gd")
const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

# --- Damage: modifiers, mitigation, redirection ---


func deal_damage(target, base_amount: int) -> void:
	if base_amount <= 0:
		return
	base_amount = _stepped_up(base_amount)
	var victim = target
	if victim is EncounterIndividual:
		victim = DamageRules.receiver(self, victim.take_redirection())
	reached.append(victim)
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
				* DamageRules.factor(self, victim, _effective_energy())
			)
		)
		victim.next_damage_factor = 1.0
		# Reflux: half is taken, half goes back, "both halves are rounded down".
		if victim.reflect_to_attacker:
			amount = floori(amount / 2.0)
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
			if victim.reflect_to_attacker and user != victim:
				_hurt(user, victim, amount)  # Reflux: the other half goes back to the attacker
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


# --- Reactions ---


## From now until the user's next turn, or for `turns`, the ability is asked about what happens —
## see [method AbilityScript.react].
func watch_reactions(turns := EncounterIndividual.UNTIL_NEXT_TURN) -> void:
	if user is EncounterIndividual and ability != null:
		user.watch(ability, _anchor(null), turns)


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
				reactions_noted.append([watcher, reacting, sub.log_lines, sub])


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
	c.page_percent = page_percent
	c.recorded_abilities = recorded_abilities
	c.resolved_energy = resolved_energy
	c.in_reaction = true
	c.history = history
	c.sight = sight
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
	reached.append(target)
	if target is EncounterIndividual:
		var before: int = target.eth
		target.drain_eth(amount)
		history.record_eth_loss(target, user, before - target.eth)
		if target.eth < before:
			_blame(target, user)
			_hindered(target)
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
	reached.append(target)
	if target is EncounterIndividual:
		var before: int = target.den
		target.recover_den(amount)
		_helped(target, EncounterHistory.AidKind.DEN, target.den - before)
	note(_tr("LOG_DEN_RECOVERED") % [_name(target), amount])


func recover_eth(target, amount: int) -> void:
	reached.append(target)
	if target is EncounterIndividual:
		var before: int = target.eth
		target.recover_eth(amount)
		_helped(target, EncounterHistory.AidKind.ETH, target.eth - before)
	note(_tr("LOG_ETH_RECOVERED") % [_name(target), amount])


## Swaps the target's exposed weakness for another, at random — never the same one. With
## `through_lock`, even if its weakness is locked (Social Capital); the lock stays on.
func change_weakness(
	target,
	turns := EncounterIndividual.THIS_TURN,
	through_lock := false,
	energy := GameEnums.Energy.NONE
) -> void:
	reached.append(target)
	if target is EncounterIndividual:
		if energy == GameEnums.Energy.NONE:
			energy = _random_energy_other_than(weakness_of(target))
		if not target.override_weakness(energy, _anchor(null), turns, through_lock):
			note(_tr("LOG_WEAKNESS_LOCKED") % _name(target))
			return
		_hindered(target)
	note(_tr("LOG_WEAKNESS_CHANGED") % _name(target))


## Multiplies the target's next incoming damage; 0 is immunity.
func modify_damage(target, factor: float) -> void:
	reached.append(target)
	if target is EncounterIndividual:
		target.next_damage_factor = factor
	note(_tr("LOG_NEXT_DAMAGE_FACTOR") % [_name(target), factor])


func redirect_next_damage(
	from_target, to_target, turns := EncounterIndividual.UNTIL_NEXT_TURN
) -> void:
	if from_target is EncounterIndividual and to_target is EncounterIndividual:
		from_target.redirect_damage(to_target, _anchor(null), turns)
	note(_tr("LOG_DAMAGE_REDIRECTED") % [_name(from_target), _name(to_target)])


## The target loses `amount` actions on its next turn. Which ones is drawn as that turn begins,
## among those it could play then (see `action_rules.gd`): the doc's
## "loses a random action on its next turn" (Hypnotize), "one of its actions, drawn at random, is
## unavailable next turn" (Bystander Effect).
func limit_actions(target, amount: int) -> void:
	reached.append(target)
	if target is EncounterIndividual:
		ActionRules.lose(target, amount)
		if amount > 0:
			_hindered(target)
	if amount == 1:
		note(_tr("LOG_ACTION_LOST") % _name(target))
	else:
		note(_tr("LOG_ACTIONS_LOST") % [_name(target), amount])


## Gives the target back `amount` lost actions; [constant ALL_ACTIONS] also lifts every
## restriction and ban on it (Placebo Sprinkle's "all their actions and abilities back").
func recover_actions(target, amount: int) -> void:
	reached.append(target)
	var regained := 0
	if target is EncounterIndividual:
		regained = ActionRules.regain(target, amount, amount >= ALL_ACTIONS)
	if regained == 0:
		note(_tr("LOG_NO_ACTION_TO_REGAIN") % _name(target))
	elif amount >= ALL_ACTIONS:
		note(_tr("LOG_ALL_ACTIONS_GAINED") % _name(target))
	elif regained == 1:
		note(_tr("LOG_ACTION_GAINED") % _name(target))
	else:
		note(_tr("LOG_ACTIONS_GAINED") % [_name(target), regained])


## The target's next action is a Talk, aimed at the user — the one who opened the dialogue —
## whenever the target may talk to it; see `action_rules.gd`.
func force_talk(target) -> void:
	reached.append(target)
	if target is EncounterIndividual:
		ActionRules.force_talk(target, user if user is EncounterIndividual else null)
	note(_tr("LOG_FORCED_TO_TALK") % [_name(target), _name(user)])


func change_turn_order(_payload: Dictionary = {}) -> void:
	if timeline and rng:
		timeline.request_shuffle(rng)
	note(_tr("LOG_TURN_ORDER_SHUFFLED"))


## Sends the target to the back of next turn's order.
func move_to_last(target) -> void:
	reached.append(target)
	if timeline:
		timeline.request_move_last(target)
	note(_tr("LOG_MOVED_LAST") % _name(target))


## Brings the target to the front of next turn's order.
func move_to_first(target) -> void:
	reached.append(target)
	if timeline:
		timeline.request_move_first(target)
	note(_tr("LOG_MOVED_FIRST") % _name(target))


## The doc's "UI effect" on what the user's side sees, or on the screen: `kind` is one of
## `encounter_sight.gd`'s, which also holds how each one ends.
func request_ui(kind: StringName, _data: Dictionary = {}) -> void:
	if user is EncounterIndividual:
		var line := sight.begin(kind, user, _effective_energy())
		if line != "":
			note(line)


# --- Writing the encounter history ---


## `victim` loses `amount` DEN to `attacker`, and the history says how much it really lost.
func _hurt(victim, attacker, amount: int) -> void:
	var before: int = victim.den
	victim.apply_damage(amount)
	history.record_hurt(victim, attacker, before - victim.den)
	if victim.den < before and _against(attacker, victim):
		_blame(victim, attacker)
		attacker.feel(&"deals_damage")
		_upset_group_of(victim)


## `culprit` cost `victim` DEN or ETH: remembered if it is one of its rivals.
func _blame(victim, culprit) -> void:
	if _against(culprit, victim):
		victim.last_damager = culprit


## The user's recovery of `target` was help, if it was someone else's and gained anything.
func _helped(target, kind: EncounterHistory.AidKind, gained: int) -> void:
	history.record_aid(user, target, kind, gained)
	# The doc leaves the sympathetic abilities to be listed, "healing included": so far, helping.
	if gained > 0 and _against(user, target):
		target.feel(&"sympathetic_ability")


# --- Next-turn modifiers ---


## The base damage after the user's tier steps (Priming). Applies to anything the user deals.
func _stepped_up(base_amount: int) -> int:
	if not (user is EncounterIndividual):
		return base_amount
	for i in user.damage_tier_steps:
		base_amount = BalanceData.current().step_up_damage(base_amount)
	return base_amount
