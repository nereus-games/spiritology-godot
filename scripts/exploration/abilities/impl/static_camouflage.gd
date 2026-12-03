## Static Camouflage — hold still as an object to watch the wandering rival groups.
##
## From the design doc: a temporary transformation into a motionless object; 2 to 4 rival groups
## are shown one at a time, and the player picks one to face or waits for the next; unknown
## species and variations are likelier near litter.
##
## The reveal and the choice are [Scouting], started through
## [method ExplorationContext.scout_groups]. Forlorn shapes are likelier under it, and it may
## show unknown groups ([Scouting]). Not stacking with a costume is not built: the costume is up
## for a rethink.
extends "res://scripts/exploration/abilities/exploration_ability.gd"


## Spent only when a watch begins: with no group on the map, nothing happened.
func use(ctx) -> bool:
	return ctx.scout_groups()
