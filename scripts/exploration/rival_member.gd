## One individual of a rival group on the map: its variety, and its DEN and ETH.
##
## A silhouette in exploration stands for a GROUP, whose members appear together in the
## encounter and need not be alike — each has its own variety, its own maximum DEN and ETH.
## Their current values are what the map and the encounters hand back and forth: damage taken
## from a fall is still there in the encounter, and damage taken in an encounter is still there
## on the map afterwards.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const Mood := preload("res://scripts/moods/mood.gd")

var species_id: StringName
var max_den: int
var den: int
var max_eth: int
var eth: int
## The objects it carries, decided when it is spawned (see `RivalSpawner.roll_objects`). They ride
## into every encounter through [method encounter_state]; a stolen one leaves the list.
var objects: Array[StringName] = []
## Whether an Examine has revealed [member objects]. Kept on the map, so that a rival examined
## in one encounter is still read in the next.
var objects_known := false
## Whether it is its species' Forlorn variant. Set once, when the group is composed.
var forlorn := false
## Its mood, on the map as in its encounters. The spawner gives it the dungeon's; until then, its
## species' default.
var mood: Mood = null


func _init(p_species_id: StringName = &"", p_max_den: int = 0, p_max_eth: int = 0) -> void:
	species_id = p_species_id
	max_den = p_max_den
	den = p_max_den
	max_eth = p_max_eth
	eth = p_max_eth
	mood = Mood.starting(species())


func species() -> SpeciesData:
	var path := Mood.SPECIES_PATH % species_id
	return load(path) as SpeciesData if ResourceLoader.exists(path) else null


## Turns this individual into its species' Forlorn variant: its maximums grow by the Forlorn
## factors in [BalanceData], and what it has now with them.
func make_forlorn() -> void:
	if forlorn:
		return
	forlorn = true
	var balance := BalanceData.current()
	max_den = roundi(max_den * balance.forlorn_den_factor)
	den = max_den
	max_eth = roundi(max_eth * balance.forlorn_eth_factor)
	eth = max_eth


func is_dissolved() -> bool:
	return den <= 0


## The state an encounter starts this individual from — the `rival_states` entry
## [method TransitionManager.open_encounter] takes.
func encounter_state() -> Dictionary:
	var state := {"den": den, "max_den": max_den, "eth": eth, "max_eth": max_eth, "mood": mood}
	if forlorn:
		state["forlorn"] = true
	if not objects.is_empty():
		state["objects"] = objects.duplicate()
		state["objects_known"] = objects_known
	return state


## Takes back the DEN and ETH an encounter left this individual with — one entry of
## [method EncounterManager.rival_report].
func take_encounter_state(entry: Dictionary) -> void:
	den = clampi(int(entry.get("den", den)), 0, max_den)
	eth = clampi(int(entry.get("eth", eth)), 0, max_eth)
	if entry.has("objects"):
		objects.clear()
		for id in entry["objects"]:
			objects.append(StringName(id))
		objects_known = bool(entry.get("objects_known", objects_known))
