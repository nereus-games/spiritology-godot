## What calls a member of the Coal Vetch into an encounter, and the agent it brings. The state
## stays on the [EncounterManager] handed in ([member EncounterManager.coal_vetch_present] and its
## own dice).
##
## The design doc ("Rivals"): "If players use Examine twice on the same rival or Use Ability (even
## just once), there is a X % chance that an agent from The Coal Vetch appears within the ongoing
## encounter." Once there, the agent is a rival individual like the others (2026-12-08): it takes
## turns, has DEN and ETH, can be targeted and dissolved, and only talks less.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

## The agent's data: no variety, and no encyclopaedia page. Its abilities are PLACEHOLDERS, until
## the Coal Vetch's ranks have theirs.
const AGENT_DATA := "res://data/coal_vetch/agent.tres"


## Counts an Examine of `target` by `individual`, if it counts: a player character's Examine of
## a rival, whether it is the action or an ability's. Returns whether it did.
static func count_examine(m, individual: EncounterIndividual, target: EncounterIndividual) -> bool:
	if not individual.is_player or not m.all_rivals.has(target):
		return false
	m._examine_counts[target] = int(m._examine_counts.get(target, 0)) + 1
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
	var agent := make_agent(m.all_rivals)
	if agent != null:
		# It joins the rivals, and takes its turns from the end of the order, after everyone who
		# was there.
		m.rivals.append(agent)
		m.all_rivals.append(agent)
		m.timeline.order.append(agent)
	m.agent_appeared.emit(cause)
	return m._tr("LOG_VETCH_APPEARS")


## A new agent. It has the largest DEN and ETH maximums among `rivals` (a PLACEHOLDER: the doc gives
## the agents no figures, and the strongest rival present keeps it in the dungeon's range), at
## full; [member BalanceData] base values when there is none.
static func make_agent(rivals: Array) -> EncounterIndividual:
	var data := load(AGENT_DATA) as SpeciesData
	if data == null:
		push_error("[CoalVetch] no agent data at %s" % AGENT_DATA)
		return null
	var agent := EncounterIndividual.new(data, false)
	agent.is_coal_vetch_agent = true
	var top_den := 0
	var top_eth := 0
	for r in rivals:
		top_den = maxi(top_den, r.max_den)
		top_eth = maxi(top_eth, r.max_eth)
	if top_den > 0:
		agent.max_den = top_den
		agent.den = top_den
	if top_eth > 0:
		agent.max_eth = top_eth
		agent.eth = top_eth
	return agent
