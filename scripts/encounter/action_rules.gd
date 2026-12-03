## What an individual may and may not do in an encounter: the restrictions ("can only use
## Meditate"), the bans ("can no longer use Examine") and the actions lost for a turn that
## abilities put on it.
##
## A [ActionRules.Rule] names actions — base actions by kind, abilities by energy or by id — and
## either PERMITS only those (a restriction) or FORBIDS them (a ban). An action is allowed when
## every rule on the individual allows it. [constant EncounterAction.Kind.PASS], the doc's "…",
## is never forbidden: it is what is left when nothing else is.
##
## The rules live on the individual ([member EncounterIndividual.action_rules]), timed like its
## other effects; how long each lasts is one of [enum Lasting], picked by the ability that sets it.
## Everything that chooses or plays an action asks them: the menu greys what they forbid, the
## agents never pick it, and the manager refuses a forbidden action submitted anyway.
##
## Static functions on the individual (and the [EncounterManager]) handed in, kept out of their
## files for size, as `encounter_afflictions.gd` is. They reach the individual's timers through
## its `_arm` and `_expire`, the way the other helpers reach the manager's private members.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")

## How long a rule lasts.
enum Lasting {
	## The restricted individual's next turn: the turn after the one being played if it is its
	## own, otherwise the next one it plays. The doc's "next turn" — Prohibition, Keep the
	## Distance, Outlet Note, Self-Demand, Miasma Bomb, Unfocused Complaint.
	NEXT_TURN,
	## Until the ability user's next turn begins: the doc's "this turn" (Dark Gambit, Dark
	## Caroussel) and "until the user's next turn" (Giving the Floor). The project's convention for
	## timed effects, see [EncounterIndividual].
	UNTIL_USER_TURN,
	## The rest of the encounter (Parasiting, Spirit Searching, Litmus Test).
	ENCOUNTER,
	## The rest of the encounter, or until the individual Meditates (Troublesome Secret, Numbing
	## Secret).
	UNTIL_MEDITATE,
}

## The translation keys abilities name actions by, and what each stands for: a base action
## (the UI_ENCOUNTER_ACTION_* the menu shows) or the abilities of one energy (LOG_RESTRICT_*).
const KEY_KINDS := {
	"UI_ENCOUNTER_ACTION_TALK": EncounterAction.Kind.TALK,
	"UI_ENCOUNTER_ACTION_EXAMINE": EncounterAction.Kind.EXAMINE,
	"UI_ENCOUNTER_ACTION_MEDITATE": EncounterAction.Kind.MEDITATE,
	"UI_ENCOUNTER_ACTION_OBJECT": EncounterAction.Kind.USE_OBJECT,
	"UI_ENCOUNTER_ACTION_ABILITY": EncounterAction.Kind.ABILITY,
	"UI_ENCOUNTER_ACTION_FLEE": EncounterAction.Kind.FLEE,
	"UI_ENCOUNTER_ACTION_STEAL": EncounterAction.Kind.STEAL,
}
const KEY_ENERGIES := {
	"LOG_RESTRICT_ABILITIES_HEAT": GameEnums.Energy.HEAT,
	"LOG_RESTRICT_ABILITIES_FLUID": GameEnums.Energy.FLUID,
	"LOG_RESTRICT_ABILITIES_CRYSTAL": GameEnums.Energy.CRYSTAL,
	"LOG_RESTRICT_ABILITIES_ARCANE": GameEnums.Energy.ARCANE,
	"LOG_RESTRICT_ABILITIES_TOXIC": GameEnums.Energy.TOXIC,
}


## The menu label key of a base action kind, for the log; "" for one that has none.
static func kind_key(kind: int) -> String:
	for key in KEY_KINDS:
		if KEY_KINDS[key] == kind:
			return key
	return ""


## A rule naming the actions behind `keys` (see [constant KEY_KINDS], [constant KEY_ENERGIES]).
static func from_keys(keys: Array, ban: bool) -> Rule:
	var rule := Rule.new()
	rule.ban = ban
	for key in keys:
		if KEY_KINDS.has(key):
			rule.kinds.append(KEY_KINDS[key])
		elif KEY_ENERGIES.has(key):
			rule.energies.append(KEY_ENERGIES[key])
	# Only abilities named, as in "can only use Fluid abilities": the base actions are not its
	# business. Read so because Miasma Bomb says it outright ("abilities that are neither Toxic nor
	# Fluid are unavailable"), and the others name abilities in the same words.
	rule.abilities_only = not ban and rule.kinds.is_empty()
	return rule


# --- On an individual ---


## Puts `rule` on `individual` until `anchor`'s turn has begun `turns` times (0, FOR_ENCOUNTER:
## never). A `key` names it so that a later one replaces it (Parasiting is not cumulative);
## otherwise each rule stands on its own. Returns the key it is filed under.
static func add(individual, rule: Rule, anchor = null, turns := 1, key := "") -> String:
	if key == "":
		individual.rule_serial += 1
		key = str(individual.rule_serial)
	key = "rule:" + key
	individual.action_rules[key] = rule
	individual._arm(key, anchor, turns)
	return key


## Whether every rule on `individual` allows this action. `energy` is the ability's energy this
## round.
static func allows(
	individual, kind: int, ability: AbilityData = null, energy := GameEnums.Energy.NONE
) -> bool:
	for rule in individual.action_rules.values():
		if not rule.permits(kind, ability, energy):
			return false
	return true


## Whether some action of this kind is still allowed to `individual` — what the menu's bar asks.
static func allows_kind(individual, kind: int) -> bool:
	for rule in individual.action_rules.values():
		if not rule.permits_kind(kind):
			return false
	return true


## `individual` will lose `amount` actions on its next turn; which ones is drawn as it begins.
static func lose(individual, amount: int) -> void:
	individual.pending_lost_actions += maxi(amount, 0)


## Gives `individual` back up to `amount` lost actions — those still to be drawn first, then
## those already lost this turn, most recent first — and returns how many came back. `all` lifts
## every rule as well, restrictions and bans included ("all their actions and abilities back").
static func regain(individual, amount: int, all := false) -> int:
	var regained := 0
	while regained < amount and individual.pending_lost_actions > 0:
		individual.pending_lost_actions -= 1
		regained += 1
	var keys: Array = individual.action_rules.keys()
	keys.reverse()
	for key in keys:
		if regained >= amount and not all:
			break
		if individual.action_rules[key].lost or all:
			individual._expire(key)
			regained += 1
	return regained


## Meditating ends the rules that last "until it Meditates". Returns how many ended.
static func end_on_meditate(individual) -> int:
	var ended := 0
	for key in individual.action_rules.keys():
		if individual.action_rules[key].ends_on_meditate:
			individual._expire(key)
			ended += 1
	return ended


## `individual`'s next action is a Talk, to `to` when it can be (null: to anyone).
static func force_talk(individual, to) -> void:
	individual.forced_talk = true
	individual.forced_talk_to = to.get_instance_id() if to != null else 0


# --- In the encounter loop ---


## The actions `individual` was due to lose are drawn, now that its turn begins, among those it
## could otherwise play this turn — one lost action is one of them banned for the turn. Draws
## nothing, and so takes no number from the manager's rng, when none is due.
static func draw_lost(m, individual) -> void:
	var due: int = individual.pending_lost_actions
	if due <= 0:
		return
	individual.pending_lost_actions = 0
	var kinds: Array = [EncounterAction.Kind.MEDITATE]
	kinds.append_array(m.menu_kinds(individual))
	if _owns_objects(m, individual):
		kinds.append(EncounterAction.Kind.USE_OBJECT)
	var pool: Array = []
	for k in kinds:
		if allows_kind(individual, k):
			pool.append(k)
	var rule := Rule.new()
	rule.ban = true
	rule.lost = true
	var names: Array = []
	for _i in mini(due, pool.size()):
		var kind = pool[m.rng.randi_range(0, pool.size() - 1)]
		pool.erase(kind)
		rule.kinds.append(kind)
		names.append(m._tr(kind_key(kind)))
	if rule.kinds.is_empty():
		return
	# Anchored on itself for one turn: it runs out as its next turn begins.
	add(individual, rule, individual, 1)
	m._note(m._tr("LOG_ACTIONS_LOST_NOW") % [individual.display_name(), ", ".join(names)])


## Whether it has an object to use: a rival what it carries, a player character the inventory.
static func _owns_objects(m, individual) -> bool:
	if not individual.is_player:
		return not individual.carried_objects.is_empty()
	if not m.inventory_view.is_valid():
		return false
	var owned: Dictionary = m.inventory_view.call()
	return not owned.is_empty()


## The Talk `individual` was forced into (Role Model, Giving the Floor), spending it, or null when
## none is pending or there is nobody to talk to. Aimed at whoever forced it when it may talk to
## them, otherwise at one of its talk targets drawn at random.
static func forced_talk_action(m, individual) -> EncounterAction:
	if not individual.forced_talk:
		return null
	individual.forced_talk = false
	var targets: Array = m.talk_targets(individual)
	if targets.is_empty():
		return null
	var target = targets[m.rng.randi_range(0, targets.size() - 1)]
	for t in targets:
		if t.get_instance_id() == individual.forced_talk_to:
			target = t
	return EncounterAction.of_kind(EncounterAction.Kind.TALK, [target])


## One restriction or ban.
class Rule:
	extends RefCounted
	## A ban: what it names is forbidden. Otherwise a restriction: ONLY what it names is allowed.
	var ban := false
	## A restriction that judges abilities alone, leaving the base actions free.
	var abilities_only := false
	## Base action kinds it names. [constant EncounterAction.Kind.ABILITY] names every ability.
	var kinds: Array = []
	## Abilities it names by energy.
	var energies: Array = []
	## Abilities it names by id.
	var ability_ids: Array = []
	## Set by losing an action: what regaining actions gives back first.
	var lost := false
	## Ends when the individual Meditates.
	var ends_on_meditate := false

	## Whether the rule names this action. `energy` is the ability's energy this round, Random and
	## Variable resolved.
	func names(kind: int, ability: AbilityData, energy: GameEnums.Energy) -> bool:
		if kinds.has(kind):
			return true
		if kind == EncounterAction.Kind.ABILITY and ability != null:
			return energies.has(energy) or ability_ids.has(ability.id)
		return false

	func permits(kind: int, ability: AbilityData, energy: GameEnums.Energy) -> bool:
		if kind == EncounterAction.Kind.PASS:
			return true
		if ban:
			return not names(kind, ability, energy)
		if abilities_only and kind != EncounterAction.Kind.ABILITY:
			return true
		return names(kind, ability, energy)

	## Whether it leaves at least one action of this kind possible — for the menu's bar, which
	## knows the kind before the ability.
	func permits_kind(kind: int) -> bool:
		if kind != EncounterAction.Kind.ABILITY:
			return permits(kind, null, GameEnums.Energy.NONE)
		if ban:
			return not kinds.has(kind)
		if abilities_only:
			return true
		return kinds.has(kind) or not energies.is_empty() or not ability_ids.is_empty()
