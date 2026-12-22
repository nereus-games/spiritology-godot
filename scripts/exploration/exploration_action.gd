## Describes one contextual exploration action offered by a mechanism.
##
## Produced by the mechanisms' `on_tile_actions` and `on_adjacent_actions` hooks — Dig, Recycle,
## Examine, Meditate, unlocking a gateway — and aggregated by
## [method DungeonManager.actions_for]. The HUD's exploration action surface consumes it: it
## shows [member label_key] through `tr()` and runs it through [method perform] on selection.
##
## Every action of the player on the map takes a turn, like a step. [method perform] is where: an
## action that does nothing (refused, not affordable) says so by returning false, and those that
## are no action of the duo (opening a menu, answering a chest or a die) set [member takes_turn]
## to false.
##
## No `class_name` (the CLI class-cache trap): referenced by `preload`.
extends RefCounted

## Stable identifier for the action, such as &"dig" or &"recycle".
var id: StringName
## Translation key of the label shown. The convention is UI_ACTION_<X>.
var label_key: String
## Invoked when the player picks the action. Already bound to its target and actor.
var callable: Callable
## Whether a turn passes once it is done.
var takes_turn: bool


func _init(
	p_id: StringName, p_label_key: String, p_callable: Callable, p_takes_turn := true
) -> void:
	id = p_id
	label_key = p_label_key
	callable = p_callable
	takes_turn = p_takes_turn


## Runs `action`, then lets its turn pass through `ctx`, the [ExplorationContext]. Nothing happens
## while a step is under way: one turn at a time. A coroutine when the action is one (Examine moves
## the camera first), and static because the menu replaces its actions meanwhile.
static func perform(action, ctx) -> void:
	if not action.callable.is_valid():
		return
	if action.takes_turn and ctx != null and not ctx.can_act():
		return
	var done = await action.callable.call()
	if action.takes_turn and ctx != null and not (done is bool and not done):
		ctx.pass_turn()
