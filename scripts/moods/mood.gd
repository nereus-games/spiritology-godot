## A rival individual's mood (design doc, "Moods + Behaviours"): two axes and the adjective they
## make. Everything a rival decides from its mood reads the ADJECTIVE; the axes' values only shade
## it, and the player never sees them.
##
## - listening (FR écoute), from closed to open: rises with forms of empathy, falls with suffering;
## - drive (FR élan), from withdrawal to advance: rises with the upper hand, falls when badly hurt.
##
## Both go from -[member BalanceData.mood_axis_max] to +[member BalanceData.mood_axis_max], in three
## ranges split at [member BalanceData.mood_range_from].
##
## The mood belongs to the individual, not to one encounter: it lives on `rival_member.gd` on the
## map, and the encounter changes that same object. What the player characters LOOK like is a layer
## of its own ([method see]), so that putting on or losing a costume shifts the mood without
## touching what the individual has lived through.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const Mood := preload("res://scripts/moods/mood.gd")

enum Adjective { SHY, SERENE, CURIOUS, CAUTIOUS, INDIFFERENT, CONCERNED, FEARFUL, WARY, HOSTILE }

## [listening range][drive range], each from its lowest.
const ADJECTIVES := [
	[Adjective.FEARFUL, Adjective.WARY, Adjective.HOSTILE],
	[Adjective.CAUTIOUS, Adjective.INDIFFERENT, Adjective.CONCERNED],
	[Adjective.SHY, Adjective.SERENE, Adjective.CURIOUS],
]

const SPECIES_PATH := "res://data/species/%s.tres"

## Effective values, the appearance layer included, always within the axes. Read-only from outside:
## [method shift] and [method see] move them.
var listening: int:
	get:
		return _clamped(_base.x + _seen.x)
var drive: int:
	get:
		return _clamped(_base.y + _seen.y)

## A locked mood never moves: an aggressive rival is hostile, at both ends of its axes.
var locked := false
## Whether one of the player characters has an appearance this individual shuns.
var afraid := false
## The two DEN thresholds of the doc happen once each: under half, under a quarter.
var under_half := false
var under_quarter := false

## (listening, drive): what the individual starts from and has lived through...
var _base := Vector2i.ZERO
## ...and what the player characters' appearance adds to it.
var _seen := Vector2i.ZERO


func _init(p_listening := 0, p_drive := 0) -> void:
	_base = Vector2i(_clamped(p_listening), _clamped(p_drive))


## The mood an individual of `species` spawns with, before it has seen the duo: its species'
## default, the dungeon's mood (`dungeon`, listening then drive) and the PSY score's.
static func starting(species: SpeciesData, dungeon := Vector2i.ZERO, psy := 0) -> Mood:
	var start := dungeon
	if species != null:
		start += Vector2i(species.default_listening, species.default_drive)
	var balance := BalanceData.current()
	if balance.psy_above(psy, 1):
		start.x += balance.mood_psy_listening
	return Mood.new(start.x, start.y)


## The mood of an aggressive rival: hostile, whatever happens.
static func aggressive() -> Mood:
	var limit := BalanceData.current().mood_axis_max
	var mood := Mood.new(-limit, limit)
	mood.locked = true
	return mood


## What an individual of `species` makes of the duo's looks: `appearances` are the species they look
## like, their own or their costume's. Replaces what an earlier look had added. Shunned, it draws
## back; its own species' COSTUME (`costume`, "" without one) opens it up. A character that simply
## IS of its species does nothing: the doc speaks of the costume alone.
func see(species: SpeciesData, appearances: Array, costume := &"") -> void:
	_seen = Vector2i.ZERO
	afraid = false
	if locked or species == null:
		return
	var balance := BalanceData.current()
	for look in appearances:
		if shuns(species.id, look):
			afraid = true
	if afraid:
		_seen.y += balance.mood_shunned_drive
	if costume != &"" and costume == species.id:
		_seen.x += balance.mood_costume_listening


## Whether an individual of `species` shuns the look of `appearance`. The data says it the other way
## round: a species names the one that flees it ([member SpeciesData.shunned_by]).
static func shuns(species: StringName, appearance: StringName) -> bool:
	if species == &"" or appearance == &"" or not ResourceLoader.exists(SPECIES_PATH % appearance):
		return false
	return (load(SPECIES_PATH % appearance) as SpeciesData).shunned_by == species


## Moves both axes, `by` being (listening, drive). Nothing moves a locked mood. What would go past
## the end of an axis is lost, not saved up.
func shift(by: Vector2i) -> void:
	if locked:
		return
	_base.x = _clamped(listening + by.x) - _seen.x
	_base.y = _clamped(drive + by.y) - _seen.y


## A dialogue backfired: whatever the individual felt, it is hostile now, by as little as it takes.
func turn_hostile() -> void:
	var edge := BalanceData.current().mood_range_from
	shift(Vector2i(mini(-edge - listening, 0), maxi(edge - drive, 0)))


func adjective() -> Adjective:
	# "An appearance the individual shuns gives drive -3 (i.e. fearful)": the fear shows whatever
	# its listening, for as long as it draws back.
	if afraid and _range(drive) < 0:
		return Adjective.FEARFUL
	return ADJECTIVES[_range(listening) + 1][_range(drive) + 1]


## -1 closed, 0 neutral, +1 open: how it listens.
func openness() -> int:
	return _range(listening)


## By how much this mood multiplies the chance of opening a dialogue.
func talk_factor() -> float:
	var balance := BalanceData.current()
	match openness():
		1:
			return balance.mood_talk_open
		-1:
			return balance.mood_talk_closed
	return balance.mood_talk_neutral


## Translation key of the adjective: MOOD_SHY, MOOD_HOSTILE...
static func key_of(which: Adjective) -> String:
	return "MOOD_%s" % Adjective.keys()[which]


## The mood as plain data, for the dungeon's saved state.
func pack() -> Dictionary:
	return {
		"listening": _base.x,
		"drive": _base.y,
		"locked": locked,
		"under_half": under_half,
		"under_quarter": under_quarter,
	}


## Reads back what [method pack] wrote. The look of the duo is not in it: see [method see].
static func unpack(saved: Dictionary) -> Mood:
	var mood := Mood.new(int(saved.get("listening", 0)), int(saved.get("drive", 0)))
	mood.locked = bool(saved.get("locked", false))
	mood.under_half = bool(saved.get("under_half", false))
	mood.under_quarter = bool(saved.get("under_quarter", false))
	return mood


static func _clamped(value: int) -> int:
	var limit := BalanceData.current().mood_axis_max
	return clampi(value, -limit, limit)


static func _range(value: int) -> int:
	return signi(value) if absi(value) >= BalanceData.current().mood_range_from else 0
