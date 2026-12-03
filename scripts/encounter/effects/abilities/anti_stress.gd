# @unimplemented
## Anti-Stress — Encounter · from skorpis · Variable · cost none · damage none
## Tags: change weakness, recover DEN
##
## MECHANIC (from the design doc):
##   Resolved inline commentsBlock text: destroys an item from inventory
##   - Alexandre Ultré Apr 3, 2024, 1:32 PM
##   @Néd J. player-picked or at random?
##   - NNéd J. Apr 3, 2024, 5:41 PM
##   player-picked
##   Block text: Run away action
##   - Alexandre Ultré Apr 3, 2024, 1:38 PM
##   @Néd J. QTE?
##   - NNéd J. Apr 3, 2024, 5:44 PM
##   nope
##   Block text: Run away action
##   - Alexandre Ultré Apr 3, 2024, 1:38 PM
##   @Néd J. QTE?
##   - NNéd J. Apr 3, 2024, 5:44 PM
##   nope
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")


func execute(ctx: EncounterContext) -> void:
	# TODO: implement the mechanic above, then drop the leading "@unimplemented". Until then the
	# generic effects derived from the tags apply — that is scaffolding, not the real mechanic.
	super.execute(ctx)
