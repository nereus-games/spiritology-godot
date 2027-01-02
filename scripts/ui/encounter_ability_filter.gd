## The sortings of the ability list (design doc, "User Interface"): all, one energy, or one kind
## of effect, told by the abilities' tags ([member AbilityData.tags]).
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

## In the order the doc lists them, which is the order on screen.
enum Filter {
	ALL,
	ARCANE,
	CRYSTAL,
	FLUID,
	HEAT,
	TOXIC,
	DAMAGE,
	RECOVERY,
	ETH_LOSS,
	ALTERATIONS,
	TALK,
}

const ENERGIES := {
	Filter.ARCANE: GameEnums.Energy.ARCANE,
	Filter.CRYSTAL: GameEnums.Energy.CRYSTAL,
	Filter.FLUID: GameEnums.Energy.FLUID,
	Filter.HEAT: GameEnums.Energy.HEAT,
	Filter.TOXIC: GameEnums.Energy.TOXIC,
}

## The tags behind each kind of effect. An alteration is a change of someone's state: its
## weakness, its place in the turn order, what it may do, how it takes damage.
const TAGS := {
	Filter.DAMAGE: ["damage"],
	Filter.RECOVERY: ["recover DEN", "recover ETH"],
	Filter.ETH_LOSS: ["ETH loss"],
	Filter.ALTERATIONS:
	[
		"change weakness",
		"change next TO",
		"limit actions",
		"recover actions",
		"damage reduction/increase or immunity",
		"redirect next damage received",
	],
	Filter.TALK: ["force Talk"],
}

## The tags no sorting of the doc covers: such an ability is found under its energy.
const UNSORTED_TAGS: Array[String] = ["gives info/Examine bonus"]

const LABELS := {
	Filter.ALL: "UI_SORT_ALL",
	Filter.ARCANE: "TERM_ENERGY_ARCANE",
	Filter.CRYSTAL: "TERM_ENERGY_CRYSTAL",
	Filter.FLUID: "TERM_ENERGY_FLUID",
	Filter.HEAT: "TERM_ENERGY_HEAT",
	Filter.TOXIC: "TERM_ENERGY_TOXIC",
	Filter.DAMAGE: "UI_SORT_DAMAGE",
	Filter.RECOVERY: "UI_SORT_RECOVERY",
	Filter.ETH_LOSS: "UI_SORT_ETH_LOSS",
	Filter.ALTERATIONS: "UI_SORT_ALTERATIONS",
	Filter.TALK: "UI_SORT_TALK",
}


## Whether `filter` keeps `ability` in the list. `energy` is the one it has right now, which is
## what a Random or Variable ability is sorted under.
static func keeps(filter: Filter, ability: AbilityData, energy: GameEnums.Energy) -> bool:
	if filter == Filter.ALL:
		return true
	if ENERGIES.has(filter):
		return ENERGIES[filter] == energy
	for tag in TAGS[filter]:
		if ability.tags.has(tag):
			return true
	return false
