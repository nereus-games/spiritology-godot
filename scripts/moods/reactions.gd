## What moods and reactions make together (design doc, "Moods + Behaviours"): a group's mood, the
## table of default and incompatible reactions, and the faults a dungeon's settings can have.
## Used by `rival_conduct.gd` in play, and by the dungeon validator and the data checks before.
## Static functions.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const Mood := preload("res://scripts/moods/mood.gd")

## The doc's stars: what a group does by default in each mood.
const DEFAULTS := {
	Mood.Adjective.SHY: GameEnums.RivalReaction.SHADOWING,
	Mood.Adjective.SERENE: GameEnums.RivalReaction.DISREGARD,
	Mood.Adjective.CURIOUS: GameEnums.RivalReaction.APPROACH,
	Mood.Adjective.CAUTIOUS: GameEnums.RivalReaction.SHADOWING,
	Mood.Adjective.INDIFFERENT: GameEnums.RivalReaction.DISREGARD,
	Mood.Adjective.CONCERNED: GameEnums.RivalReaction.APPROACH,
	Mood.Adjective.FEARFUL: GameEnums.RivalReaction.FLIGHT,
	Mood.Adjective.WARY: GameEnums.RivalReaction.GUARD,
	Mood.Adjective.HOSTILE: GameEnums.RivalReaction.PURSUIT,
}

## The doc's crosses: what a mood never goes with.
const INCOMPATIBLE := {
	Mood.Adjective.SHY: [GameEnums.RivalReaction.PURSUIT, GameEnums.RivalReaction.GUARD],
	Mood.Adjective.SERENE: [GameEnums.RivalReaction.PURSUIT],
	Mood.Adjective.CURIOUS: [GameEnums.RivalReaction.FLIGHT],
	Mood.Adjective.CAUTIOUS: [GameEnums.RivalReaction.PURSUIT],
	Mood.Adjective.INDIFFERENT: [],
	Mood.Adjective.CONCERNED: [GameEnums.RivalReaction.FLIGHT],
	Mood.Adjective.FEARFUL:
	[
		GameEnums.RivalReaction.PURSUIT,
		GameEnums.RivalReaction.APPROACH,
		GameEnums.RivalReaction.GUARD,
		GameEnums.RivalReaction.SHADOWING
	],
	Mood.Adjective.WARY: [GameEnums.RivalReaction.APPROACH],
	Mood.Adjective.HOSTILE: [GameEnums.RivalReaction.APPROACH, GameEnums.RivalReaction.FLIGHT],
}


static func compatible(adjective: Mood.Adjective, reaction: GameEnums.RivalReaction) -> bool:
	return not INCOMPATIBLE[adjective].has(reaction)


## The mood of a group, from its members' `moods` (at least one). It has no leader: the average of
## each axis, rounded toward 0 — unless one of them is locked, which carries the group along.
static func group_mood(moods: Array) -> Mood:
	var listening := 0
	var drive := 0
	for m in moods:
		if m.locked:
			return m
		listening += m.listening
		drive += m.drive
	@warning_ignore("integer_division")
	return Mood.new(listening / moods.size(), drive / moods.size())


## What a group of these `moods` does about the duo, `wanted` being the reaction level design set:
## kept, unless its mood does not go with it. Prudence prevails over everything: one member fearful
## of what the duo looks like, and the whole group flees.
static func reaction_of(moods: Array, wanted: GameEnums.RivalReaction) -> GameEnums.RivalReaction:
	for m in moods:
		if m.afraid and m.adjective() == Mood.Adjective.FEARFUL:
			return GameEnums.RivalReaction.FLIGHT
	var adjective := group_mood(moods).adjective()
	return wanted if compatible(adjective, wanted) else DEFAULTS[adjective]


## The mood a placed group starts from, as far as its data says: without PSY nor the duo's looks,
## which nobody knows before the visit.
static func placed_mood(config: DungeonConfig, group: RivalGroupData) -> Mood:
	var moods: Array = []
	for member in group.members:
		if member == null:
			continue
		if member.aggressive:
			moods.append(Mood.aggressive())
		elif group.imposes_mood:
			moods.append(Mood.new(group.mood_listening, group.mood_drive))
		else:
			var path := Mood.SPECIES_PATH % member.species_id
			var species := load(path) as SpeciesData if ResourceLoader.exists(path) else null
			moods.append(Mood.starting(species, Vector2i(config.mood_listening, config.mood_drive)))
	return group_mood(moods) if not moods.is_empty() else Mood.new()


## What is wrong with the behaviours `config` sets, as [code, tile or null, args] entries: a placed
## group whose mood and reaction do not go together, a patrol with nowhere to go.
static func faults(config: DungeonConfig) -> Array:
	var out: Array = []
	if config.activity == GameEnums.RivalActivity.PATROL:
		out.append(["PATROL_NO_PATH", null, []])  # a generated group has no path of its own
	for group in config.special_compositions + config.fixed_groups:
		if group == null or not group.sets_behaviour:
			continue
		var tile = group.tile if config.fixed_groups.has(group) else null
		var adjective := placed_mood(config, group).adjective()
		if not compatible(adjective, group.reaction):
			var words := [
				Mood.Adjective.keys()[adjective], GameEnums.RivalReaction.keys()[group.reaction]
			]
			out.append(["MOOD_REACTION", tile, words.map(func(w): return w.to_lower())])
		if group.activity == GameEnums.RivalActivity.PATROL and group.patrol.size() < 2:
			out.append(["PATROL_NO_PATH", tile, []])
	return out
