## The whole mechanic of ONE ability.
##
## Every ability has its own script in `effects/abilities/<id>.gd`, with its mechanic
## quoted from the design doc in the docstring. An implemented one overrides
## [method execute] with that mechanic — usually conditional on targets, weaknesses, turn
## order or the UI — composing [AbilityEffect] bricks or calling [EncounterContext]
## directly.
##
## Until it is written, the default below stands in: run the generic effects derived from
## the ability's tags. That is a scaffold, not the mechanic, and a script still carrying
## `# @unimplemented` on its first line is one of those.
extends RefCounted

const _EffectCatalog := preload("res://scripts/encounter/effects/effect_catalog.gd")
const _EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")

## Whom the player picks when choosing the ability — see [method targeting].
enum Targeting {
	## No choice at all: the ability finds its own targets, or has none (Sneak Attack hits the
	## last rival in the turn order, Self-Demand acts on its user).
	AUTO,
	## One rival.
	RIVAL,
	## The user or one of its teammates ("in-team target").
	TEAM,
	## One of the user's teammates, never the user itself ("teammate target").
	TEAMMATE,
	## Anyone but the user ("target different from user").
	OTHER,
	## Anyone standing, the user included.
	ANYONE,
	## The scaffold of an ability whose mechanic is not written yet: rivals if its tags look
	## offensive, otherwise itself. See [method EncounterManager.candidate_targets].
	TAGS,
}


## Whom the menu asks the player to pick, read by [method EncounterManager.candidate_targets]
## and so shared by the menu and the automatic agents. Every implemented ability says it
## explicitly — `targeting_check.gd` holds them to it — because the tags only guess: a
## damaging ability is not necessarily aimed.
func targeting() -> Targeting:
	return Targeting.TAGS


## Override for an ability the doc forbids on some of the targets [method targeting] gives it
## (Self-Denial, for a while, on one it was already used on). Those are not offered to the player
## nor to the agents. An ability that may be left with no target says so in [method is_usable].
func can_target(_ctx: _EncounterContext, _target) -> bool:
	return true


## How many picks the player makes, repeats allowed — Thermal Beam's three. The menu asks for them
## one at a time; with a single candidate it asks nothing and aims every pick at it.
func target_count() -> int:
	return 1


## The player's picks, one entry each, in the order the menu asks for them: [method target_count]
## times [method targeting] unless overridden. Overridden when they are not all alike (Gaslighting),
## or when only the player picks (Dark Gambit): the automatic agents name one target at most, by
## [method targeting], and the ability finds the others itself.
func picks() -> Array:
	var out: Array = []
	if targeting() != Targeting.AUTO:
		out.resize(target_count())
		out.fill(targeting())
	return out


## Whether the picks are different individuals, in no particular order. With no more candidates
## than picks, the menu takes them all without asking.
func distinct_picks() -> bool:
	return false


## The menu's question for pick number `pick`, from 0: a translation key taking the ability's name,
## or "" for the general one.
func pick_prompt(_pick: int) -> String:
	return ""


## Whether the ability takes its own user out of the encounter — Ghosting, Opening up Closing.
## Read by [AutoAgent], which is not meant to leave on its own; the effect itself still goes
## through [method EncounterContext.flee].
func takes_user_away() -> bool:
	return false


## Whether a player character picks an object of the inventory when choosing the ability — Altruism.
## The menu asks for it and puts it in [member EncounterAction.object_id]. Rivals and the automatic
## agent pick none, and the ability then follows its own rule.
func picks_object() -> bool:
	return false


## What the user chooses besides the targets, as the options of `ability_choices.gd`; none by
## default. The menu asks for it last, so `ctx` has its targets, and puts the pick in
## [member EncounterAction.choice]. It lists them more than once: nothing here may draw from
## `ctx.rng`. [method execute] reads the pick with `AbilityChoices.taken`, which also covers an
## ability played with none.
func choices(_ctx: _EncounterContext) -> Array:
	return []


## The question those options answer, already translated.
func choice_prompt(_ctx: _EncounterContext) -> String:
	return ""


## Override for an ability that REACTS: one whose [method execute] calls
## [method EncounterContext.watch_reactions], and which is then asked about everything that
## happens until its user's next turn, or for as long as the call says.
##
## `ctx` is the ability's own context, its user being the one who used the ability and its
## targets the individual who acted; `event` says what happened — see the event class's
## questions. Nothing is required of it: most events do not concern the ability, and it simply
## returns.
##
## A reaction cannot set off further reactions through the damage it deals.
func react(_ctx: _EncounterContext, _event) -> void:
	pass


## Override for an ability the doc makes usable only under a condition ("usable only if…").
## `ctx` is the one the ability would run in, so the condition may ask the encounter history. The
## menu greys the ability out, and [AutoAgent] leaves it alone, while this is false.
func is_usable(_ctx: _EncounterContext) -> bool:
	return true


## Override for an ability that RECURS: one whose [method execute] calls
## `OneOffs.recur_each_turn` (`one_off_rules.gd`) on its target. This runs at the start of each
## of the bearer's turns, for as long as the effect lasts. `ctx` is the ability's own context, its
## user being whoever applied it and its only target the bearer. Like a reaction, it cannot set
## off reactions through the damage it deals.
func recur(_ctx: _EncounterContext) -> void:
	pass


## Override for an ability whose effect only starts "next turn": one whose [method execute] calls
## `OneOffs.at_next_turn` (`one_off_rules.gd`). This runs once, as the next round begins. `ctx` is
## the ability's own context, its targets those the call named that are still there; `kept` is
## whatever the call was given to keep.
func next_turn(_ctx: _EncounterContext, _kept) -> void:
	pass


## Override for a recurring ability that the bearer can shake off by Meditating: undo whatever
## else the ability left on it (through `ctx`, as in [method recur]) and return true. Returning
## false, as the default does, leaves the effect running.
func on_meditated(_ctx: _EncounterContext) -> bool:
	return false


## Override with the ability's real mechanic.
func execute(ctx: _EncounterContext) -> void:
	for effect in _EffectCatalog.tag_effects(ctx.ability.tags):
		effect.execute(ctx)
