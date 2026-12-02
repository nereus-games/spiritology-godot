## An effect paid for with an object: which one goes, and destroying it. Split from
## [EncounterContext].
##
## No `class_name`: reached by preload.
extends RefCounted


## The object the user would pay with, or &"" when it has none: a rival's own, first in its list,
## else a player character's, from the stack the players hold most of (the cheapest to lose; the
## doc says the user picks, and there is no menu for it yet), ties to the first slug.
static func object_to_destroy(ctx: EncounterContext) -> StringName:
	if not (ctx.user is EncounterIndividual):
		return &""
	if not ctx.user.is_player:
		return ctx.user.carried_objects[0] if not ctx.user.carried_objects.is_empty() else &""
	if not ctx.inventory_view.is_valid():
		return &""
	var owned: Dictionary = ctx.inventory_view.call()
	var best := &""
	var best_count := 0
	var slugs := owned.keys()
	slugs.sort()
	for id in slugs:
		var spent := ctx.destroyed_objects.count(id)
		if int(owned[id]) - spent > best_count:
			best = id
			best_count = int(owned[id]) - spent
	return best


## Destroys the object [method object_to_destroy] names: off a rival, now; out of the players'
## inventory once the effect is over. Returns its slug, &"" when there was none.
static func destroy_object(ctx: EncounterContext) -> StringName:
	var id := object_to_destroy(ctx)
	if id == &"":
		return id
	if ctx.user.is_player:
		ctx.destroyed_objects.append(id)
	else:
		ctx.user.carried_objects.erase(id)  # erases the first one only
	return id


## The displayed name of an object slug, by the key its [ObjectData] derives it from.
static func object_name(object_id: StringName) -> String:
	return String(TranslationServer.translate("OBJECT_%s_NAME" % GameEnums.key_token(object_id)))
