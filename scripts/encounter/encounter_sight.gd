## What each side of an encounter sees of it: the turn order, the other side's DEN, ETH and
## weaknesses. Two things hide them. An individual may conceal its own from one side
## ([method EncounterIndividual.conceal]), and an ability may trouble what its user's side sees.
##
## Read by the screen for the players and by `rival_tactics.gd` for the rivals: a rival decides as
## if it did not know what it cannot see. Only what an ability hides is here; what the encyclopaedia
## and PSY keep from the players is the screen's business.
##
## The abilities that trouble their user's sight or the screen (design doc, "UI effect") each last
## until the encounter ends or someone Meditates:
## - Denial-Driven Fantasy: no turn order, nor the weaknesses, which would give it away;
## - Anodyne Excess: no DEN nor ETH of the other side, nor a weakness other than to its energy;
## - Tumult: the screen's elements trade places. There is one screen, the players'.
##
## Everywhere, a side is `players`: true for the player characters', false for the rivals'.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

## The kinds [method EncounterContext.request_ui] is given.
const TURN_ORDER := &"hide_turn_order_bar"
const RIVAL_STATS := &"hide_rival_stats"
const SCREEN := &"shuffle_ui"

## What the log says as each begins, and once it is over. %s = the user, except for the screen.
const BEGIN_LINES := {
	TURN_ORDER: "LOG_SIGHT_ORDER_LOST",
	RIVAL_STATS: "LOG_SIGHT_STATS_LOST",
	SCREEN: "LOG_SCREEN_TROUBLED",
}
const END_LINES := {
	TURN_ORDER: "LOG_SIGHT_ORDER_BACK",
	RIVAL_STATS: "LOG_SIGHT_STATS_BACK",
	SCREEN: "LOG_SCREEN_BACK",
}


## One ability's hold on what is seen.
class Trouble:
	var kind: StringName
	var user: EncounterIndividual
	## The energy the ability had when it was used.
	var energy: GameEnums.Energy


var _troubles: Array[Trouble] = []


## `user` used an ability that troubles sight, of this `energy`. Using it again only changes the
## energy. Returns the line to log, "" if there is nothing new to say.
func begin(kind: StringName, user: EncounterIndividual, energy: GameEnums.Energy) -> String:
	for trouble in _troubles:
		if trouble.kind == kind and trouble.user == user:
			trouble.energy = energy
			return ""
	var fresh := Trouble.new()
	fresh.kind = kind
	fresh.user = user
	fresh.energy = energy
	_troubles.append(fresh)
	return _line(BEGIN_LINES, kind, user)


## `individual` Meditated: what it had troubled is clear again, and the screen with it if it is a
## player character, whoever had troubled that. Returns the lines to log.
func meditated(individual: EncounterIndividual) -> Array:
	var lines: Array = []
	for trouble in _troubles.duplicate():
		var over: bool = (
			individual.is_player if trouble.kind == SCREEN else trouble.user == individual
		)
		if not over:
			continue
		_troubles.erase(trouble)
		var line := _line(END_LINES, trouble.kind, individual)
		if not lines.has(line):
			lines.append(line)
	return lines


## The encounter is over, and everything it troubled with it.
func clear() -> void:
	_troubles.clear()


func screen_troubled() -> bool:
	return _troubles.any(func(t): return t.kind == SCREEN)


func sees_order(players: bool) -> bool:
	return _held(TURN_ORDER, players).is_empty()


func sees_den(players: bool, target: EncounterIndividual) -> bool:
	return not _concealed(target, "den", players) and sees_eth(players, target)


func sees_eth(players: bool, target: EncounterIndividual) -> bool:
	return target.is_player == players or _held(RIVAL_STATS, players).is_empty()


## Whether that side sees `target`'s weakness, which is `weakness` now.
func sees_weakness(players: bool, target: EncounterIndividual, weakness: GameEnums.Energy) -> bool:
	return sees_order(players) and not hides_weakness(players, target, weakness)


## Whether `target`'s weakness is hidden from that side, the turn order apart: what an ability means
## by "a hidden weakness".
func hides_weakness(players: bool, target: EncounterIndividual, weakness: GameEnums.Energy) -> bool:
	if _concealed(target, "weakness", players):
		return true
	if target.is_player == players:
		return false
	# No weakness at all corresponds to no energy, and shows no more than another.
	var matches := func(t) -> bool:
		return weakness != GameEnums.Energy.NONE and t.energy == weakness
	return not _held(RIVAL_STATS, players).all(matches)


func _concealed(target: EncounterIndividual, what: String, players: bool) -> bool:
	return target.concealed.has("%s:%s" % [what, "players" if players else "rivals"])


## The troubles of this kind on that side's sight.
func _held(kind: StringName, players: bool) -> Array:
	return _troubles.filter(func(t): return t.kind == kind and t.user.is_player == players)


func _line(lines: Dictionary, kind: StringName, who: EncounterIndividual) -> String:
	if not lines.has(kind):
		return ""
	var line := String(TranslationServer.translate(lines[kind]))
	return line % who.display_name() if line.contains("%s") else line
