## Absorption Guard — gélmi · Variable · small (7) · [damage, examine bonus, recover DEN]
## MECHANIC: the energy is the user's current weakness. A random rival takes damage; if that rival
## uses any action on the user this turn, before the ability or after it, the user Examines it
## without reprisal and gains X DEN: half the percentage of info known about its species, rounded
## down.
##
## "On the user" is an action aimed at it, or an ability that reached it without naming a target.
## The Examine is a plain one ([method ExamineYield.examine] with no extra info bonus: the text
## gives none). Its own IFP come in after the DEN are counted. A rival using the ability reads the
## same encyclopaedia, about the player character it struck.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const ExamineYield := preload("res://scripts/encounter/effects/examine_yield.gd")


func targeting() -> Targeting:
	return Targeting.AUTO


func execute(ctx: EncounterContext) -> void:
	ctx.set_energy(ctx.weakness_of(ctx.user))
	var t = ctx.random_opponent()
	if t == null:
		return
	# First of those reached, whoever ends up taking the damage: react() finds it there.
	ctx.reached.append(t)
	ctx.deal_damage(t, ctx.base_damage())
	if ctx.history.acted_on_this_round(t, ctx.user):
		_absorb(ctx, t)
	else:
		ctx.watch_reactions(EncounterIndividual.THIS_TURN)


func react(ctx: EncounterContext, event) -> void:
	if not event.is_action() or not ctx.is_opponent(event.actor):
		return
	var last = ctx.history.last_use(ctx.user, ctx.ability.id)
	if last == null or last.reached.is_empty() or last.reached[0] != event.actor:
		return
	if ctx.history.acted_on_this_round(event.actor, ctx.user):
		_absorb(ctx, event.actor)


func _absorb(ctx: EncounterContext, target) -> void:
	ExamineYield.examine(ctx, target, 0)
	var gain := floori(ExamineYield.known_percent(ctx, target) / 2.0)
	if gain > 0:
		ctx.recover_den(ctx.user, gain)
