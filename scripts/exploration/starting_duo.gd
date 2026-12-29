## The duo a new game starts with.
##
## The mini personality quiz should choose it, and does not exist yet: until then it is ravbak and
## razél, unless the dev picker was used to change them. The species the quiz can give are the
## design doc's ("Introduction / Mini Personality Quiz", Available Results).
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

## The species the quiz can give the MAIN CHARACTER.
const MAIN_SPECIES: Array[StringName] = [&"ravbak", &"akturlin", &"erzelak", &"zuk"]

## The species the quiz can give the TEAMMATE: the same as the main character's, plus six more.
## The duo can carry the same species twice.
const TEAMMATE_SPECIES: Array[StringName] = [
	&"ravbak",
	&"akturlin",
	&"erzelak",
	&"zuk",
	&"razel",
	&"jezal",
	&"gelmi",
	&"granop",
	&"fopin",
	&"spodra",
]

static var main_species: StringName = &"ravbak"
static var teammate_species: StringName = &"razel"
