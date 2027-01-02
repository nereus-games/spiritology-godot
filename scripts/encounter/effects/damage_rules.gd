## What a few abilities do to the damage an individual takes, kept apart from [EncounterContext]:
## Unavailability and Victimism send every hit to someone else, Barrier halves the next hit of some
## energies, Commendation may double a hit, Dodge Blur halves everything for a turn.
##
## Static functions taking the ability's own context; the state lives on [EncounterIndividual],
## timed like the rest. [method receiver] and [method factor] are asked by
## [method EncounterContext.deal_damage], the others are called by the abilities.
##
## No `class_name` (the CLI class-cache trap): preloaded. It is preloaded by [EncounterContext],
## so its contexts are untyped.
extends RefCounted

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

# --- Set by the abilities ---


## Every damage aimed at the user goes to someone else: [constant EncounterIndividual.Redirect]
## says among whom, drawn for each hit.
static func redirect_every_hit(
	ctx, pool: EncounterIndividual.Redirect, turns := EncounterIndividual.UNTIL_NEXT_TURN
) -> void:
	ctx.user.redirect_pool = pool
	ctx.user._arm("redirect_pool", ctx.user, turns)
	var teammate := pool == EncounterIndividual.Redirect.TEAMMATE
	var key := "LOG_HITS_TO_TEAMMATE" if teammate else "LOG_HITS_TO_ANYONE"
	ctx.note(_tr(key) % ctx.user.display_name())


## The next hit of one of these energies on the target is multiplied, whenever it comes.
static func scale_next_hit_of(ctx, target, energies: Array, factor: float) -> void:
	for e in energies:
		target.next_energy_factors[e] = factor
	ctx.note(_tr("LOG_NEXT_HIT_OF") % [_names(ctx, energies), target.display_name(), factor])


## Each hit of one of these energies on the target has this chance of being doubled, until ITS next
## turn.
static func may_double(ctx, target, energies: Array, chance: float) -> void:
	for e in energies:
		target.doubling_chances[e] = chance
		target._arm("doubling:%d" % e, target, EncounterIndividual.UNTIL_NEXT_TURN)
	ctx.note(
		(
			_tr("LOG_MAY_DOUBLE")
			% [_names(ctx, energies), target.display_name(), roundi(chance * 100.0)]
		)
	)


## Multiplies the damage everyone takes for the rest of the turn. Set rather than multiplied, like
## Deflection's: used twice, Dodge Blur still halves.
static func scale_for_everyone(ctx, factor: float) -> void:
	for f in ctx.all_individuals:
		f.turn_damage_factor = factor
		f._arm("turn_damage_factor", f, EncounterIndividual.THIS_TURN)
	ctx.note(_tr("LOG_TURN_DAMAGE_FACTOR") % factor)


# --- Asked as damage is dealt ---


## Who takes a hit aimed at `victim`. One hop only: whoever it goes to takes it, even if it
## redirects its own damage. With nobody left to take it, `victim` does.
static func receiver(ctx, victim: EncounterIndividual) -> EncounterIndividual:
	if victim.redirect_pool == EncounterIndividual.Redirect.NOBODY:
		return victim
	var pool: Array = []
	for f in ctx.all_individuals:
		if f == victim or f.is_dissolved() or f.has_left():
			continue
		if (
			victim.redirect_pool == EncounterIndividual.Redirect.ANYONE
			or f.is_player == victim.is_player
		):
			pool.append(f)
	return victim if pool.is_empty() else ctx.random_of(pool)


## What these rules multiply a hit of `energy` on `victim` by, spending Barrier's share and drawing
## Commendation's. Draws nothing when no chance is armed, so other encounters replay as before.
static func factor(ctx, victim: EncounterIndividual, energy: GameEnums.Energy) -> float:
	var out := 1.0 if ctx.spares_turn_factor else victim.turn_damage_factor
	if victim.next_energy_factors.has(energy):
		out *= victim.next_energy_factors[energy]
		victim.next_energy_factors.clear()
	if victim.doubling_chances.has(energy) and ctx.rng:
		if ctx.rng.randf() < victim.doubling_chances[energy]:
			out *= 2.0
	return out


static func _names(ctx, energies: Array) -> String:
	return ", ".join(energies.map(func(e): return ctx._energy_name(e)))


static func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))
