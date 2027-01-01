## Headless check that every action of the player on the map takes a turn, as the design doc has it,
## and that what is no action does not: a refusal, a menu, an answer to a chest or a die. Each is
## picked in the menu the HUD builds, in a real exploration scene.
##
## Run with: Godot --headless --path . res://scenes/dev/action_turns_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Catalog := preload("res://scripts/exploration/abilities/exploration_ability_catalog.gd")
const RIVAL_SCENE := preload("res://scenes/exploration/rival/rival.tscn")
const Litter := preload("res://scripts/exploration/mechanisms/litter.gd")
const Decor := preload("res://scripts/exploration/mechanisms/examinable_decor.gd")
const Ground := preload("res://scripts/exploration/mechanisms/crumbly_ground.gd")
const Crystal := preload("res://scripts/exploration/mechanisms/refresh_crystal.gd")
const Cracked := preload("res://scripts/exploration/mechanisms/cracked_wall.gd")
const Agent := preload("res://scripts/exploration/mechanisms/corruptible_agent.gd")
const Gateway := preload("res://scripts/exploration/mechanisms/gateway.gd")
const VetchAgent := preload("res://scripts/exploration/coal_vetch_agent.gd")
const Chest := preload("res://scripts/exploration/mechanisms/chest.gd")
const Dieverting := preload("res://scripts/exploration/mechanisms/dieverting.gd")

const SOUTH := Vector3i(0, 0, 1)

var _scene
var _dm
var _player
var _hud
## Where the player stands: open floor, with two more tiles of it to the south.
var _tile: Vector3i
## What the dungeon has told the player.
var _messages: Array = []


## A Coal Vetch that takes one bribe when it is told the duo can pay.
class FakeDirector:
	extends RefCounted
	var rich := false

	func pending_count() -> int:
		return 1

	func price() -> int:
		return 1

	func can_bribe() -> bool:
		return rich

	func pay() -> void:
		pass


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	ScenarioCatalog.selected_id = &"movement"
	GameSession.psy_score = 0
	_scene = EXPLORATION.instantiate()
	get_tree().root.add_child(_scene)
	await get_tree().process_frame
	_dm = _scene.get_node("DungeonManager")
	_player = _scene.get_node("Player")
	_hud = _scene.get_node("HudExploration")
	for link in _dm.encounter_requested.get_connections():
		_dm.encounter_requested.disconnect(link.callable)
	_dm.message_posted.connect(func(text): _messages.append(text))
	_player.set_start_yaw(PI)  # facing +z
	_tile = _open_floor()
	_player.teleport_to(_tile)
	await _settle()
	_check(_player.facing_delta() == SOUTH and _player.looks_ahead(), "the player faces south")

	await _check_mechanisms()
	await _check_objects_and_abilities()
	await _check_watch()
	await _check_not_actions()
	await _check_one_at_a_time()
	await _check_quick_turns()

	Catalog.dev_granted = []
	GameSession.reset()
	_scene.queue_free()
	await get_tree().process_frame
	_finish()


func _check_mechanisms() -> void:
	print("[what is in front, or underfoot]")
	var litter = _put(Litter.new(), SOUTH)
	await _expect(&"examine", 1, "examining litter")
	await _expect(&"recycle", 1, "recycling it")
	_take_away(litter)
	var decor = _put(Decor.new(), SOUTH)
	await _expect(&"examine", 1, "examining a poster")
	_take_away(decor)
	var crystal = _put(Crystal.new(), SOUTH)
	await _expect(&"refresh_crystal", 1, "using a refresh crystal")
	_take_away(crystal)
	var ground = _put(Ground.new(), Vector3i.ZERO)
	GameSession.add_object(&"spade", 1)
	await _expect(&"dig", 1, "digging")
	_take_away(ground)

	var agent = Agent.new()
	agent.director = FakeDirector.new()
	_put(agent, SOUTH)
	await _expect(&"bribe_agent", 0, "a bribe one cannot pay")
	agent.director.rich = true
	await _expect(&"bribe_agent", 1, "a bribe paid")
	_take_away(agent)

	var gate = Gateway.new()
	gate.kind = Gateway.Kind.LOCKED
	gate.edge_dir = SOUTH
	_put(gate, Vector3i.ZERO)
	GameSession.inventory.clear()
	await _expect(&"open_gate", 0, "a locked gateway one cannot pay for")
	GameSession.add_object(gate.cost_currency, gate.locked_cost())
	await _expect(&"open_gate", 1, "opening it")
	_check(gate.is_open(), "...and it is open")
	_take_away(gate)

	var wall = _put(Cracked.new(), SOUTH)
	await _expect(&"cranny_crossing", 1, "crossing a cracked wall")
	_check(_player.tile == _tile + SOUTH * 2, "...to the other side")
	_player.teleport_to(_tile)
	_take_away(wall)


func _check_objects_and_abilities() -> void:
	print("[Meditate, objects, abilities]")
	await _expect(&"meditate", 1, "meditating")
	GameSession.add_object(&"rune_stone", 1)
	GameSession.set_den(GameSession.PartySlot.MAIN, GameSession.MAX_DEN)
	GameSession.set_den(GameSession.PartySlot.TEAMMATE, GameSession.MAX_DEN)
	_messages.clear()
	await _expect(&"rune_stone", 0, "a rune stone with both at full DEN")
	_check(_messages == [tr("UI_OBJECTS_DEN_FULL")], "...which says why (%s)" % [_messages])
	_check(GameSession.object_count(&"rune_stone") == 1, "...and is kept")
	GameSession.set_den(GameSession.PartySlot.MAIN, 90)
	_messages.clear()
	await _expect(&"rune_stone", 1, "using an object")
	_check(_messages.size() == 1 and "+10" in _messages[0], "...which says so (%s)" % [_messages])
	GameSession.add_object(&"tea_drop", 1)
	GameSession.psy_score = 45
	_player.affliction.add_poison(3, 1)
	await _expect(&"tea_drop", 0, "an object refused by poison")
	await _expect(&"meditate", 0, "a Meditate refused by poison")
	_player.affliction.cure_poison()
	GameSession.psy_score = 0
	GameSession.inventory.clear()

	GameSession.refresh_all_exploration_abilities()
	Catalog.dev_granted = [&"fog_mantel", &"static_camouflage"]
	await _expect(&"abilities", 0, "opening the ability stack")
	var stack = _hud._extra_actions.stack
	_check(stack.is_open(), "...which opens")
	var turns: int = _dm.turn_count
	stack.move(1)
	stack.accept()
	_check(not stack.accept() and _dm.turn_count == turns, "a watch with no group: no turn")
	stack.open()
	stack.accept()
	_player._busy = true
	_check(not stack.accept() and _dm.turn_count == turns, "none used while a step is under way")
	_player._busy = false
	_check(stack.accept() and _dm.turn_count == turns + 1, "using an ability takes a turn")
	_player.clear_invisibility()


func _check_watch() -> void:
	print("[Static Camouflage: one turn, when the watch ends]")
	var rival = RIVAL_SCENE.instantiate()
	rival.position = _dm.tile_to_world(_far_floor())
	_dm.add_child(rival)
	rival.rest(1000)
	Catalog.dev_granted = [&"static_camouflage"]
	for ending in [&"scout_wait", &"scout_engage"]:
		GameSession.refresh_all_exploration_abilities()
		var stack = _hud._extra_actions.stack
		var turns: int = _dm.turn_count
		stack.open()
		stack.accept()
		_check(stack.accept() and _dm.scouting.active, "the watch begins")
		_check(_dm.turn_count == turns, "...and nothing moves while it lasts")
		if ending == &"scout_wait":
			while _dm.scouting._shown < _dm.scouting._total:
				await _expect(ending, 0, "waiting for the next group")
		await _expect(ending, 1, "ending the watch with %s" % ending)
		_check(not _dm.scouting.active, "...it is over")
	rival.free()


func _check_not_actions() -> void:
	print("[menus and answers]")
	_dm.layout.set_entrance(_tile)
	GameSession.give_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA)
	_hud._refresh_actions()
	for id in [&"leave", &"encyclopaedia", &"menu"]:
		var action = _offered(id)
		_check(action != null and not action.takes_turn, "%s takes no turn" % id)
	var chest = Chest.new()
	chest.is_trap = true
	_put(chest, Vector3i.ZERO)
	chest._pending = true
	await _expect(&"chest_decline", 0, "declining a chest's teleport")
	chest._opened = false
	chest._pending = true
	await _expect(&"chest_teleport", 0, "accepting it")
	_player.teleport_to(_tile)
	_take_away(chest)
	GameSession.add_object(&"spade", 1)
	var die = _put(Dieverting.new(), Vector3i.ZERO)
	die._pending = true
	await _expect(&"destroy_dieverting", 0, "destroying a dieverting")
	_take_away(die)
	die = Dieverting.new()
	die.roll_duration = 0.0
	_put(die, Vector3i.ZERO)
	die._pending = true
	await _expect(&"submit_dieverting", 0, "submitting to one")
	_player.teleport_to(_tile)
	_take_away(die)


func _check_one_at_a_time() -> void:
	print("[while a step is under way]")
	GameSession.set_eth(GameSession.PartySlot.MAIN, 10)
	_player._busy = true
	await _expect(&"meditate", 0, "meditating")
	_player._busy = false
	_check(GameSession.get_eth(GameSession.PartySlot.MAIN) == 10, "...nothing happens at all")
	_player.lock_input(&"bridge")
	_hud._refresh_actions()
	_check(not _hud._action_menu.has_actions(), "on a narrow bridge, no action is offered")
	_player.unlock_input(&"bridge")
	_hud._refresh_actions()
	_check(_offered(&"meditate") != null, "...and they come back after it")


## Turns that follow one another faster than a rival's move is drawn: it plays every one, as when
## each move has the time to be drawn. The dungeon's own rivals are taken away first: they wander at
## random, and one in the way costs the walker a move.
func _check_quick_turns() -> void:
	print("[turns in quick succession]")
	for rival in _dm.rivals():
		rival.remove_from_dungeon()
	_check(_dm.rivals().is_empty(), "no other rival to stand in the way")
	for kind in ["rival", "Coal Vetch agent"]:
		var slow: int = await _moves_in_turns(kind, true)
		var quick: int = await _moves_in_turns(kind, false)
		_check(slow >= 2 and quick == slow, "%s: %d moves, %d drawn out" % [kind, quick, slow])


## How many tiles a walker crosses in 4 turns: a rival walking away from the player, or an agent
## coming.
func _moves_in_turns(kind: String, drawn: bool) -> int:
	var is_rival := kind == "rival"
	var walker = RIVAL_SCENE.instantiate() if is_rival else VetchAgent.new()
	walker.position = _dm.tile_to_world(_tile + SOUTH if is_rival else _far_floor())
	_dm.add_child(walker)
	if is_rival:
		walker.withdraw(10)
	var moves := 0
	for i in 4:
		var before: Vector3i = walker.tile
		_dm.advance_turn()
		moves += 1 if walker.tile != before else 0
		if drawn:
			await get_tree().create_timer(0.3).timeout
	walker.free()
	return moves


## Picks `id` in the HUD's menu, and checks how many turns passed.
func _expect(id: StringName, turns: int, label: String) -> void:
	_hud._refresh_actions()
	var menu = _hud._action_menu
	var action = _offered(id)
	if action == null:
		_check(false, "%s: %s is not on offer" % [label, id])
		return
	while menu.selected_id() != id:
		menu.cycle(1)
	var before: int = _dm.turn_count
	menu.confirm()
	await _settle()
	var passed: int = _dm.turn_count - before
	_check(passed == turns, "%s: %d turn(s), %d expected" % [label, passed, turns])


func _offered(id: StringName):
	for a in _hud._action_menu._actions:
		if a.id == id:
			return a
	return null


## A few frames, and the end of whatever holds the player (Examine's camera move).
func _settle() -> void:
	for i in 3:
		await get_tree().process_frame
	while _player.input_locked and not _dm.scouting.active:
		await get_tree().process_frame


func _put(mechanism: Node, offset: Vector3i) -> Node:
	mechanism.position = _dm.tile_to_world(_tile + offset)
	_dm.add_child(mechanism)
	return mechanism


func _take_away(mechanism: Node) -> void:
	mechanism.free()


## A tile with nothing on it and two more free ones to its south.
func _open_floor() -> Vector3i:
	for tile in _dm.layout.floor_tiles():
		var clear := true
		for step in 3:
			var at: Vector3i = tile + SOUTH * step
			if not _dm.is_walkable(at) or not _dm.mechanisms_at(at).is_empty():
				clear = false
		if clear:
			return tile
	return Vector3i.ZERO


func _far_floor() -> Vector3i:
	var best := _tile
	for tile in _dm.layout.floor_tiles():
		if tile.y == _tile.y and _dm.is_walkable(tile):
			if (tile - _tile).length_squared() > (best - _tile).length_squared():
				best = tile
	return best
