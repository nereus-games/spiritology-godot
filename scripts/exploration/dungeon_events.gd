## A dungeon's scripted events: something that happens once per game, set off by walking.
##
## Level design marks the trigger on the map as a zone tagged `event_area`, naming the event and
## the steps it waits for:
##
## ```
## [zones]
## event_area tags=event_area custom.event=shadako_gives_encyclopaedia custom.event_steps=4 …
## ```
##
## and says what the event does in the dungeon's `rules.cfg`, one section per event:
##
## ```
## [event.shadako_gives_encyclopaedia]
## gives="encyclopaedia"                         ; a key item (GameSession.key_items)
## message="EVENT_SHADAKO_GIVES_ENCYCLOPAEDIA"   ; a translation key, shown on the HUD's banner
## ```
##
## The reading of "after N steps taken from the area": counting starts on the step that first
## enters the area, which is step 0, and the event happens on the Nth step after it, wherever the
## player has gone meanwhile. A step is a move to another tile: turning on the spot is a turn of the
## map but not a step. `event_steps` 0, or absent, fires on entering the area. Leaving the dungeon
## before the count is reached starts it over on the next visit.
##
## An event happens once per game ([member GameSession.fired_events]). One that would give a key
## item the duo already holds does not happen at all, and stays unfired: a game saved before the
## encyclopaedia was an item has it already, and Shadako has nothing to give.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

## The tag a zone carries to be an event's trigger.
const TAG := "event_area"

var _dungeon
var _rules: Dictionary = {}
## One per area: {event: StringName, steps: int, tiles: Dictionary, counting: bool, count: int}.
var _areas: Array[Dictionary] = []
var _last_tile = null


## The events of `plan` (a dungeon's map files), run in `dungeon`. A null plan has none.
func _init(plan, dungeon) -> void:
	_dungeon = dungeon
	if plan == null:
		return
	_rules = plan.rules
	for area in areas_of(plan):
		_areas.append(area)


## The event areas of `plan`, sorted by event id: one entry per zone tagged [constant TAG] that
## names an event.
static func areas_of(plan) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var names: Array = plan.zones.keys()
	names.sort()
	for name in names:
		var zone: Dictionary = plan.zones[name]
		if not zone["tags"].has(TAG):
			continue
		var event := StringName(str(zone["props"].get("custom.event", "")))
		if event == &"":
			continue
		var steps := str(zone["props"].get("custom.event_steps", "0"))
		(
			out
			. append(
				{
					"event": event,
					"steps": steps.to_int() if steps.is_valid_int() else 0,
					"tiles": zone["tiles"],
					"counting": false,
					"count": 0,
				}
			)
		)
	return out


## What `rules.cfg` says event `id` does, or an empty Dictionary when it says nothing.
static func definition(rules: Dictionary, id: StringName) -> Dictionary:
	return rules.get("event.%s" % id, {})


func has_events() -> bool:
	return not _areas.is_empty()


## Where the player stands as the visit starts: the first step is a move away from it. Starting on
## an area counts as having entered it.
func begin(start: Vector3i) -> void:
	_last_tile = start
	for area in _areas:
		if area.tiles.has(start):
			area.counting = true


## Called on every exploration turn with the player's tile. Returns the events that happened.
func on_turn(player_tile: Vector3i) -> Array[StringName]:
	var fired: Array[StringName] = []
	var moved: bool = _last_tile == null or _last_tile != player_tile
	_last_tile = player_tile
	if not moved:
		return fired
	for area in _areas:
		if GameSession.fired_events.has(String(area.event)):
			continue
		if area.counting:
			area.count += 1
		elif area.tiles.has(player_tile):
			area.counting = true
			area.count = 0
		if area.counting and area.count >= area.steps and fire(area.event):
			fired.append(area.event)
	return fired


## Makes event `id` happen now, if it may: gives what it gives, shows its message, and marks it
## as having happened. False when it had happened already, or would give nothing new.
func fire(id: StringName) -> bool:
	if GameSession.fired_events.has(String(id)):
		return false
	var def := definition(_rules, id)
	var gives := StringName(str(def.get("gives", "")))
	if gives != &"" and GameSession.has_key_item(gives):
		return false
	if gives != &"":
		GameSession.give_key_item(gives)
	GameSession.fired_events[String(id)] = true
	var message := str(def.get("message", ""))
	if message != "" and _dungeon != null:
		_dungeon.post_message(TranslationServer.translate(message))
	return true
