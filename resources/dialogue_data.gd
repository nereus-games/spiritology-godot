## A dialogue between a rival and a player character.
##
## Instances live in `data/dialogues/`, one per page of the design doc's Encounter Dialogues
## database. The resource holds how the dialogue plays; what it says is in the translations, under
## keys built from the id. `scripts/encounter/encounter_dialogues.gd` plays it.
class_name DialogueData
extends Resource

## What an answer does to the rival. Never shown to the player.
enum Tone { PLEASING, NEUTRAL, PROVOCATIVE }

## Slug, and the base of the translation keys.
@export var id: StringName

@export var format: GameEnums.DialogueFormat = GameEnums.DialogueFormat.SMALL_TALK

## The varieties whose rivals may say it. Empty means nobody does: in the doc, a dialogue is written
## for one or several species, and one linked to none is still waiting for them.
@export var species: Array[StringName] = []

## The special encounter it belongs to. Ordinary rivals of its species then never use it.
@export var special_encounter: StringName

## Its tone is a provocation, whatever its format: the rival says it to a character whose look it
## shuns, before anything else, and never otherwise. Not to be confused with a provocative ANSWER
## ([member answers]), which is the player's.
@export var provocative := false

## Request: the objects that satisfy it, any one of them. Empty, it is about what the rival's
## species needs ([member SpeciesData.need_objects]).
@export var objects: Array[StringName] = []

## Request: "(then attacks)", the rival turns hostile when it does not get its object.
@export var attacks := false

## Confidence, multiple choice: the tone of each answer, in the order of their keys. The player sees
## them shuffled.
@export var answers: Array[Tone] = []

## Confidence: it is about the speaker's teammate, so it takes a duo.
@export var about_teammate := false

## The answer (its rank in [member answers]) that belittles the teammate, -1 for none.
@export var belittling_answer: int = -1


## Translation key of what the rival says first.
func line_key() -> String:
	return _key("LINE")


## Request, trial, small talk: what the rival says once it went well or not. A satisfied request
## says nothing: the rival leaves.
func reaction_key(effective: bool) -> String:
	return _key("EFFECTIVE" if effective else "INEFFECTIVE")


## Confidence, multiple choice: answer `rank` (from 0), and how the rival takes it.
func answer_key(rank: int) -> String:
	return _key("ANSWER_%d" % (rank + 1))


func answer_reaction_key(rank: int) -> String:
	return _key("REACTION_%d" % (rank + 1))


## Whether the player picks one of [member answers].
func is_question() -> bool:
	return format in [GameEnums.DialogueFormat.CONFIDENCE, GameEnums.DialogueFormat.MULTIPLE_CHOICE]


## Every key this dialogue needs, for the integrity check.
func text_keys() -> Array[String]:
	var out: Array[String] = [line_key()]
	if is_question():
		for rank in answers.size():
			out.append(answer_key(rank))
			out.append(answer_reaction_key(rank))
		return out
	if format != GameEnums.DialogueFormat.REQUEST:
		out.append(reaction_key(true))
	out.append(reaction_key(false))
	return out


func _key(part: String) -> String:
	return "DIALOGUE_%s_%s" % [GameEnums.key_token(id), part]
