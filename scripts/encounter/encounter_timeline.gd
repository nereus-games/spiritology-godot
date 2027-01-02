## The turn order of an encounter.
##
## Drawn at RANDOM when the encounter begins ("Turn order is defined at random when the
## encounter begins"), then changed by abilities such as Shuffle and Tumult.
##
## It decides each individual's POSITION — first, in-between, last — and therefore which of
## its three weaknesses is exposed. That is what makes reordering an attack rather than a
## flourish.
##
## The doc's rule when several reordering effects land in one turn: only the LAST counts.
## Requests are therefore held and applied at the end of the turn ([method apply_pending]).
extends RefCounted

var order: Array = []  ## The EncounterIndividuals, in turn order
var _pending: Variant = null  ## The last reordering asked for this turn; last wins
var _held: Array = []  ## Those who keep their place next turn, whatever is asked (Homeostasis)


## Sets the initial order. Pass the manager's seeded `rng` to draw it at random as the doc
## wants; without one, the order stays as given — which is what tests rely on.
func setup(individuals: Array, rng: RandomNumberGenerator = null) -> void:
	order = individuals.duplicate()
	if rng != null:
		_shuffle(order, rng)
	_pending = null
	_held.clear()


## Fisher-Yates in place, driven by a seeded rng and therefore reproducible.
static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func position_of(individual) -> GameEnums.TurnPosition:
	var i := order.find(individual)
	if i <= 0:
		return GameEnums.TurnPosition.FIRST
	if i >= order.size() - 1:
		return GameEnums.TurnPosition.LAST
	return GameEnums.TurnPosition.MIDDLE


## Requests that `individual` go last next turn.
func request_move_last(individual) -> void:
	var o: Array = (_pending if _pending != null else order).duplicate()
	o.erase(individual)
	o.append(individual)
	_pending = o


## Requests that `individual` go first next turn.
func request_move_first(individual) -> void:
	var o: Array = (_pending if _pending != null else order).duplicate()
	o.erase(individual)
	o.push_front(individual)
	_pending = o


## Requests that `individual` go right after the last of `others` next turn.
func request_move_after(individual, others: Array) -> void:
	var o: Array = (_pending if _pending != null else order).duplicate()
	o.erase(individual)
	var at := 0
	for i in o.size():
		if others.has(o[i]):
			at = i + 1
	o.insert(at, individual)
	_pending = o


## Who goes first next turn as things stand, `individual` and the dissolved left out; else null.
func next_first_besides(individual):
	for f in _pending if _pending != null else order:
		if f != individual and not f.is_dissolved():
			return f
	return null


## `individual` keeps its place next turn: no reordering asked for this turn, before or after,
## moves it.
func hold_place(individual) -> void:
	if not _held.has(individual):
		_held.append(individual)


## Requests a reshuffle in which everyone standing changes place (Shuffle), bar those who keep
## theirs and the dissolved. Each such order is as likely as any other. With a single individual
## free to move there is none, and nothing moves. Returns the order asked for, as
## [method request_shuffle].
func request_derangement(rng: RandomNumberGenerator) -> Array:
	var places: Array = []
	for i in order.size():
		if not order[i].is_dissolved() and not _held.has(order[i]):
			places.append(i)
	var drawn := places.duplicate()
	while places.size() > 1 and _keeps_a_place(places, drawn):
		_shuffle(drawn, rng)
	var out := order.duplicate()
	for i in places.size():
		out[places[i]] = order[drawn[i]]
	_pending = out
	return out.duplicate()


static func _keeps_a_place(places: Array, drawn: Array) -> bool:
	for i in places.size():
		if places[i] == drawn[i]:
			return true
	return false


## Requests a reshuffle, where anyone may end up in place. Returns the order asked for, which only
## takes effect at the end of the turn, and not at all if a later request replaces it.
func request_shuffle(rng: RandomNumberGenerator) -> Array:
	var shuffled := order.duplicate()
	_shuffle(shuffled, rng)
	_pending = shuffled
	return shuffled.duplicate()


## Applies whatever reordering is pending. True if the order actually changed.
func apply_pending() -> bool:
	var held := order.filter(func(f): return _held.has(f))  # in the order of their places
	_held.clear()
	if _pending == null:
		return false
	var next: Array = _pending
	_pending = null
	for f in held:
		next.erase(f)
	for f in held:
		next.insert(mini(order.find(f), next.size()), f)
	order = next
	return true


## Takes an individual out of the order for good — it left the encounter. Also struck from a
## pending reordering, which would otherwise put it back at the end of the turn.
func remove(individual) -> void:
	order.erase(individual)
	if _pending != null:
		_pending.erase(individual)


## Individuals still standing.
func living() -> Array:
	return order.filter(func(f): return not f.is_dissolved())
