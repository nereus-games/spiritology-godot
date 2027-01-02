## The encounter screen's menu: the action bar, then abilities, objects and targets, until a
## choice becomes an [EncounterAction] handed back to the screen ([method show_actions] is where it
## starts, every turn a player character plays).
##
## The action list comes from the design doc, and so does the display rule: "Unusable actions
## remain visible in the list, but greyed" — grey them, never hide them. The "…" action is added
## ON TOP, and only when nothing else is available at all. What the restrictions and bans on the
## individual forbid ([method EncounterManager.kind_allowed], [method EncounterManager.can_play])
## is greyed like the rest.
##
## Flee and Steal are NOT base actions: a talent ADDS them, replacing Talk or Use Ability.
## [method EncounterManager.menu_kinds] applies the individual's talents and returns what is
## actually on offer; an action a talent removed is ABSENT, not greyed, because the talent
## replaces it rather than forbidding it.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterObjects := preload("res://scripts/encounter/encounter_objects.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")

const AbilityFilter := preload("res://scripts/ui/encounter_ability_filter.gd")
const MenuPanel := preload("res://scripts/ui/encounter_menu_panel.gd")
const OddityIcons := preload("res://scripts/ui/psy_oddity_icons.gd")

## The encounter screen, for what only it can do: submit, refuse, label and highlight targets.
var ui
var panel: MenuPanel
## The sorting of the ability list. It lasts while a turn's choice goes from the abilities to the
## targets and back; the action bar puts it back to all, so that no later list opens cut short.
var _filter := AbilityFilter.Filter.ALL


func _init(p_ui, p_panel: MenuPanel) -> void:
	ui = p_ui
	panel = p_panel


## The mockup's horizontal action bar, in its order:
## MEDITATE · CHALLENGE · TALK · EXAMINE · OBJECTS.
func show_actions(individual: EncounterIndividual, manager: EncounterManager) -> void:
	panel.set_prompt(
		(
			tr("UI_ENCOUNTER_CHOOSE_ACTION")
			% [individual.display_name(), individual.eth, individual.max_eth]
		)
	)
	_filter = AbilityFilter.Filter.ALL
	panel.clear_options()
	panel.clear_bar()
	panel.set_description("")
	var foes := manager.living_opponents(individual)
	# Base actions AFTER the talents have had their say.
	var kinds := manager.menu_kinds(individual)
	var allowed := func(kind): return manager.kind_allowed(individual, kind)

	# Meditate costs nothing, needs no target, and no talent removes it — the player's
	# safety net, unless an ability forbids it.
	panel.add_bar_action(
		tr("UI_ENCOUNTER_ACTION_MEDITATE"),
		allowed.call(EncounterAction.Kind.MEDITATE),
		func():
			if not ui._refuse_if_poisoned():
				ui._submit(EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [individual]))
	)
	if kinds.has(EncounterAction.Kind.ABILITY):
		panel.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_ABILITY"),
			not manager.usable_abilities(individual).is_empty(),
			func(): show_abilities(individual, manager)
		)
	if kinds.has(EncounterAction.Kind.TALK):
		# Serene Waves widens Talk to the teammate.
		var talkable := manager.talk_targets(individual)
		panel.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_TALK"),
			not talkable.is_empty() and allowed.call(EncounterAction.Kind.TALK),
			func():
				_pick_target(
					individual,
					manager,
					EncounterAction.Kind.TALK,
					tr("UI_ENCOUNTER_ACTION_TALK"),
					talkable
				)
		)
	if kinds.has(EncounterAction.Kind.EXAMINE):
		panel.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_EXAMINE"),
			not foes.is_empty() and allowed.call(EncounterAction.Kind.EXAMINE),
			func():
				_pick_target(
					individual,
					manager,
					EncounterAction.Kind.EXAMINE,
					tr("UI_ENCOUNTER_ACTION_EXAMINE"),
					foes
				)
		)
	panel.add_bar_action(
		tr("UI_ENCOUNTER_ACTION_OBJECT"),
		not GameSession.inventory.is_empty() and allowed.call(EncounterAction.Kind.USE_OBJECT),
		func():
			if not ui._refuse_if_poisoned():
				show_objects(individual, manager)
	)
	# Actions a talent added; never available by default.
	if kinds.has(EncounterAction.Kind.FLEE):
		# Run Away takes no target: the character leaves, its teammate stays. Greyed when a talent charges
		# ETH for it that the character does not have (Slick Merchant).
		panel.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_FLEE"),
			(
				individual.eth >= manager.flee_cost(individual)
				and allowed.call(EncounterAction.Kind.FLEE)
			),
			func(): ui._submit(EncounterAction.of_kind(EncounterAction.Kind.FLEE))
		)
	if kinds.has(EncounterAction.Kind.STEAL):
		# Steal aims at a rival, like Examine.
		panel.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_STEAL"),
			not foes.is_empty() and allowed.call(EncounterAction.Kind.STEAL),
			func():
				_pick_target(
					individual,
					manager,
					EncounterAction.Kind.STEAL,
					tr("UI_ENCOUNTER_ACTION_STEAL"),
					foes
				)
		)

	if manager.sight.screen_troubled():
		panel.reverse_bar()
	var first := panel.first_enabled_bar_action()
	if first == null:
		# "If for some reason no action is available (not even Meditate), a '…' action is
		# added on top of the list" — passes the turn without losing your place in the
		# order.
		var pass_btn := panel.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_PASS"),
			true,
			func(): ui._submit(EncounterAction.of_kind(EncounterAction.Kind.PASS))
		)
		panel.move_bar_action_first(pass_btn)
		first = pass_btn
	panel.show_bar(true)
	first.grab_focus()  # the mockup frames "TALK": there is always a visible focus


## Picks the target of a non-combat action: immediate when there is only one, a choice
## otherwise. Used by Talk, Examine and Steal.
func _pick_target(
	individual: EncounterIndividual,
	manager: EncounterManager,
	kind: EncounterAction.Kind,
	title: String,
	targets: Array
) -> void:
	if targets.size() <= 1:
		ui._submit(EncounterAction.of_kind(kind, targets))
		return
	show_targets(
		title,
		targets,
		func(t): return EncounterAction.of_kind(kind, [t]),
		func(): show_actions(individual, manager)
	)


func show_abilities(individual: EncounterIndividual, manager: EncounterManager) -> void:
	panel.set_prompt(
		(
			tr("UI_ENCOUNTER_CHOOSE_ABILITY")
			% [individual.display_name(), individual.eth, individual.max_eth]
		)
	)
	panel.begin_submenu()
	_add_filters(individual, manager)
	var abilities := manager.encounter_abilities(individual)
	var shown := 0
	# Unaffordable abilities stay visible and greyed: the player should see what their ETH
	# is costing them, not infer it from a list that quietly shrinks.
	for a in abilities:
		var ability: AbilityData = a
		# Random and Variable count as the energy they take right now: the round's, or the user's
		# weakness. The label still says which kind they are.
		var energy := _energy_seen(ability, individual, manager)
		if not AbilityFilter.keeps(_filter, ability, energy):
			continue
		shown += 1
		# The mockup's "ability description text area": the description follows the focus.
		var btn := panel.add_described_option(
			ability_label(ability),
			ability_description(ability, energy),
			func(): _on_ability_chosen(individual, manager, ability)
		)
		panel.set_energy(btn, energy)
		OddityIcons.change_ability_icon(btn)
		btn.disabled = not manager.can_play(individual, ability)
	if shown == 0:
		panel.add_note(tr("UI_SORT_EMPTY"))
	if _filter != AbilityFilter.Filter.ALL:
		panel.add_option(
			tr("UI_SORT_RESET"),
			func(): _sort_abilities(AbilityFilter.Filter.ALL, individual, manager)
		)
	panel.add_option(tr("UI_ENCOUNTER_BACK"), func(): show_actions(individual, manager))
	# Every ability, the reset and Back: the longest the list gets.
	panel.finish_sorted_list(abilities.size() + 2)
	panel.focus_first_option()


## The ability's energy now, as far as the players can tell: a Variable one's is its user's
## weakness, and giving it would give that away while they cannot see it.
func _energy_seen(
	ability: AbilityData, individual: EncounterIndividual, manager: EncounterManager
) -> GameEnums.Energy:
	if ability.energy == GameEnums.Energy.VARIABLE and not ui._sees_weakness(individual):
		return GameEnums.Energy.NONE
	return manager.ability_energy(ability, individual)


## The sortings over the ability list.
func _add_filters(individual: EncounterIndividual, manager: EncounterManager) -> void:
	for key in AbilityFilter.LABELS:
		var filter: AbilityFilter.Filter = key
		var label := tr(AbilityFilter.LABELS[filter])
		panel.add_filter(
			label,
			AbilityFilter.ENERGIES.get(filter, GameEnums.Energy.NONE),
			tr("UI_SORT_BY") % label,
			filter == _filter,
			func(): _sort_abilities(filter, individual, manager)
		)


## Lists the abilities again under another sorting, the focus staying on the sortings.
func _sort_abilities(
	filter: AbilityFilter.Filter, individual: EncounterIndividual, manager: EncounterManager
) -> void:
	_filter = filter
	show_abilities(individual, manager)
	panel.focus_current_filter()


## The inventory, in an encounter. The target may be oneself or the teammate ("Use") or a
## rival ("Give"), so both sides are offered — unlike ability targeting.
func show_objects(individual: EncounterIndividual, manager: EncounterManager) -> void:
	panel.set_prompt(tr("UI_ENCOUNTER_CHOOSE_OBJECT") % individual.display_name())
	panel.begin_submenu()
	_list_inventory(func(id): _on_object_chosen(individual, manager, id))
	panel.add_option(tr("UI_ENCOUNTER_BACK"), func(): show_actions(individual, manager))
	panel.focus_first_option()


## One option per stack in the inventory, its description following the focus; `on_pick` is given
## the slug of the one pressed.
func _list_inventory(on_pick: Callable) -> void:
	for id in GameSession.inventory:
		var obj: ObjectData = GameData.object(id)
		if obj == null:
			continue  # an inventory slug with no ObjectData behind it; we do not invent one
		var object_id: StringName = id
		panel.add_described_option(
			"%s ×%d" % [tr(obj.name_key()), GameSession.inventory[id]],
			obj.description(),
			func(): on_pick.call(object_id)
		)


func _on_object_chosen(
	individual: EncounterIndividual, manager: EncounterManager, object_id: StringName
) -> void:
	var obj: ObjectData = GameData.object(object_id)
	_show_object_targets(individual, manager, obj)


## Where the object goes. The doc's rule is "Use if target is player character, Give if target is
## rival", and one list of names hid that choice: every option now says which it is. Characters
## come first — using it is the common case — and the description under the list says what each
## choice does.
func _show_object_targets(
	individual: EncounterIndividual, manager: EncounterManager, obj: ObjectData
) -> void:
	panel.set_prompt(tr("UI_ENCOUNTER_USE_OR_GIVE") % tr(obj.name_key()))
	panel.begin_submenu()
	var own_side: Array = [individual]
	for f in manager.allies_of(individual):
		if f != individual and not f.is_dissolved():
			own_side.append(f)
	var use_hint := obj.description()
	var give_hint := tr("UI_ENCOUNTER_GIVE_HINT")
	for t in own_side + manager.living_opponents(individual):
		var target: EncounterIndividual = t
		var giving := target.is_player != individual.is_player
		var verb := tr("UI_ENCOUNTER_GIVE_TO" if giving else "UI_ENCOUNTER_USE_ON")
		var btn := panel.add_option(
			verb % ui._target_label(target),
			func():
				var a := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [target])
				a.object_id = obj.id
				ui._submit(a)
		)
		# Nothing to give back to a character at full DEN, nor to cure without poison. A rival may
		# be given anything.
		var acts_here := (
			obj.effect in [GameEnums.ObjectEffect.HEAL_DEN, GameEnums.ObjectEffect.CURE_POISON]
		)
		btn.disabled = acts_here and not giving and not EncounterObjects.helps(obj, target)
		var hint := give_hint if giving else use_hint
		btn.focus_entered.connect(
			func():
				ui._highlight_target(target)
				panel.set_description(hint)
		)
		btn.mouse_entered.connect(
			func():
				ui._highlight_target(target)
				panel.set_description(hint)
		)
	panel.add_option(tr("UI_ENCOUNTER_BACK"), func(): show_objects(individual, manager))
	panel.focus_first_option()


## The ability's description, or "" while the .po files have none for it — most abilities have
## no text yet, and the description area then stays hidden rather than showing the raw key.
##
## A Random or Variable ability is explained whatever its text, since its label alone cannot say
## what the word means, nor which energy it takes this turn: `now` is that energy.
func ability_description(
	ability: AbilityData, now: GameEnums.Energy = GameEnums.Energy.NONE
) -> String:
	var text := tr(ability.desc_key())
	text = "" if text == ability.desc_key() else text
	var hint := ""
	if ability.energy == GameEnums.Energy.RANDOM:
		hint = tr("UI_ENERGY_RANDOM_HINT")
	elif ability.energy == GameEnums.Energy.VARIABLE:
		hint = tr("UI_ENERGY_VARIABLE_HINT")
	if hint == "":
		return text
	if now != GameEnums.Energy.NONE:
		hint += " " + tr("UI_ENERGY_NOW") % tr(_ENERGY_TERMS.get(now, "TERM_ENERGY_NONE"))
	return hint if text == "" else "%s\n%s" % [hint, text]


## The name of each energy the hint can show.
const _ENERGY_TERMS := {
	GameEnums.Energy.HEAT: "TERM_ENERGY_HEAT",
	GameEnums.Energy.FLUID: "TERM_ENERGY_FLUID",
	GameEnums.Energy.CRYSTAL: "TERM_ENERGY_CRYSTAL",
	GameEnums.Energy.ARCANE: "TERM_ENERGY_ARCANE",
	GameEnums.Energy.TOXIC: "TERM_ENERGY_TOXIC",
}


## The ability's name and everything it costs: ETH, an object, its only use.
func ability_label(ability: AbilityData) -> String:
	var name := tr(ability.name_key())
	# Energies with no icon are named in the label instead, so the energy is never a
	# mystery.
	if ability.energy == GameEnums.Energy.RANDOM:
		name += " " + tr("UI_ENERGY_RANDOM")
	elif ability.energy == GameEnums.Energy.VARIABLE:
		name += " " + tr("UI_ENERGY_VARIABLE")
	var costs: Array[String] = []
	if ability.eth_cost() > 0:
		costs.append("%s %d" % [tr("TERM_ETH"), ability.eth_cost()])
	if EffectCatalog.script_for(ability).picks_object():
		costs.append(tr("UI_ABILITY_COST_OBJECT"))
	if ability.single_use:
		costs.append(tr("UI_ABILITY_SINGLE_USE"))
	return name if costs.is_empty() else "%s — %s" % [name, " · ".join(costs)]


func _on_ability_chosen(
	individual: EncounterIndividual, manager: EncounterManager, ability: AbilityData
) -> void:
	var action := EncounterAction.use_ability(ability, [])
	if EffectCatalog.script_for(ability).picks_object():
		_show_sacrifice(individual, manager, action)
	else:
		_aim(individual, manager, action, func(): show_abilities(individual, manager))


## Altruism: "Destroys an item from inventory (user-picked)". The object comes first, then the
## target if there is a choice of one.
func _show_sacrifice(
	individual: EncounterIndividual, manager: EncounterManager, action: EncounterAction
) -> void:
	action.targets = []
	panel.set_prompt(tr("UI_ENCOUNTER_CHOOSE_SACRIFICE") % tr(action.ability.name_key()))
	panel.begin_submenu()
	var on_pick := func(id):
		action.object_id = id
		_aim(individual, manager, action, func(): _show_sacrifice(individual, manager, action))
	_list_inventory(on_pick)
	panel.add_option(tr("UI_ENCOUNTER_BACK"), func(): show_abilities(individual, manager))
	panel.focus_first_option()


## Asks for the ability's picks from number `pick` on, one at a time, then for its choice, then
## submits `action`, which collects the answers. What has a single answer is not asked: a single
## candidate takes the pick. `on_back` opens the question before again.
func _aim(
	individual: EncounterIndividual,
	manager: EncounterManager,
	action: EncounterAction,
	on_back: Callable,
	pick := 0
) -> void:
	var script := EffectCatalog.script_for(action.ability)
	var count: int = script.picks().size()
	while pick < count:
		var targets := manager.candidate_targets(individual, action.ability, pick)
		var taking := 1
		if script.distinct_picks():
			targets = targets.filter(func(t): return not action.targets.has(t))
			taking = count - pick
		if targets.size() > taking:
			_ask_target(individual, manager, action, on_back, pick, targets)
			return
		action.targets = action.targets + targets
		pick += taking
	_ask_choice(individual, manager, action, on_back)


## One pick of a target, with the count so far in the prompt when there are several (Thermal Beam)
## and the ability has no question of its own.
func _ask_target(
	individual: EncounterIndividual,
	manager: EncounterManager,
	action: EncounterAction,
	on_back: Callable,
	pick: int,
	targets: Array
) -> void:
	var script := EffectCatalog.script_for(action.ability)
	var name := tr(action.ability.name_key())
	var count: int = script.picks().size()
	var prompt := tr("UI_ENCOUNTER_CHOOSE_TARGET") % name
	if script.pick_prompt(pick) != "":
		prompt = tr(script.pick_prompt(pick)) % name
	elif count > 1:
		prompt = tr("UI_ENCOUNTER_PICK_COUNT") % [name, pick + 1, count]
	var chosen := action.targets
	var again := func():
		action.targets = chosen
		_ask_target(individual, manager, action, on_back, pick, targets)
	var on_pick := func(t):
		action.targets = chosen + [t]
		_aim(individual, manager, action, again, pick + 1)
	_show_target_list(prompt, targets, on_pick, on_back)
	if not chosen.is_empty():
		var names: Array = chosen.map(func(t): return t.display_name())
		panel.set_description(tr("UI_ENCOUNTER_PICKED_SO_FAR") % ", ".join(names))


## What the ability leaves to its user besides the targets ([method AbilityScript.choices]).
func _ask_choice(
	individual: EncounterIndividual,
	manager: EncounterManager,
	action: EncounterAction,
	on_back: Callable
) -> void:
	var script := EffectCatalog.script_for(action.ability)
	var ctx := manager._make_context(individual, action.ability, action.targets)
	var options: Array = script.choices(ctx)
	var take := func(option: Dictionary):
		action.choice = option.value
		ui._submit(action)
	if options.size() == 1:
		take.call(options[0])
		return
	if options.is_empty():
		ui._submit(action)
		return
	panel.set_prompt(script.choice_prompt(ctx))
	panel.begin_submenu()
	for o in options:
		var option: Dictionary = o
		var btn := panel.add_option(option.text, func(): take.call(option))
		panel.set_energy(btn, option.energy)
	panel.add_option(tr("UI_ENCOUNTER_BACK"), on_back)
	panel.focus_first_option()


## The generic targeting step. `make_action` builds the action for whichever target is
## picked; `on_back` reopens the menu it came from.
func show_targets(title: String, targets: Array, make_action: Callable, on_back: Callable) -> void:
	_show_target_list(
		tr("UI_ENCOUNTER_CHOOSE_TARGET") % title,
		targets,
		func(t): ui._submit(make_action.call(t)),
		on_back
	)


## One option per target under `prompt`; `on_pick` is given the one pressed.
func _show_target_list(
	prompt: String, targets: Array, on_pick: Callable, on_back: Callable
) -> void:
	panel.set_prompt(prompt)
	panel.begin_submenu()
	for t in targets:
		var target: EncounterIndividual = t
		var btn := panel.add_option(ui._target_label(target), func(): on_pick.call(target))
		# A restrained version of the mockup's highlight, which also calls for a bouncing
		# arrow and a slight zoom: the aimed-at rival's artwork brightens, and the turn
		# order picks it out.
		btn.focus_entered.connect(func(): ui._highlight_target(target))
		btn.mouse_entered.connect(func(): ui._highlight_target(target))
	panel.add_option(tr("UI_ENCOUNTER_BACK"), on_back)
	panel.focus_first_option()
