## The encounter screen — a 2D overlay above the running exploration scene.
##
## The player's duo is driven by a single [UiAgent]: on each of their turns the
## [EncounterManager] loop suspends, the menu opens, and the submitted choice resumes it.
## Rivals keep the manager's automatic agent. [signal finished] tells [TransitionManager]
## to tear the overlay down and unpause exploration, and hands it how each rival came out.
##
## Layout follows the design doc's mockup (User Interface / Encounters): LOG and MENU top
## left, the turn order across the top with one cell per individual, the rivals' full artwork
## in the centre, and at the bottom a horizontal action bar that gives way to a vertical
## list for sub-choices.
##
## The log is a panel you open rather than a permanent fixture, with the round number
## pinned outside the scroll.
extends CanvasLayer

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const UiAgent := preload("res://scripts/encounter/agents/ui_agent.gd")

## `rivals` is [method EncounterManager.rival_report]: one entry per rival, in the order
## [method begin] received them.
signal finished(result: StringName, rivals: Array)

## Preloaded rather than named: see that script's header.
const TimelineEntry := preload("res://scripts/ui/encounter_timeline_entry.gd")
const MenuPanel := preload("res://scripts/ui/encounter_menu_panel.gd")
const QteOverlay := preload("res://scripts/ui/encounter_qte_overlay.gd")
const DialogueView := preload("res://scripts/ui/encounter_dialogue_view.gd")
const DialogueStep := preload("res://scripts/encounter/dialogue_step.gd")
const Qte := preload("res://scripts/encounter/qte.gd")
const DuoLook := preload("res://scripts/moods/duo_look.gd")
const Mood := preload("res://scripts/moods/mood.gd")
const Layout := preload("res://scripts/ui/encounter_layout.gd")
const HurtFeedback := preload("res://scripts/ui/hurt_feedback.gd")
const DevKeys := preload("res://scripts/ui/dev_keys.gd")
const ActionMenu := preload("res://scripts/ui/encounter_action_menu.gd")

## How far a hurt rival's artwork shakes, in pixels.
const HURT_SHAKE := 14.0
## Between the duo's portraits and the rivals', in pixels, while the turn order is hidden.
const SIDES_GAP := 48.0
## Width of the docked log in the debug view.
const DEBUG_LOG_WIDTH := 380.0
## DEV: where F4 leaves an encounter for, in the debug view, and how long the second press
## confirming it may wait, in seconds.
const SCENARIO_SELECT := TransitionManager.SCENARIO_PICKER
const LEAVE_CONFIRM_TIME := 2.0

## Debug view: shows rivals' density and weakness even when the encyclopaedia would hide
## them, and docks the log permanently to the right edge. None of it is meant for players:
## it starts on in a debug build only, and F1 toggles it only there.
var _debug_view: bool = DevKeys.enabled()

@onready var _manager: EncounterManager = $EncounterManager
@onready var _rivals_row: HBoxContainer = $Root/Rivals
@onready var _timeline_row: HBoxContainer = $Root/Timeline
@onready var _log_button: Button = $Root/Corner/LogButton
@onready var _menu_button: Button = $Root/Corner/MenuButton
@onready var _prompt: Label = $Root/Bottom/Prompt
@onready var _description: Label = $Root/Bottom/Description
@onready var _action_bar: HBoxContainer = $Root/Bottom/ActionBar
@onready var _filters: HFlowContainer = $Root/Bottom/Filters
@onready var _options: VBoxContainer = $Root/Bottom/Options
@onready var _log_panel: PanelContainer = $Root/LogPanel
@onready var _turn_label: Label = $Root/LogPanel/VBox/TurnLabel
@onready var _log: RichTextLabel = $Root/LogPanel/VBox/Log
@onready var _result_label: Label = $Root/Result

## The bottom panel. Built in _ready(), because @onready fields are not resolved yet when
## the members above are initialised.
var _menu: MenuPanel
## What the menu offers and how a choice becomes an action; see `encounter_action_menu.gd`.
var _actions
## What a rival is saying, above the bottom panel's lists.
var _dialogue: DialogueView

var _result := &""
var _rival_report: Array = []
var _awaiting_close := false

## Whose turn it is, or null between choices. The turn order uses it to enlarge a cell.
var _acting_individual: EncounterIndividual = null
## The order the turn-order row last showed, to tell when it changed.
var _shown_order: Array = []
## Where each individual's cell stood on screen, by its centre, as of the last time the row was
## laid out: what a slide starts from. Not read off the cells at rebuild time, since two
## rebuilds can come within one frame, before the first is laid out.
var _cell_centres: Dictionary = {}
## Counts rebuilds, so that a record of the centres waiting for a layout knows it is stale.
var _timeline_build := 0
## When each individual last lost DEN, in msec: what a part of the screen rebuilt since picks the
## shake up from.
var _hurt_at: Dictionary = {}
## Whether the screen is laid out upside down (Tumult); see `encounter_layout.gd`.
var _screen_troubled := false
## When F4 was last pressed, in msec; a second press soon after leaves the encounter.
var _leave_asked_at := -100000

## One agent for the whole duo; [member UiAgent.pending_individual] says whose turn it is.
var _agent := UiAgent.new()

## Player individuals paired with their party slot, so DEN/ETH can be written back to
## [GameSession] when the encounter ends.
var _player_slots: Array = []

## Set by whoever opens the encounter, BEFORE [method begin]: reveals one hidden thing
## on the map behind it. Handed on to [member EncounterManager.map_reveal].
var map_reveal: Callable = Callable()
## Set the same way, and handed on to [member EncounterManager.talker_chance_bonus].
var talker_chance_bonus := 0.0


func _ready() -> void:
	_menu = MenuPanel.new(_prompt, _description, _action_bar, _filters, _options)
	_actions = ActionMenu.new(self, _menu)
	_dialogue = DialogueView.new(_menu)
	$Root/Bottom.add_child(_dialogue)
	$Root/Bottom.move_child(_dialogue, 0)
	# The bottom panel grows upwards with its lists, and the player's log has to stay above it.
	$Root/Bottom.item_rect_changed.connect(_lay_out)


## Closes the menu and hands the screen back to the encounter: the panel empties, the
## screen forgets who was acting, and the target highlight goes out.
func _close_menu() -> void:
	_acting_individual = null
	_menu.clear()
	_clear_highlight()


## Sets up and starts the encounter.
##
## The persistence seam: PLAYER individuals are seeded from their slot's stored DEN/ETH and
## written back at the end ([method _sync_back_to_session]), so damage carries between
## encounters. Rivals keep their own stats.
func begin(
	player_ids: Array,
	rival_ids: Array,
	_completed: Dictionary = {},
	rival_states: Array = [],
	seed: int = -1
) -> void:
	player_poisoned = _read_player_poison()
	player_affliction = _read_player_affliction()
	var player_side: Array = []
	for i in player_ids.size():
		var individual := EncounterManager.make_individual(StringName(player_ids[i]), true)
		if individual:
			player_side.append(individual)
			# 0 is the main character, 1 the teammate. Anything beyond a duo falls back to
			# MAIN, which should not happen.
			var slot := GameSession.PartySlot.TEAMMATE if i == 1 else GameSession.PartySlot.MAIN
			individual.load_persistent_state(GameSession.get_den(slot), GameSession.get_eth(slot))
			individual.affliction = player_affliction
			_player_slots.append({"individual": individual, "slot": slot})
	var rival_side: Array = []
	for i in rival_ids.size():
		var state: Dictionary = rival_states[i] if i < rival_states.size() else {}
		var individual := EncounterManager.make_individual(
			StringName(rival_ids[i]), false, bool(state.get("forlorn", false))
		)
		if individual == null:
			continue
		# Map state: the MAXIMUM is a level design setting (the doc's magnitudes are in
		# GameSession.RIVAL_DEN_*), while the current value carries over damage already
		# taken while exploring. Set the max FIRST — the carry-over clamps to it.
		var map_max: int = int(state.get("max_den", 0))
		if map_max > 0:
			individual.max_den = map_max
			individual.den = map_max
		var map_max_eth: int = int(state.get("max_eth", 0))
		if map_max_eth > 0:
			individual.max_eth = map_max_eth
			individual.eth = map_max_eth
		individual.affliction = state.get("affliction", null)
		individual.is_coal_vetch_agent = bool(state.get("coal_vetch_agent", false))
		if state.get("mood") != null:
			individual.mood = state["mood"]
		else:
			individual.mood = Mood.starting(
				individual.species, Vector2i.ZERO, GameSession.psy_score
			)
			individual.mood.see(individual.species, DuoLook.appearances(), GameSession.costume)
		for object_id in state.get("objects", []):
			individual.carried_objects.append(StringName(object_id))
		individual.objects_known = bool(state.get("objects_known", false))
		var map_den: int = int(state.get("den", 0))
		if map_den > 0:
			individual.load_persistent_state(map_den, int(state.get("eth", individual.eth)))
		rival_side.append(individual)

	_manager.turn_started.connect(_on_turn_started)
	_manager.turn_taken.connect(_on_turn_taken)
	_manager.reaction_noted.connect(_on_reaction_noted)
	_manager.affliction_noted.connect(_on_affliction_noted)
	_manager.line_noted.connect(_on_line_noted)
	_manager.ended.connect(_on_ended)
	_manager.departed.connect(_on_departed)
	_manager.agent_appeared.connect(_on_agent_appeared)
	_manager.ifp_earned.connect(_on_ifp_earned)
	_manager.object_consumed.connect(_on_object_consumed)
	_manager.object_obtained.connect(_on_object_obtained)
	# The manager knows no autoloads, so it is handed a way to resolve object slugs.
	_manager.object_provider = func(id: StringName) -> ObjectData: return GameData.object(id)
	_manager.map_reveal = map_reveal
	_manager.qte_runner = _play_qte
	_manager.costume = GameSession.costume
	_manager.costume_lost.connect(func() -> void: DuoLook.take_off())
	_manager.dialogue_provider = GameData.dialogues_for
	_manager.dialogue_runner = _play_dialogue
	_manager.psy_raised.connect(func(amount: int) -> void: GameSession.psy_score += amount)
	# What the session holds, for the abilities that pay with an object (Altruism): a copy, so
	# nothing in the encounter can change the inventory other than through object_consumed.
	_manager.inventory_view = func() -> Dictionary: return GameSession.inventory.duplicate()
	_manager.page_percent = func(id: StringName) -> int: return GameSession.page_ifp(id)
	_manager.recorded_abilities = func() -> int:
		return GameSession.encyclopaedia.recorded_abilities(GameData.all_species())
	# A negative `seed` means an ordinary encounter, with the turn order drawn at random.
	# Fixing it makes the whole encounter reproducible, which is what the screenshot scene
	# needs for one version to be comparable with the next.
	_manager.setup(
		player_side, rival_side, randi() if seed < 0 else seed, GameSession.completed_species()
	)
	_manager.psy_score = GameSession.psy_score
	_manager.talker_chance_bonus = talker_chance_bonus
	# Spent whether or not PSY makes use of it: the first encounter of a visit happens once.
	var first_encounter := GameSession.take_first_encounter()
	if GameSession.psy_above(4) and player_side.size() > 1:
		_manager.enable_refusal(player_side[1], first_encounter)
	# AFTER setup(), which resets the agents. Only the duo becomes playable.
	_agent.choice_requested.connect(_on_choice_requested)
	for individual in player_side:
		_manager.set_agent(individual, _agent)

	_log_button.pressed.connect(_toggle_log)
	_log_button.text = tr("UI_ENCOUNTER_LOG")
	var encyclopaedia := Button.new()
	encyclopaedia.name = "EncyclopaediaButton"
	encyclopaedia.flat = true
	encyclopaedia.focus_mode = Control.FOCUS_NONE
	encyclopaedia.text = tr("UI_ACTION_ENCYCLOPAEDIA").to_upper()
	encyclopaedia.pressed.connect(func(): TransitionManager.open_encyclopaedia())
	_log_button.get_parent().add_child(encyclopaedia)
	# Not offered until the duo holds it (GameSession.KEY_ITEM_ENCYCLOPAEDIA).
	encyclopaedia.visible = GameSession.has_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA)
	# MENU opens the encounter's pause menu, as Escape does.
	_menu_button.text = tr("UI_ENCOUNTER_MENU")
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.pressed.connect(func() -> void: TransitionManager.open_pause())

	for individual in player_side:
		individual.hurt.connect(_on_hurt)
	_apply_debug_view()
	_build_rival_art(rival_side)
	_refresh_timeline()
	var opening := tr("LOG_ENCOUNTER_OPENING") % [_names(player_side), _names(rival_side)]
	_append("[b]%s[/b]%s\n" % [tr("TERM_ENCOUNTER"), opening])
	_manager.start()


# --- Layout: rival artwork, turn order, log ---


## The rivals' full artwork, centre screen — up to three abreast in the mockup.
func _build_rival_art(rivals: Array) -> void:
	for c in _rivals_row.get_children():
		c.queue_free()
	for r in rivals:
		var individual: EncounterIndividual = r
		var art := TextureRect.new()
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.custom_minimum_size = Vector2(260, 320)
		var path := "res://assets/sprites/spirimonsters/%s.png" % individual.species_id()
		if ResourceLoader.exists(path):
			art.texture = load(path)
		art.set_meta("individual", individual)
		_rivals_row.add_child(art)
		if not individual.hurt.is_connected(_on_hurt):
			individual.hurt.connect(_on_hurt)
		_play_hurt(individual, art)


## An individual lost DEN: its artwork shakes if it is a rival, its cell in the turn order if it is
## a player character.
func _on_hurt(individual: EncounterIndividual) -> void:
	_hurt_at[individual] = Time.get_ticks_msec()
	var row := _timeline_row if individual.is_player else _rivals_row
	for part in row.get_children():
		if not part.is_queued_for_deletion() and part.get_meta("individual", null) == individual:
			_play_hurt(individual, part)


## Plays on `part` what is left of the individual's last hit, if anything is.
func _play_hurt(individual: EncounterIndividual, part: Control) -> void:
	if not _hurt_at.has(individual):
		return
	var elapsed: float = (Time.get_ticks_msec() - _hurt_at[individual]) / 1000.0
	if individual.is_player:
		part.play_hurt(elapsed)
	else:
		HurtFeedback.play(part, &"self_modulate", HURT_SHAKE, elapsed)


## The turn order changed: once the new row is laid out, each cell that changed place slides
## from its old centre to its new one. Only the cells that moved, so the eye goes to them.
## Notes where the cells stand once the row has laid out rebuild number `build`, unless another
## rebuild has come since.
func _record_cell_centres(build: int) -> void:
	await get_tree().process_frame
	if build != _timeline_build:
		return
	_cell_centres.clear()
	for c in _timeline_row.get_children():
		if c.has_meta("individual") and not c.is_queued_for_deletion():
			_cell_centres[c.get_meta("individual")] = c.global_position.x + c.size.x * 0.5


func _slide_moved_cells(old_centres: Dictionary) -> void:
	await get_tree().process_frame  # the row lays its new cells out first
	for c in _timeline_row.get_children():
		if c.is_queued_for_deletion() or not c.has_meta("individual"):
			continue
		var individual = c.get_meta("individual")
		if not old_centres.has(individual):
			continue
		var dx: float = old_centres[individual] - (c.global_position.x + c.size.x * 0.5)
		if absf(dx) > c.size.x * 0.5:
			c.slide_from(dx)
	_timeline_row.modulate.a = 1.0


## Rebuilds the turn order display. Called after every turn, because the order itself can
## change mid-encounter. When it has, the cells that moved slide from where they were.
func _refresh_timeline() -> void:
	# Before the row is emptied: moved while empty, it would keep that size and hang off the screen.
	_trouble_screen()
	var old_centres := _cell_centres.duplicate()
	for c in _timeline_row.get_children():
		# Out of the row at once: freed only at the end of the frame, an old cell would still be
		# laid out beside the new ones and show for a frame.
		_timeline_row.remove_child(c)
		c.queue_free()
	var order := _portraits()
	var reordered := not _shown_order.is_empty() and order != _shown_order
	_shown_order = order.duplicate()
	# A reordered row is hidden for the frame it takes to lay out, so that the moved cells are
	# not seen at their new place before sliding there.
	_timeline_row.modulate.a = 0.0 if reordered else 1.0
	for i in order.size():
		var individual: EncounterIndividual = order[i]
		if not _sees_order() and i > 0 and order[i - 1].is_player and not individual.is_player:
			var gap := Control.new()  # two groups, not a line to read from left to right
			gap.custom_minimum_size.x = SIDES_GAP
			_timeline_row.add_child(gap)
		var entry := TimelineEntry.new()
		entry.set_meta("individual", individual)
		_timeline_row.add_child(entry)
		entry.setup(individual, _shown(individual))
		if individual.is_player:
			_play_hurt(individual, entry)
	if reordered:
		_slide_moved_cells(old_centres)
	_timeline_build += 1
	_record_cell_centres(_timeline_build)
	# A dissolved rival fades, like its cell in the turn order; one that left is gone. Hidden
	# through its alpha rather than `visible`, so the others do not slide along the row.
	for c in _rivals_row.get_children():
		var art := c as TextureRect
		if art and art.has_meta("individual"):
			var rival: EncounterIndividual = art.get_meta("individual")
			art.modulate.a = 0.0 if rival.has_left() else (0.25 if rival.is_dissolved() else 1.0)


## What the players see of an individual. Their own characters' DEN and ETH, always; a rival's once
## its species is in the encyclopaedia ("rival's density and weakness aren't shown in timeline if
## they aren't in the encyclopaedia (yet)"), and its DEN no more above PSY rung 3. On top of that
## comes what abilities hide, on either side (`encounter_sight.gd`). The debug view lifts all of it.
func _sees_den(individual: EncounterIndividual) -> bool:
	if _debug_view:
		return true
	if not individual.is_player and GameSession.psy_above(3):
		return false
	return _knows(individual) and _manager.sight.sees_den(true, individual)


func _sees_eth(individual: EncounterIndividual) -> bool:
	return _debug_view or (_knows(individual) and _manager.sight.sees_eth(true, individual))


## A "weakness resulting from an Ability remain[s] visible" on a rival the encyclopaedia does not
## know, since the players saw it set.
func _sees_weakness(individual: EncounterIndividual) -> bool:
	if _debug_view:
		return true
	return (
		(_knows(individual) or individual.weakness_overridden)
		and _manager.sight.sees_weakness(true, individual, _weakness_of(individual))
	)


func _knows(individual: EncounterIndividual) -> bool:
	return individual.is_player or GameSession.knows_species(individual.species_id())


func _weakness_of(individual: EncounterIndividual) -> GameEnums.Energy:
	return individual.active_weakness(_manager.timeline.position_of(individual))


func _shown(individual: EncounterIndividual) -> TimelineEntry.Shown:
	var shown := TimelineEntry.Shown.new()
	shown.active = individual == _acting_individual
	shown.named = _debug_view
	shown.den = _sees_den(individual)
	shown.eth = _sees_eth(individual)
	shown.weakness = _sees_weakness(individual)
	shown.energy = _weakness_of(individual)
	if individual.is_player:
		shown.den_secret = not _manager.sight.sees_den(false, individual)
		shown.weakness_secret = not _manager.sight.sees_weakness(false, individual, shown.energy)
	return shown


## Whether the row of portraits is the turn order, or only says who is there.
func _sees_order() -> bool:
	return _debug_view or _manager.sight.sees_order(true)


## Everyone in the turn order. In that order, or in the one they came into the encounter in while
## the players cannot see it: the duo, then the rivals.
func _portraits() -> Array:
	if _manager.timeline == null:
		return []
	var order: Array = _manager.timeline.order
	if _sees_order():
		return order
	return (_manager.all_players + _manager.all_rivals).filter(func(i): return order.has(i))


## PSY rung 4: is the player poisoned, read from the exploration actor the encounter opened
## from. Set directly by tests, which have no exploration behind them.
var player_poisoned := false

## The duo's afflictions, the very object the exploration actor holds, so that what the encounter
## uses up of them is used up on the map too. Null with no exploration behind the encounter.
var player_affliction = null


func _read_player_affliction():
	var pl := get_tree().get_first_node_in_group("player")
	var aff = pl.get("affliction") if pl != null else null
	return aff if aff != null and aff.is_afflicted() else null


## An affliction acted: a line under the turn, and the poison flag follows the poison itself, so
## that the PSY rung 4 refusal ends with it.
func _on_affliction_noted(_individual: EncounterIndividual, line: String) -> void:
	_append("    [color=#b9b9c4]%s[/color]" % line)
	_read_poison_left()
	_refresh_timeline()


func _read_poison_left() -> void:
	if player_affliction != null:
		player_poisoned = player_affliction.has_poison()


func _on_line_noted(line: String) -> void:
	_append("    [color=#b9b9c4]%s[/color]" % line)


func _read_player_poison() -> bool:
	var pl := get_tree().get_first_node_in_group("player")
	var aff = pl.get("affliction") if pl != null else null
	return aff != null and aff.has_poison()


## Shows the warning when a forbidden action is tried. Returns true if it was refused.
func _refuse_if_poisoned() -> bool:
	if not GameSession.psy_forbids_while_poisoned(player_poisoned):
		return false
	var warning := tr("UI_PSY_POISON_FORBIDS")
	_menu.set_description(warning)
	_append("[i]%s[/i]\n" % warning)
	return true


func _toggle_log() -> void:
	_log_panel.visible = not _log_panel.visible
	_lay_out()
	_update_turn_label()


func _update_turn_label() -> void:
	if not _log_panel.visible:
		return
	_turn_label.text = tr("UI_ENCOUNTER_TURN") % _manager.round_number
	if _debug_view:
		_turn_label.text += "  ·  " + tr("UI_ENCOUNTER_DEV_KEYS")


## Applies or removes the debug layout: the log docked to the right edge and permanently
## open, instead of the modal centre panel the LOG button opens.
func _apply_debug_view() -> void:
	if _debug_view:
		_log_panel.anchor_left = 1.0
		_log_panel.anchor_top = 0.0
		_log_panel.anchor_right = 1.0
		_log_panel.anchor_bottom = 1.0
		_log_panel.offset_left = -DEBUG_LOG_WIDTH
		_log_panel.offset_top = 12.0
		_log_panel.offset_right = -12.0
		_log_panel.offset_bottom = -12.0
		_log_panel.visible = true
	else:
		# Back to the centred panel the scene defines.
		_log_panel.anchor_left = 0.5
		_log_panel.anchor_top = 0.5
		_log_panel.anchor_right = 0.5
		_log_panel.anchor_bottom = 0.5
		_log_panel.offset_left = -420.0
		_log_panel.offset_top = -240.0
		_log_panel.offset_right = 420.0
		_log_panel.offset_bottom = 200.0
		_log_panel.visible = false
	_lay_out()
	_update_turn_label()


func _lay_out() -> void:
	var reserved := DEBUG_LOG_WIDTH if _debug_view and _log_panel.visible else 0.0
	Layout.apply($Root, _debug_view, reserved, _screen_troubled)


## Tumult: turns the screen upside down, or back, when that has changed.
func _trouble_screen() -> void:
	if _manager.sight.screen_troubled() != _screen_troubled:
		_screen_troubled = not _screen_troubled
		_lay_out()


func _toggle_debug_view() -> void:
	_debug_view = not _debug_view
	_apply_debug_view()
	_refresh_timeline()


# --- The menu: actions -> (abilities) -> targets, in `encounter_action_menu.gd` ---


func _on_choice_requested(individual: EncounterIndividual, manager: EncounterManager) -> void:
	_acting_individual = individual
	# The active individual's cell changes size, and effects that ran out as its turn began
	# have to disappear from the strip.
	_refresh_timeline()
	_update_turn_label()  # a new round may have begun since the last turn was shown
	_actions.show_actions(individual, manager)


## A target as the lists show it: its name, which a number tells from its namesakes, and its DEN
## where the turn order shows it too ([method _sees_den]).
func _target_label(target: EncounterIndividual) -> String:
	var label := target.display_name()
	if _sees_den(target):
		label += " — %s %d/%d" % [tr("TERM_DEN"), target.den, target.max_den]
	return label


## Brightens the aimed-at rival's artwork and dims the rest.
func _highlight_target(target: EncounterIndividual) -> void:
	for c in _rivals_row.get_children():
		var art := c as TextureRect
		if art == null or not art.has_meta("individual"):
			continue
		var rival: EncounterIndividual = art.get_meta("individual")
		if rival.is_dissolved() or rival.has_left():
			continue
		art.modulate = Color(1, 1, 1) if rival == target else Color(0.55, 0.55, 0.6)


func _clear_highlight() -> void:
	for c in _rivals_row.get_children():
		var art := c as TextureRect
		if art and art.has_meta("individual"):
			var rival: EncounterIndividual = art.get_meta("individual")
			if not rival.has_left():
				art.modulate = Color(1, 1, 1)


## Slick Merchant's Run Away: puts the QTE on screen and waits for it. See `qte.gd`.
func _play_qte(individual: EncounterIndividual) -> bool:
	var overlay := QteOverlay.new()
	$Root.add_child(overlay)
	return await overlay.play(Qte.from_balance(), tr("UI_QTE_PROMPT") % individual.display_name())


## One moment of a dialogue, on screen until the player has answered. A trial is the one quick-time
## event there is.
func _play_dialogue(step: DialogueStep) -> int:
	_highlight_target(step.rival)
	if step.kind != DialogueStep.Kind.TRIAL:
		return await _dialogue.play(step, _debug_view)
	_dialogue.close()
	var overlay := QteOverlay.new()
	$Root.add_child(overlay)
	var prompt := tr("UI_DIALOGUE_TRIAL") % step.rival.display_name()
	return 1 if await overlay.play(step.qte, prompt) else 0


func _submit(action: EncounterAction) -> void:
	_close_menu()
	_agent.submit(action)


func _on_turn_taken(
	individual: EncounterIndividual, action: EncounterAction, lines: PackedStringArray
) -> void:
	# One readable header per turn, with the effects indented under it. An ability like
	# Opening up Closing produces several — damage, damage, flee — and this way they read
	# as ONE action instead of a stack of identically prefixed lines.
	if _dialogue.visible:
		_dialogue.close()
		_clear_highlight()
	_append("[b]%s[/b] — %s" % [individual.display_name(), _action_verb(individual, action)])
	for l in lines:
		_append("    [color=#b9b9c4]%s[/color]" % l)
	_flush_gains()
	_read_poison_left()  # a tea drop may have cured it
	# DEN, ETH, dissolutions and reordering may all have moved.
	_refresh_timeline()
	_update_turn_label()


## An ability that was watching reacted: its lines go under the turn that set it off, under the
## name of the one who reacted.
func _on_reaction_noted(
	reactor: EncounterIndividual, ability: AbilityData, lines: PackedStringArray
) -> void:
	for l in lines:
		_append(
			(
				"    [color=#b9b9c4]%s[/color]"
				% (tr("LOG_LINE_ABILITY") % [reactor.display_name(), tr(ability.name_key()), l])
			)
		)
	_refresh_timeline()


## The action's translated name, for the log header. `action.label()` is now only used by
## the manager's own debug log, where a raw id is what you want.
func _action_verb(individual: EncounterIndividual, action: EncounterAction) -> String:
	match action.kind:
		EncounterAction.Kind.ABILITY:
			return tr(action.ability.name_key()) if action.ability else "?"
		EncounterAction.Kind.MEDITATE:
			return tr("UI_ENCOUNTER_ACTION_MEDITATE")
		EncounterAction.Kind.TALK:
			return tr("UI_ENCOUNTER_ACTION_TALK")
		EncounterAction.Kind.EXAMINE:
			return tr("UI_ENCOUNTER_ACTION_EXAMINE")
		EncounterAction.Kind.USE_OBJECT:
			# Which of the two it was, since the log would otherwise only say "Objects".
			var given: bool = (
				not action.targets.is_empty()
				and action.targets[0].is_player != individual.is_player
			)
			return tr("UI_ENCOUNTER_LOG_GIVE_OBJECT" if given else "UI_ENCOUNTER_LOG_USE_OBJECT")
		EncounterAction.Kind.FLEE:
			return tr("UI_ENCOUNTER_ACTION_FLEE")
		EncounterAction.Kind.STEAL:
			return tr("UI_ENCOUNTER_ACTION_STEAL")
		_:
			return tr("UI_ENCOUNTER_ACTION_PASS")


## Set between a turn's start and its header in the log: gains wait in [member _held_gains].
var _turn_pending := false
var _held_gains: Array[String] = []


## The manager announces IFP; this is where they reach the encyclopaedia, with the
## restrictions [method GameSession.award_ifp] already enforces.
func _on_ifp_earned(
	species_id: StringName,
	action: GameEnums.IfpAction,
	is_forlorn: bool,
	dialogue_effective: bool,
	yield_factor: float
) -> void:
	var gained := GameSession.award_ifp(
		species_id, action, is_forlorn, dialogue_effective, yield_factor
	)
	if gained > 0:
		var sp: SpeciesData = GameData.species(species_id)
		var sp_name := tr(sp.name_key()) if sp else String(species_id)
		var gain := tr("LOG_LINE_IFP") % [gained, sp_name]
		var line := "    [color=#c9b060][i]%s[/i][/color]" % gain
		if _turn_pending:
			_held_gains.append(line)
		else:
			_append(line)


func _on_turn_started(_individual: EncounterIndividual) -> void:
	_turn_pending = true


## The IFP earned while a turn was being resolved, now that its header is in the log.
func _flush_gains() -> void:
	_turn_pending = false
	for line in _held_gains:
		_append(line)
	_held_gains.clear()


## "Objects are all consumable items (removed from inventory after use)".
func _on_object_consumed(object_id: StringName) -> void:
	GameSession.remove_object(object_id)


## Steal: the object taken from a rival goes into the inventory.
func _on_object_obtained(object_id: StringName) -> void:
	GameSession.add_object(object_id)


## The Coal Vetch's agent joined the rivals: shown centre screen and in the turn order.
func _on_agent_appeared(_cause: StringName) -> void:
	_build_rival_art(_manager.all_rivals)
	_refresh_timeline()


## Someone left before the end: the turn order and the artwork no longer show them.
func _on_departed(_individual: EncounterIndividual, _reason: StringName) -> void:
	_refresh_timeline()


func _on_ended(result: StringName) -> void:
	_flush_gains()
	_result = result
	# Read now: the manager releases its individuals' cross references right after this signal,
	# and exploration only gets the report once the player has closed the screen.
	_rival_report = _manager.rival_report()
	_close_menu()
	_manager.sight.clear()  # every trouble lasts until the encounter's end at most
	# The FDE counter — the hidden "murderous spree". Dissolving EVERY rival increments it; any
	# other outcome resets it, a rival that fled or was pacified included.
	GameSession.register_encounter_end(
		_manager.all_rivals.all(func(rival): return rival.is_dissolved())
	)
	_sync_back_to_session()
	_append("\n[b]→ %s[/b]" % tr("UI_ENCOUNTER_RESULT_%s" % result.to_upper()))
	_refresh_timeline()
	if _result_label:
		_result_label.text = (
			tr("UI_ENCOUNTER_RESULT_%s" % result.to_upper()) + "\n" + tr("UI_ENCOUNTER_CONTINUE")
		)
	_awaiting_close = true


## Writes the player individuals' final DEN/ETH back to [GameSession], which is what makes
## damage persist between encounters. Rivals are left alone.
func _sync_back_to_session() -> void:
	for entry in _player_slots:
		var character: EncounterIndividual = entry["individual"]
		var slot: GameSession.PartySlot = entry["slot"]
		GameSession.set_den(slot, character.den)
		GameSession.set_eth(slot, character.eth)


func _unhandled_input(event: InputEvent) -> void:
	if DevKeys.pressed(event, KEY_F1):
		_toggle_debug_view()
		get_viewport().set_input_as_handled()
		return
	if _debug_view and DevKeys.pressed(event, KEY_F2):
		_debug_pacify_rivals()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and _log != null:
		if event.keycode == KEY_PAGEUP or event.keycode == KEY_PAGEDOWN:
			_scroll_log(-1 if event.keycode == KEY_PAGEUP else 1)
			get_viewport().set_input_as_handled()
			return
	# DEV, F4: straight back to the scenario picker, once what was to be tried has been tried.
	# The encounter is dropped, not finished: nothing is reported to the map, which goes too.
	if _debug_view and DevKeys.pressed(event, KEY_F4):
		get_viewport().set_input_as_handled()
		# Dropping an encounter cannot be undone: a first press only asks, a second within
		# LEAVE_CONFIRM_TIME seconds leaves.
		var now := Time.get_ticks_msec()
		if now - _leave_asked_at <= LEAVE_CONFIRM_TIME * 1000.0:
			TransitionManager.abandon_encounter(SCENARIO_SELECT)
		else:
			_leave_asked_at = now
			_append("    [color=#b9b9c4]%s[/color]" % tr("LOG_DEV_LEAVE_CONFIRM"))
		return
	if (
		_awaiting_close
		and (
			event.is_action_pressed("ui_accept")
			or event.is_action_pressed("ui_cancel")
			or (event is InputEventMouseButton and event.pressed)
		)
	):
		_awaiting_close = false
		# Handled BEFORE emitting: `finished` wakes exploration up within this very event, and the
		# key would carry on to it. Space is also `interact` there, which confirmed whatever the
		# action menu had selected — after a flight, on a tile with nothing else, that was MENU,
		# and the scenario was left. Escape would have toggled the mouse capture.
		get_viewport().set_input_as_handled()
		finished.emit(_result, _rival_report)


## Debug view, F2: every rival still here is pacified, and the acting character passes.
##
## Few dialogues are written: this key is how the way out a satisfied rival takes,
## [method EncounterManager.pacify], gets walked from start to finish with any variety, all the way
## back to the map. Only while a character is choosing: that is when the
## loop is suspended, so nothing is resolving underneath.
func _debug_pacify_rivals() -> void:
	if _acting_individual == null:
		return
	for r in _manager.rivals.duplicate():
		if not r.is_dissolved():
			_manager.pacify(r)
			_append("    [color=#b9b9c4]%s[/color]" % (tr("LOG_DEV_PACIFIED") % r.display_name()))
	_submit(EncounterAction.of_kind(EncounterAction.Kind.PASS))


## Scrolls the log by most of its height: -1 up, 1 down. The mouse wheel works too, the cursor
## being free during an encounter.
func _scroll_log(direction: int) -> void:
	var bar := _log.get_v_scroll_bar()
	bar.value += direction * _log.size.y * 0.8


func _append(line: String) -> void:
	if _log:
		_log.append_text(line + "\n")


func _names(individuals: Array) -> String:
	return ", ".join(individuals.map(func(individual): return individual.display_name()))
