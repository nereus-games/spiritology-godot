## Glorification — malcouli · [change weakness, recover ETH]
## MECHANIC: the user takes on the target's 3 weaknesses and gains ETH: a little from a teammate,
## more from a rival of the same Spiricosm as the user or its teammate, more still from a rival of
## another. It loses that ETH if the target hurts it this turn or the next.
##
## With the target's 3 weaknesses, it exposes the one they give at its OWN place in the turn order.
##
## The ETH is lost once: it is "that ETH", which the user no longer has to give back a second time.
## The target is the one the history says the user's last Glorification was aimed at; with none
## designated, which a game never does, nothing is armed.
extends "res://scripts/encounter/effects/ability_script.gd"

const EncounterContext := preload("res://scripts/encounter/effects/encounter_context.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


func targeting() -> Targeting:
	return Targeting.OTHER


func execute(ctx: EncounterContext) -> void:
	var t = ctx.primary()
	if t == null:
		return
	var place := GameEnums.TurnPosition.MIDDLE
	if ctx.timeline:
		place = ctx.timeline.position_of(ctx.user)
	ctx.set_weakness(ctx.user, t.active_weakness(place))
	ctx.recover_eth(ctx.user, _gain(ctx, t))
	ctx.watch_reactions(EncounterIndividual.THIS_TURN_AND_NEXT)


func react(ctx: EncounterContext, event) -> void:
	if not event.hurt(ctx.user) or event.actor == null:
		return
	var last = ctx.history.last_use(ctx.user, ctx.ability.id)
	if last == null or not last.targets.has(event.actor):
		return
	ctx.drain_eth(ctx.user, _gain(ctx, event.actor))
	ctx.user.unwatch(ctx.ability)


## What taking on `target`'s weaknesses is worth to the user.
func _gain(ctx: EncounterContext, target) -> int:
	if target.is_player == ctx.user.is_player:
		return ctx.dmg(&"small")
	for f in ctx.team():
		if target.species and f.species and target.species.spiricosm == f.species.spiricosm:
			return ctx.dmg(&"normal")
	return ctx.dmg(&"big")
