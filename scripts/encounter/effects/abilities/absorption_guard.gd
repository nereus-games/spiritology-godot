## Absorption Guard — gélmi · Variable · small (7) · [damage, examine bonus, recover DEN]
## MECHANIC: the energy is the user's current weakness. A random rival takes damage; if that
## rival acts on the user this turn, the user Examines it without reprisal and gains X DEN (half
## the percentage of info known about its species). The "acts on the user" condition is
## approximated.
##
## The Examine is a plain one ([method ExamineYield.examine] with no extra info bonus: the text
## gives none), so it yields what an Examine of that rival would, the user's own bonuses included.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const ExamineYield := preload("res://scripts/encounter/effects/examine_yield.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.set_energy(ctx.weakness_of(ctx.user))
	var t = ctx.random_opponent()
	if t:
		ctx.deal_damage(t, ctx.base_damage())
		ExamineYield.examine(ctx, t, 0)
		ctx.recover_den(ctx.user, ctx.dmg(&"mini"))
