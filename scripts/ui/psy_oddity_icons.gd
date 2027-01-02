## The icons the PSY oddities change (design doc, Game Design / PSY above 20), for the views that
## show them. Which oddity is in force, and for how long, is [GameSession]'s business
## ([method GameSession.oddity_active]); with none in force everything here leaves the icons alone.
##
## - [constant ENCYCLOPAEDIA]: "Icons in the encyclopaedia change at random, either for the main
##   character's or the teammate's icon". Our reading: every icon of the grid, each drawn on its own
##   between the two. The draw holds for as long as the oddity does ([member
##   GameSession.oddity_seed]), so that closing and opening the encyclopaedia changes nothing.
## - [constant ABILITY_LIST]: "Icons in the encounter Ability list change for the teammate's icon".
##   An ability that shows no icon still shows none.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const Art := preload("res://scripts/ui/encyclopaedia_art.gd")

const ENCYCLOPAEDIA := &"encyclopaedia_icons"
const ABILITY_LIST := &"ability_icons"


## The species whose icon each cell of the encyclopaedia's grid shows, given the one it stands for.
static func grid_species(own: Array[StringName]) -> Array[StringName]:
	var duo: Array[StringName] = []
	for id: StringName in [GameSession.main_character, GameSession.teammate]:
		if id != &"":
			duo.append(id)
	if not GameSession.oddity_active(ENCYCLOPAEDIA) or duo.is_empty():
		return own
	var rng := RandomNumberGenerator.new()
	rng.seed = GameSession.oddity_seed
	var shown: Array[StringName] = []
	for _cell in own:
		shown.append(duo[rng.randi_range(0, duo.size() - 1)])
	return shown


## Changes the icon of an option of the encounter's Ability list, once it has its own.
static func change_ability_icon(option: Button) -> void:
	if option.icon == null or GameSession.teammate == &"":
		return
	if GameSession.oddity_active(ABILITY_LIST):
		option.icon = Art.icon(GameSession.teammate)
