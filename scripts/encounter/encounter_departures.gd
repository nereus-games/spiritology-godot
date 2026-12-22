## Running away, and how each rival came out of an encounter. Static functions on the
## [EncounterManager] handed in, kept out of its file for size.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends RefCounted

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")


## Run Away, put in the menu by a talent (run_away_2, slick_merchant). Only the character who
## runs leaves: while its teammate is still in, the encounter goes on. It ends as a flight once
## no character is left in it.
##
## What happens next is exploration's business: the duo lands 3-5 tiles away, and the rivals
## still in the encounter stay where they were. The encounter only records who left.
##
## slick_merchant charges 10 ETH, through [method EncounterManager.flee_cost], and puts a QTE
## behind the attempt ([method EncounterManager.flee_needs_qte]). The ETH is paid whether or not it
## is passed: it is the price of the attempt. A failed attempt leaves the character in the
## encounter, its turn spent. Only a player character plays the QTE; a rival always gets away.
static func flee(m, individual: EncounterIndividual, action: EncounterAction) -> void:
	var cost: int = m.flee_cost(individual)
	if individual.eth < cost:
		m._emit_turn(individual, action, [m._tr("LOG_FLEE_NO_ETH") % cost])
		return
	individual.pay_eth(cost)
	if m.flee_needs_qte(individual) and not await _play_qte(m, individual):
		m._emit_turn(individual, action, [m._tr("LOG_FLEE_QTE_FAILED")])
		return
	m._emit_turn(individual, action, [m._tr("LOG_FLEE")])
	m.withdraw(individual, m.FLED)


## Passed, when nothing is there to play it.
static func _play_qte(m, individual: EncounterIndividual) -> bool:
	if not m.qte_runner.is_valid():
		return true
	@warning_ignore("redundant_await")
	return bool(await m.qte_runner.call(individual))


## [method EncounterManager.rival_report], which says what each entry holds.
static func report(m) -> Array:
	var out: Array = []
	for rival in m.all_rivals:
		if rival.is_coal_vetch_agent:
			continue
		var outcome := &"stayed"
		if rival.is_dissolved():
			outcome = &"dissolved"
		elif rival.has_left():
			outcome = rival.departure
		var entry := {
			"species_id": rival.species_id(),
			"forlorn": rival.is_forlorn,
			"den": rival.den,
			"max_den": rival.max_den,
			"eth": rival.eth,
			"max_eth": rival.max_eth,
			"outcome": outcome,
			"objects": rival.carried_objects.duplicate(),
			"objects_known": rival.objects_known,
		}
		out.append(entry)
	return out
