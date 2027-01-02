## What calls a member of the Coal Vetch into an encounter, and the agent it brings. The state
## stays on the [EncounterManager] handed in ([member EncounterManager.coal_vetch_present] and its
## own dice).
##
## The design doc ("Rivals"): "If players use Examine twice on the same rival or Use Ability (even
## just once), there is a X % chance that an agent from The Coal Vetch appears within the ongoing
## encounter." Once there, the agent is a rival individual like the others (2026-12-08): it takes
## turns, has DEN and ETH, can be targeted and dissolved, and only talks less. It is an ordinary
## rival of a variety that works for the Coal Vetch (2026-12-11), with that variety's abilities,
## page and IFP; only its art will set it apart.
##
## An agent hunting the duo on the map (`scripts/exploration/coal_vetch.gd`) is drawn the same way,
## and is there from the start of the encounter it opens: no other comes then.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const Mood := preload("res://scripts/moods/mood.gd")


## Counts an Examine of `target` by `individual`, if it counts: a player character's Examine of
## a rival, whether it is the action or an ability's. Returns whether it did.
static func count_examine(m, individual: EncounterIndividual, target: EncounterIndividual) -> bool:
	if not individual.is_player or not m.all_rivals.has(target):
		return false
	m._examine_counts[target] = int(m._examine_counts.get(target, 0)) + 1
	if m._examine_counts[target] == 2:
		target.feel(&"examined_again")
	return true


## Whether the Examine just counted of `target` calls an agent: none is there yet, this is the
## [member BalanceData.coal_vetch_examine_threshold]th Examine of it, and the roll against
## [member BalanceData.coal_vetch_chance] succeeds. One roll per rival, when the doc's condition
## ("Examine twice on the same rival") is first met: rolling on every later Examine too would
## bring an agent into nearly every encounter whatever the chance.
static func may_appear(m, target: EncounterIndividual) -> bool:
	if m.coal_vetch_present:
		return false
	var balance := BalanceData.current()
	if int(m._examine_counts.get(target, 0)) != balance.coal_vetch_examine_threshold:
		return false
	return m._vetch_rng.randf() < balance.coal_vetch_chance


## Whether `individual`'s Use Ability calls an agent: a player character's, the first of the
## encounter ("Use Ability (even just once)": the condition is met then, once), none there yet,
## and the roll against [member BalanceData.coal_vetch_chance] succeeds. One roll per encounter:
## the duo uses some 20 to 30 abilities in one, and a roll on each would bring an agent nearly
## every time even at 5 %.
static func may_appear_on_ability(m, individual: EncounterIndividual) -> bool:
	if m.coal_vetch_present or not individual.is_player or m._ability_rolled:
		return false
	m._ability_rolled = true
	return m._vetch_rng.randf() < BalanceData.current().coal_vetch_chance


## An agent comes and joins the rivals. Returns the log line saying so.
static func appears(m, cause: StringName) -> String:
	m.coal_vetch_present = true
	var agent := make_agent(m.all_rivals, m._vetch_rng)
	if agent != null:
		agent.called_in = true
		# It joins the rivals, and takes its turns from the end of the order, after everyone who
		# was there.
		m.rivals.append(agent)
		m.all_rivals.append(agent)
		m.timeline.order.append(agent)
	m.agent_appeared.emit(cause)
	return m._tr("LOG_VETCH_APPEARS")


## A new agent, drawn with `rng`: an ordinary rival (never the Forlorn variant) of one of the
## varieties in [member BalanceData.coal_vetch_agent_species], or, were that list empty, of
## one of the varieties among `rivals`. Its DEN and ETH maximums are those of one of `rivals`,
## at full, so that it is a rival of this dungeon; the species' own when there is none.
static func make_agent(rivals: Array, rng: RandomNumberGenerator) -> EncounterIndividual:
	var present: Array[EncounterIndividual] = []
	for r in rivals:
		if not r.is_coal_vetch_agent and r.species != null:
			present.append(r)
	var pool: Array[StringName] = BalanceData.current().coal_vetch_agent_species.duplicate()
	if pool.is_empty():
		for r in present:
			if not pool.has(r.species.id):
				pool.append(r.species.id)
	if pool.is_empty():
		push_error("[CoalVetch] no variety to draw an agent from")
		return null
	var species: SpeciesData = GameData.species(pool[rng.randi_range(0, pool.size() - 1)])
	if species == null:
		push_error("[CoalVetch] unknown agent variety in %s" % [pool])
		return null
	var agent := EncounterIndividual.new(species, false)
	agent.is_coal_vetch_agent = true
	if BalanceData.current().coal_vetch_agent_locked:
		agent.mood = Mood.aggressive()
	if not present.is_empty():
		var model: EncounterIndividual = present[rng.randi_range(0, present.size() - 1)]
		agent.max_den = model.max_den
		agent.den = model.max_den
		agent.max_eth = model.max_eth
		agent.eth = model.max_eth
	return agent
