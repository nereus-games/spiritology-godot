## Saving and loading, as JSON (autoload `SaveSystem`).
##
## Serialises [GameSession] — what a playthrough accumulates — and never [GameData], which
## is static and reloaded from the .tres files at boot.
##
## Seven slots (design doc, "Save"): three whose games share one encyclopaedia, three that each keep
## their own, and the autosave, written each time the duo comes out of a dungeon. The autosave
## belongs to the group of the game it holds ([member GameSession.save_group]). The shared
## encyclopaedia has a file of its own, which every game of that group writes and reads.
extends Node

const SAVE_PATH := "user://spiritology_save.json"
const SAVE_VERSION := 1

const AUTOSAVE := &"autosave"
const GROUP_SHARED := &"shared"
const GROUP_SEPARATE := &"separate"
## A game not yet in either group: no game shared an encyclopaedia when it began, and it has not
## been saved by hand since.
const GROUP_NONE := &""
const SLOTS_PER_GROUP := 3
## What the games that share an encyclopaedia share: the pages, and what each has already given by
## examining decor, which is capped per species.
const SHARED_KEYS: Array[String] = ["encyclopaedia", "exploration_examine_ifp"]

## Where the autosave is written, the other files beside it ([method path_of]). A check points it
## elsewhere, so that it never touches the player's saves.
var save_path := SAVE_PATH


## The three slots of a group: `shared_1` to `shared_3`, `separate_1` to `separate_3`.
func slots_of(group: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for i in range(1, SLOTS_PER_GROUP + 1):
		out.append(StringName("%s_%d" % [group, i]))
	return out


## The group a slot belongs to; the autosave's own is that of the game it holds
## ([method summary]).
func group_of(slot: StringName) -> StringName:
	for group in [GROUP_SHARED, GROUP_SEPARATE]:
		if slots_of(group).has(slot):
			return group
	return GROUP_NONE


func path_of(slot: StringName) -> String:
	return save_path if slot == AUTOSAVE else _beside(slot)


## The one encyclopaedia of the games that share it.
func shared_encyclopaedia_path() -> String:
	return _beside(&"shared_encyclopaedia")


func _beside(suffix: StringName) -> String:
	return "%s_%s.%s" % [save_path.get_basename(), suffix, save_path.get_extension()]


## Whether the game being played may go into `slot`: a game stays in its group, since the other one
## has another encyclopaedia. One in neither yet may go to either, unless games share an
## encyclopaedia already, which its own would replace. Never the autosave, which writes itself.
func can_save_to(slot: StringName) -> bool:
	var group := group_of(slot)
	if group == GROUP_NONE:
		return false
	if GameSession.save_group == GROUP_NONE:
		return group == GROUP_SEPARATE or not has_shared_game()
	return GameSession.save_group == group


## Saves the game being played into a slot the player chose, which settles its group. The autosave
## follows, so that it holds this game, in this group, too.
func save_to(slot: StringName) -> Error:
	if not can_save_to(slot):
		return ERR_INVALID_PARAMETER
	var group_before := GameSession.save_group
	GameSession.save_group = group_of(slot)
	var error := save_game(slot)
	if error != OK:
		GameSession.save_group = group_before
		return error
	return save_game()


## Writes the current session to disk. Returns OK or an error code.
func save_game(slot: StringName = AUTOSAVE) -> Error:
	var payload := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"group": String(GameSession.save_group),
		"main_character": String(GameSession.main_character),
		"teammate": String(GameSession.teammate),
		"player_name": GameSession.player_name,
		"psy_score": GameSession.psy_score,
		"fde_count": GameSession.fde_count,
		# Pages, fragments and revealed abilities, main and Forlorn.
		"encyclopaedia": GameSession.encyclopaedia.to_dict(),
		# IFP earned per species by examining decor and ground, capped at 15.
		"exploration_examine_ifp": _stringify_keys(GameSession.exploration_examine_ifp),
		"dungeon_states": GameSession.dungeon_states,
		"unlocked_dungeons": GameSession.unlocked_dungeons,
		"key_items": GameSession.key_items,
		"fired_events": GameSession.fired_events,
		# Inventory: slugs as String, since JSON keys can only be strings.
		"inventory": _stringify_keys(GameSession.inventory),
		# The duo's persistent DEN/ETH, per party slot.
		"party_den":
		{
			"main": GameSession.get_den(GameSession.PartySlot.MAIN),
			"teammate": GameSession.get_den(GameSession.PartySlot.TEAMMATE),
		},
		"party_eth":
		{
			"main": GameSession.get_eth(GameSession.PartySlot.MAIN),
			"teammate": GameSession.get_eth(GameSession.PartySlot.TEAMMATE),
		},
	}
	# The slot keeps a copy of the shared encyclopaedia, which serves if the shared file is lost.
	if GameSession.save_group == GROUP_SHARED:
		var shared := {"version": SAVE_VERSION}
		for key in SHARED_KEYS:
			shared[key] = payload[key]
		var error := _write(shared_encyclopaedia_path(), shared)
		if error != OK:
			return error
	return _write(path_of(slot), payload)


func _write(path: String, payload: Dictionary) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("[SaveSystem] cannot write: %s" % FileAccess.get_open_error())
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(payload, "\t"))
	return OK


## The save at `path`, or an empty dictionary when there is none that can be read.
func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("[SaveSystem] cannot read: %s" % FileAccess.get_open_error())
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("[SaveSystem] corrupt save file: %s" % path)
		return {}
	return data


## What the slots screen says of a save: its duo, when it was made (0 for a save from before the
## slots), its group. Empty for a slot with no save that can be read.
func summary(slot: StringName) -> Dictionary:
	var data := _read(path_of(slot))
	if data.is_empty():
		return {}
	return {
		"main_character": StringName(data.get("main_character", "")),
		"teammate": StringName(data.get("teammate", "")),
		"saved_at": int(data.get("saved_at", 0)),
		"group": group_of(slot) if slot != AUTOSAVE else _group(data),
	}


static func _group(data: Dictionary) -> StringName:
	var group := StringName(str(data.get("group", "")))
	return group if group in [GROUP_SHARED, GROUP_SEPARATE] else GROUP_NONE


## Whether a game shares its encyclopaedia: a new one is then asked whether to join.
func has_shared_game() -> bool:
	return slots_of(GROUP_SHARED).any(has_save)


## The shared encyclopaedia's file or, should it be lost, the copy kept by the latest game to share
## it.
func _shared_record() -> Dictionary:
	var shared := _read(shared_encyclopaedia_path())
	if not shared.is_empty():
		return shared
	for slot in slots_of(GROUP_SHARED):
		var data := _read(path_of(slot))
		if float(data.get("saved_at", 0)) >= float(shared.get("saved_at", 0)):
			shared = data
	return shared


## Brings the shared encyclopaedia into the session, for a new game that joins that group. Before
## its characters are set, whose own pages add to it.
func load_shared_encyclopaedia() -> void:
	var shared := _shared_record()
	GameSession.encyclopaedia.from_dict(_dict(shared, "encyclopaedia"))
	GameSession.exploration_examine_ifp = _intify_values(_dict(shared, "exploration_examine_ifp"))


## Reloads the session from disk. True if a save was actually loaded.
func load_game(slot: StringName = AUTOSAVE) -> bool:
	var data := _read(path_of(slot))
	if data.is_empty():
		return false
	GameSession.save_group = group_of(slot) if slot != AUTOSAVE else _group(data)
	# The games that share an encyclopaedia read it as the last of them left it.
	if GameSession.save_group == GROUP_SHARED:
		var shared := _shared_record()
		for key in SHARED_KEYS:
			data[key] = shared.get(key, data.get(key, {}))
	# TODO: migrate when data["version"] < SAVE_VERSION.
	GameSession.main_character = StringName(data.get("main_character", ""))
	GameSession.teammate = StringName(data.get("teammate", ""))
	GameSession.player_name = data.get("player_name", "")
	GameSession.psy_score = int(data.get("psy_score", 0))
	GameSession.fde_count = int(data.get("fde_count", 0))
	# After the two characters above, whose setters grant the starting fragments: a saved page
	# replaces that grant rather than adding to it.
	if data.has("encyclopaedia"):
		GameSession.encyclopaedia.from_dict(_dict(data, "encyclopaedia"))
	else:
		# A save from before pages existed: species -> IFP only.
		GameSession.encyclopaedia.from_legacy_ifp(_dict(data, "encyclopaedia_ifp"))
		GameSession.encyclopaedia.grant_starting_duo(
			GameSession.main_character, GameSession.teammate
		)
	# Tolerant of a missing key, so that older saves still load.
	GameSession.exploration_examine_ifp = _intify_values(_dict(data, "exploration_examine_ifp"))
	GameSession.dungeon_states = _dict(data, "dungeon_states")
	GameSession.unlocked_dungeons = _dict(data, "unlocked_dungeons")
	# A save from before key items existed: the game was played with the encyclopaedia in hand,
	# and keeps it.
	if data.has("key_items"):
		GameSession.key_items = _dict(data, "key_items")
	else:
		GameSession.key_items = {String(GameSession.KEY_ITEM_ENCYCLOPAEDIA): true}
	GameSession.fired_events = _dict(data, "fired_events")
	# Keys back to StringName, quantities back to int.
	GameSession.inventory = _intify_values(_dict(data, "inventory"))
	# Falls back to full DEN/ETH when the key is missing.
	var den := _dict(data, "party_den")
	GameSession.set_den(GameSession.PartySlot.MAIN, int(den.get("main", GameSession.MAX_DEN)))
	GameSession.set_den(
		GameSession.PartySlot.TEAMMATE, int(den.get("teammate", GameSession.MAX_DEN))
	)
	var eth := _dict(data, "party_eth")
	GameSession.set_eth(GameSession.PartySlot.MAIN, int(eth.get("main", GameSession.MAX_ETH)))
	GameSession.set_eth(
		GameSession.PartySlot.TEAMMATE, int(eth.get("teammate", GameSession.MAX_ETH))
	)
	return true


## `data[key]` when it is a dictionary, else an empty one: a save edited by hand, or written by a
## version that stored something else there, loses that part rather than stopping the load
## half-way through, the session half restored.
static func _dict(data: Dictionary, key: String) -> Dictionary:
	var value: Variant = data.get(key, {})
	return value if typeof(value) == TYPE_DICTIONARY else {}


func has_save(slot: StringName = AUTOSAVE) -> bool:
	return FileAccess.file_exists(path_of(slot))


## Whether any slot holds a game.
func has_any_save() -> bool:
	return has_save() or has_shared_game() or slots_of(GROUP_SEPARATE).any(has_save)


func delete_save(slot: StringName = AUTOSAVE) -> void:
	_remove(path_of(slot))


## Every slot, and the shared encyclopaedia.
func delete_all() -> void:
	for slot in [AUTOSAVE] + slots_of(GROUP_SHARED) + slots_of(GROUP_SEPARATE):
		delete_save(slot)
	_remove(shared_encyclopaedia_path())


static func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


## JSON only accepts String keys.
func _stringify_keys(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[String(k)] = d[k]
	return out


## JSON reads numbers back as float; these counts are integers.
func _intify_values(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[StringName(k)] = int(d[k])
	return out
