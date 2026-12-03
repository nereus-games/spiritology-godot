## Steal (granop) — "Steal replaces Talk for this character. This character can't use Talk,
## but gets an extra action in encounters: Steal. Using it takes an object from the target,
## but has a risk of a member of The Coal Vetch appearing in the encounter. If that member
## is present, Steal has a 50 % chance of failing."
##
## The MENU half, handled here: Talk removed, Steal added (see
## [constant EncounterAction.Kind.STEAL]).
## The RESOLUTION half — taking one of the objects the rival carries, and the Coal Vetch that may
## appear and then fails the Steal half the time — is `encounter_objects.gd`'s resolve_steal.
extends "res://scripts/encounter/talents/talent_script.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")


func modify_menu(_manager, kinds: Array) -> void:
	kinds.erase(EncounterAction.Kind.TALK)
	if not kinds.has(EncounterAction.Kind.STEAL):
		kinds.append(EncounterAction.Kind.STEAL)
