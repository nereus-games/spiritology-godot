## Saving and loading, as JSON (autoload `SaveSystem`).
##
## Serialises [GameSession] — what a playthrough accumulates — and never [GameData], which
## is static and reloaded from the .tres files at boot.
extends Node

const SAVE_PATH := "user://spiritology_save.json"
const SAVE_VERSION := 1

## Where the game is saved. A check points it elsewhere, so that it never touches the player's
## save.
var save_path := SAVE_PATH


## Writes the current session to disk. Returns OK or an error code.
func save_game() -> Error:
	var payload := {
		"version": SAVE_VERSION,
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
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_error("[SaveSystem] cannot write: %s" % FileAccess.get_open_error())
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(payload, "\t"))
	return OK


## Reloads the session from disk. True if a save was actually loaded.
func load_game() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		push_error("[SaveSystem] cannot read: %s" % FileAccess.get_open_error())
		return false
	var data: Variant = JSON.parse_string(file.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("[SaveSystem] corrupt save file.")
		return false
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


func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func delete_save() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)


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
