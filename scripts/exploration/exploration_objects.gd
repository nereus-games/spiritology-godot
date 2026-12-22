## Using inventory objects DURING EXPLORATION.
##
## Maps an [ObjectData]'s [enum GameEnums.ObjectEffect] onto [ExplorationContext]'s primitives,
## and consumes the object on success. Encounter-only effects, such as FLEE_ENCOUNTER, are not
## usable here.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`. References the GameData
## and GameSession autoloads — fine in game, but tests have to load them at runtime.
extends RefCounted

## What [method try_use] did.
enum Outcome { USED, REFUSED, FAILED }


static func usable_in_exploration(effect: int) -> bool:
	return (
		effect
		in [
			GameEnums.ObjectEffect.CURE_POISON,
			GameEnums.ObjectEffect.HEAL_DEN,
			GameEnums.ObjectEffect.AVOID_PURSUIT,
			GameEnums.ObjectEffect.DISGUISE,
		]
	)


## Why the player cannot use this object now, as a translation key, or "" when they can: exploration
## has no use for it, something holds them (keeping their balance on a narrow bridge takes all of
## them), or it would do nothing.
static func reason_unusable(object_id: StringName, ctx) -> String:
	var data: ObjectData = GameData.object(object_id)
	if data == null or not usable_in_exploration(data.effect):
		return "UI_OBJECTS_NOT_HERE"
	var held: String = ctx.held_reason()
	if held != "":
		return held
	match data.effect:
		GameEnums.ObjectEffect.HEAL_DEN when ctx.duo_at_full_den():
			return "UI_OBJECTS_DEN_FULL"
		GameEnums.ObjectEffect.CURE_POISON when not ctx.is_poisoned():
			return "UI_OBJECTS_NO_POISON"
	return ""


## The one way the player uses an object in exploration, from the action menu or the Objects
## screen: refused, with the warning, while the PSY ladder forbids objects (PSY above 40 and
## poisoned) or [method reason_unusable] has a reason; otherwise [method use_object]. The HUD banner
## says why, or what the object did.
static func try_use(object_id: StringName, ctx) -> Outcome:
	if ctx.poison_forbids_actions():
		ctx.refuse_poisoned_action()
		return Outcome.REFUSED
	var reason := reason_unusable(object_id, ctx)
	if reason != "":
		ctx.refuse(reason)
		return Outcome.REFUSED
	if not use_object(object_id, ctx):
		return Outcome.FAILED
	var object_name := TranslationServer.translate(GameData.object(object_id).name_key())
	ctx.announce("UI_OBJECTS_USED", [object_name, ctx.log.back()])
	return Outcome.USED


## Uses an object during exploration: applies its effect through `ctx` and consumes it only if
## the effect actually landed. Returns true on success.
static func use_object(object_id: StringName, ctx) -> bool:
	var data: ObjectData = GameData.object(object_id)
	if data == null or not GameSession.has_object(object_id):
		return false
	if not _apply(data, ctx):
		return false
	GameSession.consume_object(object_id)
	return true


static func _apply(data: ObjectData, ctx) -> bool:
	match data.effect:
		GameEnums.ObjectEffect.CURE_POISON:
			ctx.cure_poison()
			return true
		GameEnums.ObjectEffect.HEAL_DEN:
			ctx.heal_duo(data.heal_amount())
			return true
		GameEnums.ObjectEffect.AVOID_PURSUIT:
			ctx.avoid_pursuit(maxi(data.duration_moves, 1))
			return true
		GameEnums.ObjectEffect.DISGUISE:
			ctx.wear_costume(data.species_id, maxi(data.duration_moves, 1))
			return true
		_:
			return false
