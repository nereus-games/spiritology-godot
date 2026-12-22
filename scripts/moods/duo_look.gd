## What the duo looks like to the rivals: the bridge between [GameSession] and their moods, which
## know no autoload (`mood.gd`). Static functions.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const RivalMember := preload("res://scripts/exploration/rival_member.gd")


## The species the player characters look like.
static func appearances() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in [GameSession.main_character, GameSession.teammate]:
		if id != &"" and not out.has(id):
			out.append(id)
	return out


## `member` takes in what the duo looks like now.
static func show_to(member: RivalMember) -> void:
	member.mood.see(member.species(), appearances())
