## What an exploration effect — an exploration ability or an object — is given to work with.
##
## The exploration counterpart of [EncounterContext]: it holds the references to the
## exploration world (dungeon, player) and exposes the PRIMITIVES an effect can trigger —
## invisibility, not-chased, healing, crossing a cracked wall. Effects never touch the player or
## the session directly; they go through these methods, which record what they did in
## [member log].
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`. References the
## GameSession autoload — fine in game, but tests have to load it at runtime.
extends RefCounted

const DuoLook := preload("res://scripts/moods/duo_look.gd")

var dungeon  ## DungeonManager
var player  ## PlayerController (a Node)
var rng: RandomNumberGenerator
var log: Array[String] = []


func _init(p_dungeon = null, p_player = null, p_rng: RandomNumberGenerator = null) -> void:
	dungeon = p_dungeon
	player = p_player
	if p_rng != null:
		rng = p_rng
	else:
		rng = RandomNumberGenerator.new()
		rng.randomize()


## Records a line under its TRANSLATION KEY, resolved here: no effect ever writes out a
## sentence. `args` fills the key's placeholders, and is `null` for the keys that have
## none — an empty array would be formatted in, not skipped. See the LOG_EXPL_* block in
## `translations/en.po`.
func _note(key: String, args = null) -> void:
	var line := String(TranslationServer.translate(key))
	log.append(line if args == null else line % args)


## The same, told to the player on the HUD banner too.
func announce(key: String, args = null) -> void:
	_note(key, args)
	if dungeon != null and dungeon.has_method("post_message"):
		var line: String = log.back()
		dungeon.post_message(line.left(1).to_upper() + line.substr(1))


# --------------------------------------------------------------------------
# Effect primitives
# --------------------------------------------------------------------------


## Hides the player from the rivals for `tiles` moves (fog mantel). Cleared by an encounter OR
## by springing a trap.
func hide_from_rivals(tiles: int) -> void:
	if player != null and player.has_method("set_invisible"):
		player.set_invisible(tiles)
	announce("LOG_EXPL_INVISIBLE", tiles)


## Keeps the rivals from pursuing the player for `moves` moves (torment veil).
func avoid_pursuit(moves: int) -> void:
	if player != null and player.has_method("set_unpursued"):
		player.set_unpursued(moves)
	announce("LOG_EXPL_UNPURSUED", moves)


## Both characters put on the costume of `species` for `moves` moves.
func wear_costume(species: StringName, moves: int) -> void:
	DuoLook.put_on(species, moves, dungeon)
	announce("LOG_EXPL_COSTUME", moves)


## PSY rung 4: poison forbids Meditate and objects. True when that applies right now.
func poison_forbids_actions() -> bool:
	var aff = player.get("affliction") if player != null else null
	return aff != null and GameSession.psy_forbids_while_poisoned(aff.has_poison())


func refuse_poisoned_action() -> void:
	refuse("UI_PSY_POISON_FORBIDS")


## Tells the player why the action was refused, on the HUD banner and in the log.
func refuse(reason_key: String) -> void:
	announce(reason_key)


## What keeps the player from doing anything else right now, as a translation key, or "": a narrow
## bridge to balance on, Static Camouflage's watch, a die rolling, a lift, a fall.
func held_reason() -> String:
	if player == null or not player.get("input_locked"):
		return ""
	var notice: String = player.balancing_notice()
	return notice if notice != "" else "UI_ABILITY_BUSY"


func is_poisoned() -> bool:
	var aff = player.get("affliction") if player != null else null
	return aff != null and aff.has_poison()


## Whether neither character has any DEN to get back.
func duo_at_full_den() -> bool:
	return _duo_slots().all(
		func(slot) -> bool: return GameSession.get_den(slot) >= GameSession.MAX_DEN
	)


## The slots holding a character: a duo may be a character alone.
func _duo_slots() -> Array:
	var slots: Array = [GameSession.PartySlot.MAIN]
	if GameSession.teammate != &"":
		slots.append(GameSession.PartySlot.TEAMMATE)
	return slots


## Meditate in a dark dungeon shows every rival for a few moves. Nothing happens when the
## dungeon has no sight model.
func reveal_rivals() -> void:
	if dungeon != null and dungeon.has_method("reveal_rivals"):
		dungeon.reveal_rivals()


## Meditate with Serene Waves: the traps within `tiles` of the player come to light in the reveal
## phase of the turn it takes.
func reveal_traps_within(tiles: int) -> void:
	if dungeon != null and player != null and dungeon.has_method("request_trap_reveal_within"):
		dungeon.request_trap_reveal_within(tiles, player.tile)


## Whether the player is free to act: no step is under way.
func can_act() -> bool:
	return player == null or not player.has_method("is_at_rest") or player.is_at_rest()


## The player has acted without moving: the turn passes. No step was taken, so the fog mantel, the
## veil and the costume lose none of their moves.
func pass_turn() -> void:
	if is_instance_valid(dungeon) and dungeon.has_method("pass_turn"):
		dungeon.pass_turn()


## Cures the player's poison outright (a tea drop, or an anti-poison ability).
func cure_poison() -> void:
	if player != null:
		var aff = player.get("affliction")
		if aff != null:
			aff.cure_poison()
	_note("LOG_EXPL_POISON_CURED")


## Gives up to `amount` DEN back to both characters of the duo (a rune stone), and notes what each
## one really got.
func heal_duo(amount: int) -> void:
	var gains: PackedStringArray = []
	for slot in _duo_slots():
		var before := GameSession.get_den(slot)
		var gained := GameSession.heal_den(slot, amount) - before
		if gained > 0:
			var line := String(TranslationServer.translate("LOG_EXPL_HEALED"))
			gains.append(line % [_character_name(slot), gained])
	log.append(", ".join(gains))


func _character_name(slot: GameSession.PartySlot) -> String:
	var is_main := slot == GameSession.PartySlot.MAIN
	var id := GameSession.main_character if is_main else GameSession.teammate
	var species: SpeciesData = GameData.species(id)
	return String(TranslationServer.translate(species.name_key())) if species != null else ""


## Gives `amount` ETH back to both characters of the duo (Meditate).
func recover_duo_eth(amount: int) -> void:
	GameSession.recover_eth(GameSession.PartySlot.MAIN, amount)
	GameSession.recover_eth(GameSession.PartySlot.TEAMMATE, amount)
	_note("LOG_EXPL_DUO_ETH_RECOVERED", amount)


## Crosses the cracked wall on the tile being faced, if there is one (cranny crossing). Returns
## true when the crossing happened.
func cross_faced_cracked_wall() -> bool:
	if dungeon == null or player == null:
		return false
	var facing: Vector3i = player.facing_delta()
	var target: Vector3i = player.tile + facing
	for m in dungeon.mechanisms_at(target):
		if m.has_method("cross"):
			m.cross(player, facing)
			_note("LOG_EXPL_CRACKED_WALL_CROSSED")
			return true
	_note("LOG_EXPL_NO_CRACKED_WALL")
	return false


## Scouting (static camouflage): the player holds still to watch the wandering rival groups, 2 to
## 4 of them one at a time, and chooses whether to take one on. See [Scouting]; the HUD offers
## the choice, and some of the groups shown may be unknown ones, not on the map.
func scout_groups() -> bool:
	if dungeon == null:
		return false
	dungeon.scouting.begin(dungeon.rivals(), rng, player)
	if not dungeon.scouting.active:
		return false  # nothing to watch: Scouting has said so
	_note("LOG_EXPL_SCOUT")
	return true
