## What the sheets leave to the ability's user besides its targets: a weakness among a few, a place
## in next turn's order, what to demand of a rival. An ability lists its options
## ([method AbilityScript.choices]); the menu shows them and puts the pick in
## [member EncounterAction.choice]; the ability reads it back with [method taken].
##
## Listing options never touches the encounter's dice: the menu does it as often as the player
## opens the list.
##
## Static functions taking the ability's own context, as in `one_off_rules.gd`.
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const AbilityScript := preload("res://scripts/encounter/effects/ability_script.gd")
const EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


## Whom the ability may be aimed at: see [method EncounterManager.candidate_targets].
static func candidates(m, individual, ability: AbilityData, pick: int) -> Array:
	var allies: Array = m.allies_of(individual).filter(
		func(f): return f != individual and not f.is_dissolved()
	)
	var foes: Array = m.living_opponents(individual)
	var script := EffectCatalog.script_for(ability)
	var pool: Array = []
	match script.targeting() if pick < 0 else script.picks()[pick]:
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
			pool = foes if m.is_offensive(ability) else [individual]
	var ctx: EncounterContext = m._make_context(individual, ability, [])
	return pool.filter(func(f): return script.can_target(ctx, f))


## What the option of keeping the current weakness stands for.
const KEEP := &"keep"


## One option: what the ability is handed back, what the player reads, and the energy it is about.
static func option(value, text: String, energy := GameEnums.Energy.NONE) -> Dictionary:
	return {"value": value, "text": text, "energy": energy}


## The option the user took. Without one, or with one that is not offered, `preferred` if it is
## given, else one at random: that is how rivals and the automatic agent choose. Null when there is
## nothing to choose from.
static func taken(ctx: EncounterContext, options: Array, preferred = null):
	for o in options:
		if is_same(o.value, ctx.choice):
			return ctx.choice
	if preferred != null or options.is_empty():
		return preferred
	return ctx.random_of(options).value


## `count` weaknesses "randomly preselected", none of them the one `target` exposes now. They come
## from [member EncounterContext.choice_seed] alone: the same whenever the list is opened again in
## the turn, and whatever other list was opened before. When the user's side cannot see that
## weakness, it may be among them: leaving it out would give it away.
static func new_weaknesses(ctx: EncounterContext, target, count: int) -> Array:
	var dice := RandomNumberGenerator.new()
	dice.seed = ctx.choice_seed
	var pool := GameEnums.ELEMENTS.duplicate()
	if sees_weakness(ctx, target):
		pool.erase(ctx.weakness_of(target))
	var out: Array = []
	while out.size() < count and not pool.is_empty():
		out.append(weakness(ctx, pool.pop_at(dice.randi_range(0, pool.size() - 1))))
	return out


static func weakness(ctx: EncounterContext, energy: GameEnums.Energy) -> Dictionary:
	return option(energy, tr_key("UI_CHOICE_WEAKNESS") % ctx._energy_name(energy), energy)


## The option of leaving `target`'s weakness as it is, not named when the user's side cannot see it.
static func same_weakness(ctx: EncounterContext, target) -> Dictionary:
	if not sees_weakness(ctx, target):
		return option(KEEP, tr_key("UI_CHOICE_KEEP_WEAKNESS_UNSEEN"))
	var energy := ctx.weakness_of(target)
	return option(KEEP, tr_key("UI_CHOICE_KEEP_WEAKNESS") % ctx._energy_name(energy), energy)


## Whether the user's side sees `target`'s weakness (`encounter_sight.gd`).
static func sees_weakness(ctx: EncounterContext, target) -> bool:
	return ctx.sight.sees_weakness(ctx.user.is_player, target, ctx.weakness_of(target))


## A menu question about `who`, whose key takes the ability's name, then the individual's.
static func prompt(ctx: EncounterContext, key: String, who) -> String:
	return tr_key(key) % [tr_key(ctx.ability.name_key()), who.display_name()]


## The two individuals an ability such as Dark Gambit is aimed at: those picked, any missing one
## being drawn among everyone else standing. Fewer when there are not enough.
static func pair(ctx: EncounterContext) -> Array:
	var standing := ctx.all_individuals.filter(func(f): return not f.is_dissolved())
	var out: Array = []
	for t in ctx.targets:
		if standing.has(t) and not out.has(t) and out.size() < 2:
			out.append(t)
	while out.size() < mini(2, standing.size()):
		out.append(ctx.random_of(standing.filter(func(f): return not out.has(f))))
	return out


static func tr_key(key: String) -> String:
	return String(TranslationServer.translate(key))
