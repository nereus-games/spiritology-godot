## What the duo looks like to the rivals: the bridge between [GameSession] and their moods, which
## know no autoload (`mood.gd`). Static functions.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const RivalMember := preload("res://scripts/exploration/rival_member.gd")


## The species the player characters look like: their costume's alone while they wear one, their own
## otherwise.
static func appearances() -> Array[StringName]:
	var out: Array[StringName] = []
	var looks := [GameSession.main_character, GameSession.teammate]
	if GameSession.costume != &"":
		looks = [GameSession.costume]
	for id in looks:
		if id != &"" and not out.has(id):
			out.append(id)
	return out


## `member` takes in what the duo looks like now.
static func show_to(member: RivalMember) -> void:
	member.mood.see(member.species(), appearances(), GameSession.costume)


## Both characters put on the costume of `species` for `moves` moves, over any other: one at a time.
static func put_on(species: StringName, moves: int, dungeon) -> void:
	GameSession.costume = species
	GameSession.costume_moves = moves
	_show_to_all(dungeon)


## The costume comes off, if there was one: its time is up, or the encounter it was worn in is over.
static func take_off(dungeon = null) -> void:
	if GameSession.costume_moves == 0 and GameSession.costume == &"":
		return
	GameSession.costume = &""
	GameSession.costume_moves = 0
	_show_to_all(dungeon)


## One move of the duo. Returns the species of the costume that has just run out, "" otherwise.
static func wear_out(dungeon) -> StringName:
	if GameSession.costume == &"":
		return &""
	GameSession.costume_moves -= 1
	if GameSession.costume_moves > 0:
		return &""
	var worn := GameSession.costume
	take_off(dungeon)
	return worn


static func _show_to_all(dungeon) -> void:
	if dungeon == null:
		return
	for group in dungeon.rivals():
		for member in group.members:
			show_to(member)
