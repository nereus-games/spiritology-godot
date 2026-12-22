## What an encounter does to its rivals' moods, where it takes the whole encounter to tell: the
## numbers on each side, a Meditate, an object given, a member lost. What an ability does is noted
## by `encounter_context.gd` as it happens, and the loss of DEN by the individual itself. Static
## functions on the [EncounterManager] handed in, kept out of its file for size.
##
## Every event is a key of [member BalanceData.mood_events], which says by how much it moves each
## axis; [method EncounterIndividual.feel] applies it, once per round at most.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


## The encounter begins: a side that outnumbers the other gains drive, or loses it.
static func begin(m) -> void:
	var difference: int = m.rivals.size() - m.players.size()
	if difference == 0:
		return
	for r in m.rivals:
		r.feel(&"outnumbers" if difference > 0 else &"outnumbered")


## `individual` meditated: a rival opens up, and so does every rival of a player character's
## Spiricosm of origin.
static func meditated(m, individual: EncounterIndividual) -> void:
	if not individual.is_player:
		individual.feel(&"meditates")
		return
	if individual.species == null:
		return
	for r in m.rivals:
		if r.species != null and r.species.spiricosm == individual.species.spiricosm:
			r.feel(&"same_origin_meditates")


## A dialogue between a player character and `rival` was resolved.
static func talked(rival: EncounterIndividual, effective: bool) -> void:
	rival.feel(&"talk_effective" if effective else &"talk_ineffective")


## The rivals still in the encounter miss each one that fell since the last call; one that fled is
## told by [method lost]. One that leaves pacified upsets nobody.
static func note_fallen(m) -> void:
	for r in m.rivals:
		if r.is_dissolved() and not m._mourned.has(r):
			m._mourned[r] = true
			lost(m, r)


static func lost(m, gone: EncounterIndividual) -> void:
	for r in m.rivals:
		if r != gone:
			r.feel(&"member_lost")


## A player character used an ability on `targets`, those it reached without being aimed at them
## included, or examined one of them twice: a rival of the species whose costume the duo wears sees
## through it. The costume comes off, and with it what it did to every rival; those of its species
## listen much less.
static func see_through(m, individual: EncounterIndividual, targets: Array) -> void:
	if m.costume == &"" or not individual.is_player:
		return
	var species: StringName = m.costume
	var kin := func(t): return t is EncounterIndividual and m.all_rivals.has(t)
	if not targets.any(func(t): return kin.call(t) and t.species_id() == species):
		return
	m.costume = &""
	var looks: Array = m.all_players.map(func(p): return p.species_id())
	for r in m.all_rivals:
		if r.mood != null:
			r.mood.see(r.species, looks)
			if r.species_id() == species:
				r.feel(&"unmasked")
	m._note(m._tr("LOG_COSTUME_SEEN_THROUGH"))
	m.costume_lost.emit()
