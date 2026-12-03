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

## `rivals` is [method EncounterManager.rival_report]: one entry per rival, in the order
## [method begin] received them.
signal finished(result: StringName, rivals: Array)

## Preloaded rather than named: see that script's header.
const TimelineEntry := preload("res://scripts/ui/encounter_timeline_entry.gd")
const MenuPanel := preload("res://scripts/ui/encounter_menu_panel.gd")
const QteOverlay := preload("res://scripts/ui/encounter_qte_overlay.gd")
const Qte := preload("res://scripts/encounter/qte.gd")
const Layout := preload("res://scripts/ui/encounter_layout.gd")
const DevKeys := preload("res://scripts/ui/dev_keys.gd")

## Width of the docked log in the debug view.
const DEBUG_LOG_WIDTH := 380.0
## DEV: where F4 leaves an encounter for, in the debug view, and how long the second press
## confirming it may wait, in seconds.
const SCENARIO_SELECT := "res://scenes/dev/scenario_select.tscn"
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
@onready var _options: VBoxContainer = $Root/Bottom/Options
@onready var _log_panel: PanelContainer = $Root/LogPanel
@onready var _turn_label: Label = $Root/LogPanel/VBox/TurnLabel
@onready var _log: RichTextLabel = $Root/LogPanel/VBox/Log
@onready var _result_label: Label = $Root/Result

## The bottom panel. Built in _ready(), because @onready fields are not resolved yet when
## the members above are initialised.
var _menu: MenuPanel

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
## When F4 was last pressed, in msec; a second press soon after leaves the encounter.
var _leave_asked_at := -100000

## One agent for the whole duo; [member UiAgent.pending_individual] says whose turn it is.
var _agent := UiAgent.new()

## Player individuals paired with their party slot, so DEN/ETH can be written back to
## [GameSession] when the encounter ends.
var _player_slots: Array = []

## [bridges] Set by whoever opens the encounter, BEFORE [method begin]: reveals one hidden thing
## on the map behind it. Handed on to [member EncounterManager.map_reveal].
var map_reveal: Callable = Callable()


func _ready() -> void:
	_menu = MenuPanel.new(_prompt, _description, _action_bar, _options)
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
	var pf: Array = []
	for i in player_ids.size():
		var f := EncounterManager.make_individual(StringName(player_ids[i]), true)
		if f:
			pf.append(f)
			# 0 is the main character, 1 the teammate. Anything beyond a duo falls back to
			# MAIN, which should not happen.
			var slot := GameSession.PartySlot.TEAMMATE if i == 1 else GameSession.PartySlot.MAIN
			f.load_persistent_state(GameSession.get_den(slot), GameSession.get_eth(slot))
			f.affliction = player_affliction
			_player_slots.append({"individual": f, "slot": slot})
	var rf: Array = []
	for i in rival_ids.size():
		var state: Dictionary = rival_states[i] if i < rival_states.size() else {}
		var f := EncounterManager.make_individual(
			StringName(rival_ids[i]), false, bool(state.get("forlorn", false))
		)
		if f == null:
			continue
		# Map state: the MAXIMUM is a level design setting (the doc's magnitudes are in
		# GameSession.RIVAL_DEN_*), while the current value carries over damage already
		# taken while exploring. Set the max FIRST — the carry-over clamps to it.
		var map_max: int = int(state.get("max_den", 0))
		if map_max > 0:
			f.max_den = map_max
			f.den = map_max
		var map_max_eth: int = int(state.get("max_eth", 0))
		if map_max_eth > 0:
			f.max_eth = map_max_eth
			f.eth = map_max_eth
		f.talk_chance_malus = float(state.get("talk_malus", 0.0))
		f.affliction = state.get("affliction", null)
		for object_id in state.get("objects", []):
			f.carried_objects.append(StringName(object_id))
		f.objects_known = bool(state.get("objects_known", false))
		var map_den: int = int(state.get("den", 0))
		if map_den > 0:
			f.load_persistent_state(map_den, int(state.get("eth", f.eth)))
		rf.append(f)

	_manager.turn_started.connect(_on_turn_started)
	_manager.turn_taken.connect(_on_turn_taken)
	_manager.reaction_noted.connect(_on_reaction_noted)
	_manager.affliction_noted.connect(_on_affliction_noted)
	_manager.line_noted.connect(_on_line_noted)
	_manager.ended.connect(_on_ended)
	_manager.departed.connect(_on_departed)
	_manager.ifp_earned.connect(_on_ifp_earned)
	_manager.object_consumed.connect(_on_object_consumed)
	_manager.object_obtained.connect(_on_object_obtained)
	# The manager knows no autoloads, so it is handed a way to resolve object slugs.
	_manager.object_provider = func(id: StringName) -> ObjectData: return GameData.object(id)
	_manager.map_reveal = map_reveal  # [bridges]
	_manager.qte_runner = _play_qte  # [bridges]
	# What the session holds, for the abilities that pay with an object (Altruism): a copy, so
	# nothing in the encounter can change the inventory other than through object_consumed.
	_manager.inventory_view = func() -> Dictionary: return GameSession.inventory.duplicate()
	# A negative `seed` means an ordinary encounter, with the turn order drawn at random.
	# Fixing it makes the whole encounter reproducible, which is what the screenshot scene
	# needs for one version to be comparable with the next.
	_manager.setup(pf, rf, randi() if seed < 0 else seed, GameSession.completed_species())
	_manager.psy_score = GameSession.psy_score
	# Spent whether or not PSY makes use of it: the first encounter of a visit happens once.
	var first_encounter := GameSession.take_first_encounter()
	if GameSession.psy_above(4) and pf.size() > 1:
		_manager.enable_refusal(pf[1], first_encounter)
	# AFTER setup(), which resets the agents. Only the duo becomes playable.
	_agent.choice_requested.connect(_on_choice_requested)
	for f in pf:
		_manager.set_agent(f, _agent)

	_log_button.pressed.connect(_toggle_log)
	_log_button.text = tr("UI_ENCOUNTER_LOG")
	var encyclopaedia := Button.new()
	encyclopaedia.name = "EncyclopaediaButton"
	encyclopaedia.flat = true
	encyclopaedia.focus_mode = Control.FOCUS_NONE
	encyclopaedia.text = tr("UI_ACTION_ENCYCLOPAEDIA").to_upper()
	encyclopaedia.pressed.connect(func(): TransitionManager.open_encyclopaedia())
	_log_button.get_parent().add_child(encyclopaedia)
	# MENU opens the encounter's pause menu, as Escape does.
	_menu_button.text = tr("UI_ENCOUNTER_MENU")
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.pressed.connect(func() -> void: TransitionManager.open_pause())

	_apply_debug_view()
	_build_rival_art(rf)
	_refresh_timeline()
	var opening := tr("LOG_ENCOUNTER_OPENING") % [_names(pf), _names(rf)]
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
	var old_centres := _cell_centres.duplicate()
	for c in _timeline_row.get_children():
		# Out of the row at once: freed only at the end of the frame, an old cell would still be
		# laid out beside the new ones and show for a frame.
		_timeline_row.remove_child(c)
		c.queue_free()
	var order: Array = _manager.timeline.order if _manager.timeline else []
	var reordered := not _shown_order.is_empty() and order != _shown_order
	_shown_order = order.duplicate()
	# A reordered row is hidden for the frame it takes to lay out, so that the moved cells are
	# not seen at their new place before sliding there.
	_timeline_row.modulate.a = 0.0 if reordered else 1.0
	for i in order.size():
		var individual: EncounterIndividual = order[i]
		var entry := TimelineEntry.new()
		entry.set_meta("individual", individual)
		_timeline_row.add_child(entry)
		var position := _manager.timeline.position_of(individual)
		entry.setup(
			individual,
			_knows(individual),
			individual == _acting_individual,
			individual.active_weakness(position),
			_debug_view,
			_hides_den(individual)
		)
	if reordered:
		_slide_moved_cells(old_centres)
	_timeline_build += 1
	_record_cell_centres(_timeline_build)
	# A dissolved rival fades, like its cell in the turn order; one that left is gone. Hidden
	# through its alpha rather than `visible`, so the others do not slide along the row.
	for c in _rivals_row.get_children():
		var art := c as TextureRect
		if art and art.has_meta("individual"):
			var f: EncounterIndividual = art.get_meta("individual")
			art.modulate.a = 0.0 if f.has_left() else (0.25 if f.is_dissolved() else 1.0)


## Whether the species is in the encyclopaedia at all, which is what the doc makes the
## display of a rival's density and weakness depend on. The debug view lifts the veil.
func _knows(individual: EncounterIndividual) -> bool:
	return _debug_view or individual.is_player or GameSession.knows_species(individual.species_id())


## PSY rung 3 (PSY above 30): a rival's density is no longer shown in encounters. The debug
## view lifts it, like the encyclopaedia veil.
func _hides_den(individual: EncounterIndividual) -> bool:
	return not _debug_view and not individual.is_player and GameSession.psy_above(3)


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
	if player_affliction != null:
		player_poisoned = player_affliction.has_poison()
	_refresh_timeline()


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
	Layout.apply($Root, _debug_view, reserved)


func _toggle_debug_view() -> void:
	_debug_view = not _debug_view
	_apply_debug_view()
	_refresh_timeline()


# --- The menu: actions -> (abilities) -> targets ---
#
# The action list comes from the design doc, and so does the display rule: "Unusable
# actions remain visible in the list, but greyed" — grey them, never hide them. The "…"
# action is added ON TOP, and only when nothing else is available at all.
#
# Flee and Steal are NOT base actions: a talent ADDS them, replacing Talk or Use Ability.
# [method EncounterManager.menu_kinds] applies the individual's talents and returns what is
# actually on offer; an action a talent removed is ABSENT, not greyed, because the talent
# replaces it rather than forbidding it.


func _on_choice_requested(individual: EncounterIndividual, manager: EncounterManager) -> void:
	_acting_individual = individual
	# The active individual's cell changes size, and effects that ran out as its turn began
	# have to disappear from the strip.
	_refresh_timeline()
	_update_turn_label()  # a new round may have begun since the last turn was shown
	_show_actions(individual, manager)


## The mockup's horizontal action bar, in its order:
## MEDITATE · CHALLENGE · TALK · EXAMINE · OBJECTS.
func _show_actions(individual: EncounterIndividual, manager: EncounterManager) -> void:
	_menu.set_prompt(
		(
			tr("UI_ENCOUNTER_CHOOSE_ACTION")
			% [individual.display_name(), individual.eth, individual.max_eth]
		)
	)
	_menu.clear_options()
	_menu.clear_bar()
	_menu.set_description("")
	var foes := manager.living_opponents(individual)
	# Base actions AFTER the talents have had their say.
	var kinds := manager.menu_kinds(individual)

	# Meditate costs nothing, needs no target, and no talent removes it — the player's
	# safety net.
	_menu.add_bar_action(
		tr("UI_ENCOUNTER_ACTION_MEDITATE"),
		true,
		func():
			if not _refuse_if_poisoned():
				_submit(EncounterAction.of_kind(EncounterAction.Kind.MEDITATE, [individual]))
	)
	if kinds.has(EncounterAction.Kind.ABILITY):
		_menu.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_ABILITY"),
			not manager.usable_abilities(individual).is_empty(),
			func(): _show_abilities(individual, manager)
		)
	if kinds.has(EncounterAction.Kind.TALK):
		# Serene Waves widens Talk to the teammate.
		var talkable := manager.talk_targets(individual)
		_menu.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_TALK"),
			not talkable.is_empty(),
			func():
				_pick_target(
					individual,
					manager,
					EncounterAction.Kind.TALK,
					tr("UI_ENCOUNTER_ACTION_TALK"),
					talkable
				)
		)
	if kinds.has(EncounterAction.Kind.EXAMINE):
		_menu.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_EXAMINE"),
			not foes.is_empty(),
			func():
				_pick_target(
					individual,
					manager,
					EncounterAction.Kind.EXAMINE,
					tr("UI_ENCOUNTER_ACTION_EXAMINE"),
					foes
				)
		)
	_menu.add_bar_action(
		tr("UI_ENCOUNTER_ACTION_OBJECT"),
		not GameSession.inventory.is_empty(),
		func():
			if not _refuse_if_poisoned():
				_show_objects(individual, manager)
	)
	# Actions a talent added; never available by default.
	if kinds.has(EncounterAction.Kind.FLEE):
		# Run Away takes no target: the character leaves, its teammate stays. Greyed when a talent charges
		# ETH for it that the character does not have (Slick Merchant).
		_menu.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_FLEE"),
			individual.eth >= manager.flee_cost(individual),
			func(): _submit(EncounterAction.of_kind(EncounterAction.Kind.FLEE))
		)
	if kinds.has(EncounterAction.Kind.STEAL):
		# Steal aims at a rival, like Examine.
		_menu.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_STEAL"),
			not foes.is_empty(),
			func():
				_pick_target(
					individual,
					manager,
					EncounterAction.Kind.STEAL,
					tr("UI_ENCOUNTER_ACTION_STEAL"),
					foes
				)
		)

	var first := _menu.first_enabled_bar_action()
	if first == null:
		# "If for some reason no action is available (not even Meditate), a '…' action is
		# added on top of the list" — passes the turn without losing your place in the
		# order.
		var pass_btn := _menu.add_bar_action(
			tr("UI_ENCOUNTER_ACTION_PASS"),
			true,
			func(): _submit(EncounterAction.of_kind(EncounterAction.Kind.PASS))
		)
		_menu.move_bar_action_first(pass_btn)
		first = pass_btn
	_menu.show_bar(true)
	first.grab_focus()  # the mockup frames "TALK": there is always a visible focus


## Picks the target of a non-combat action: immediate when there is only one, a choice
## otherwise. Used by Talk, Examine and Steal.
func _pick_target(
	individual: EncounterIndividual,
	manager: EncounterManager,
	kind: EncounterAction.Kind,
	title: String,
	targets: Array
) -> void:
	if targets.size() <= 1:
		_submit(EncounterAction.of_kind(kind, targets))
		return
	_show_targets(
		title,
		targets,
		func(t): return EncounterAction.of_kind(kind, [t]),
		func(): _show_actions(individual, manager)
	)


func _show_abilities(individual: EncounterIndividual, manager: EncounterManager) -> void:
	_menu.set_prompt(
		(
			tr("UI_ENCOUNTER_CHOOSE_ABILITY")
			% [individual.display_name(), individual.eth, individual.max_eth]
		)
	)
	_menu.begin_submenu()
	# Unaffordable abilities stay visible and greyed: the player should see what their ETH
	# is costing them, not infer it from a list that quietly shrinks.
	for a in manager.encounter_abilities(individual):
		var ability: AbilityData = a
		# The mockup's "ability description text area": the description follows the focus.
		var btn := _menu.add_described_option(
			_ability_label(ability),
			_ability_description(ability),
			func(): _on_ability_chosen(individual, manager, ability)
		)
		_menu.set_energy_icon(btn, ability.energy)
		btn.disabled = not manager.can_play(individual, ability)
	_menu.add_option(tr("UI_ENCOUNTER_BACK"), func(): _show_actions(individual, manager))
	_menu.focus_first_option()


## The inventory, in an encounter. The target may be oneself or the teammate ("Use") or a
## rival ("Give"), so both sides are offered — unlike ability targeting.
func _show_objects(individual: EncounterIndividual, manager: EncounterManager) -> void:
	_menu.set_prompt(tr("UI_ENCOUNTER_CHOOSE_OBJECT") % individual.display_name())
	_menu.begin_submenu()
	_list_inventory(func(id): _on_object_chosen(individual, manager, id))
	_menu.add_option(tr("UI_ENCOUNTER_BACK"), func(): _show_actions(individual, manager))
	_menu.focus_first_option()


## One option per stack in the inventory, its description following the focus; `on_pick` is given
## the slug of the one pressed.
func _list_inventory(on_pick: Callable) -> void:
	for id in GameSession.inventory:
		var obj: ObjectData = GameData.object(id)
		if obj == null:
			continue  # an inventory slug with no ObjectData behind it; we do not invent one
		var object_id: StringName = id
		_menu.add_described_option(
			"%s ×%d" % [tr(obj.name_key()), GameSession.inventory[id]],
			_object_description(obj),
			func(): on_pick.call(object_id)
		)


## The object's description, or nothing when the design doc gives none — most objects have one.
func _object_description(obj: ObjectData) -> String:
	var key := obj.description_key()
	var text := tr(key)
	return "" if text == key else text


func _on_object_chosen(
	individual: EncounterIndividual, manager: EncounterManager, object_id: StringName
) -> void:
	var obj: ObjectData = GameData.object(object_id)
	_show_object_targets(individual, manager, obj)


## Where the object goes. The doc's rule is "Use if target is player character, Give if target is
## rival", and one list of names hid that choice: every option now says which it is. Characters
## come first — using it is the common case — and the description under the list says what each
## choice does.
func _show_object_targets(
	individual: EncounterIndividual, manager: EncounterManager, obj: ObjectData
) -> void:
	_menu.set_prompt(tr("UI_ENCOUNTER_USE_OR_GIVE") % tr(obj.name_key()))
	_menu.begin_submenu()
	var own_side: Array = [individual]
	for f in manager.allies_of(individual):
		if f != individual and not f.is_dissolved():
			own_side.append(f)
	var use_hint := _object_description(obj)
	var give_hint := tr("UI_ENCOUNTER_GIVE_HINT")
	for t in own_side + manager.living_opponents(individual):
		var target: EncounterIndividual = t
		var giving := target.is_player != individual.is_player
		var verb := tr("UI_ENCOUNTER_GIVE_TO" if giving else "UI_ENCOUNTER_USE_ON")
		var btn := _menu.add_option(
			verb % _target_label(target),
			func():
				var a := EncounterAction.of_kind(EncounterAction.Kind.USE_OBJECT, [target])
				a.object_id = obj.id
				_submit(a)
		)
		var hint := give_hint if giving else use_hint
		btn.focus_entered.connect(
			func():
				_highlight_target(target)
				_menu.set_description(hint)
		)
		btn.mouse_entered.connect(
			func():
				_highlight_target(target)
				_menu.set_description(hint)
		)
	_menu.add_option(tr("UI_ENCOUNTER_BACK"), func(): _show_objects(individual, manager))
	_menu.focus_first_option()


## The ability's description, or "" while the .po files have none for it — most abilities have
## no text yet, and the description area then stays hidden rather than showing the raw key.
func _ability_description(ability: AbilityData) -> String:
	var text := tr(ability.desc_key())
	return "" if text == ability.desc_key() else text


func _ability_label(ability: AbilityData) -> String:
	var name := tr(ability.name_key())
	# Energies with no icon are named in the label instead, so the energy is never a
	# mystery.
	if ability.energy == GameEnums.Energy.RANDOM:
		name += " " + tr("UI_ENERGY_RANDOM")
	elif ability.energy == GameEnums.Energy.VARIABLE:
		name += " " + tr("UI_ENERGY_VARIABLE")
	return name if ability.eth_cost() == 0 else "%s — ETH %d" % [name, ability.eth_cost()]


func _on_ability_chosen(
	individual: EncounterIndividual, manager: EncounterManager, ability: AbilityData
) -> void:
	if EffectCatalog.script_for(ability).picks_object():
		_show_sacrifice(individual, manager, ability)
	else:
		_aim_ability(individual, manager, ability)


## Altruism: "Destroys an item from inventory (user-picked)". The object comes first, then the
## target if there is a choice of one.
func _show_sacrifice(
	individual: EncounterIndividual, manager: EncounterManager, ability: AbilityData
) -> void:
	_menu.set_prompt(tr("UI_ENCOUNTER_CHOOSE_SACRIFICE") % tr(ability.name_key()))
	_menu.begin_submenu()
	_list_inventory(func(id): _aim_ability(individual, manager, ability, id))
	_menu.add_option(tr("UI_ENCOUNTER_BACK"), func(): _show_abilities(individual, manager))
	_menu.focus_first_option()


## Submits the ability, after a choice of target if there is one to make. `object_id` is the object
## picked for an ability that destroys one.
func _aim_ability(
	individual: EncounterIndividual,
	manager: EncounterManager,
	ability: AbilityData,
	object_id: StringName = &""
) -> void:
	var make := func(chosen: Array) -> EncounterAction:
		var action := EncounterAction.use_ability(ability, chosen)
		action.object_id = object_id
		return action
	var targets := manager.candidate_targets(individual, ability)
	if targets.size() <= 1:
		# One target, or none left: nothing to choose.
		_submit(make.call(targets))
		return
	var back := func():
		if object_id == &"":
			_show_abilities(individual, manager)
		else:
			_show_sacrifice(individual, manager, ability)
	_show_targets(tr(ability.name_key()), targets, func(t): return make.call([t]), back)


## The generic targeting step. `make_action` builds the action for whichever target is
## picked; `on_back` reopens the menu it came from.
func _show_targets(title: String, targets: Array, make_action: Callable, on_back: Callable) -> void:
	_menu.set_prompt(tr("UI_ENCOUNTER_CHOOSE_TARGET") % title)
	_menu.begin_submenu()
	for t in targets:
		var target: EncounterIndividual = t
		var btn := _menu.add_option(
			_target_label(target), func(): _submit(make_action.call(target))
		)
		# A restrained version of the mockup's highlight, which also calls for a bouncing
		# arrow and a slight zoom: the aimed-at rival's artwork brightens, and the turn
		# order picks it out.
		btn.focus_entered.connect(func(): _highlight_target(target))
		btn.mouse_entered.connect(func(): _highlight_target(target))
	_menu.add_option(tr("UI_ENCOUNTER_BACK"), on_back)
	_menu.focus_first_option()


## A target as the lists show it: its name, which a number tells from its namesakes, and its DEN
## where the turn order shows it too (a rival in the encyclopaedia, PSY not above rung 3).
func _target_label(target: EncounterIndividual) -> String:
	var label := target.display_name()
	if _knows(target) and not _hides_den(target):
		label += " — DEN %d/%d" % [target.den, target.max_den]
	return label


## Brightens the aimed-at rival's artwork and dims the rest.
func _highlight_target(target: EncounterIndividual) -> void:
	for c in _rivals_row.get_children():
		var art := c as TextureRect
		if art == null or not art.has_meta("individual"):
			continue
		var f: EncounterIndividual = art.get_meta("individual")
		if f.is_dissolved() or f.has_left():
			continue
		art.modulate = Color(1, 1, 1) if f == target else Color(0.55, 0.55, 0.6)


func _clear_highlight() -> void:
	for c in _rivals_row.get_children():
		var art := c as TextureRect
		if art and art.has_meta("individual"):
			var f: EncounterIndividual = art.get_meta("individual")
			if not f.has_left():
				art.modulate = Color(1, 1, 1)


## Slick Merchant's Run Away: puts the QTE on screen and waits for it. See `qte.gd`.
func _play_qte(individual: EncounterIndividual) -> bool:
	var overlay := QteOverlay.new()
	$Root.add_child(overlay)
	return await overlay.play(Qte.from_balance(), individual.display_name())


func _submit(action: EncounterAction) -> void:
	_close_menu()
	_agent.submit(action)


func _on_turn_taken(
	individual: EncounterIndividual, action: EncounterAction, lines: PackedStringArray
) -> void:
	# One readable header per turn, with the effects indented under it. An ability like
	# Opening up Closing produces several — damage, damage, flee — and this way they read
	# as ONE action instead of a stack of identically prefixed lines.
	_append("[b]%s[/b] — %s" % [individual.display_name(), _action_verb(individual, action)])
	for l in lines:
		_append("    [color=#b9b9c4]%s[/color]" % l)
	_flush_gains()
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
	# The FDE counter — the hidden "murderous spree". Dissolving EVERY rival increments it; any
	# other outcome resets it, a rival that fled or was pacified included.
	GameSession.register_encounter_end(_manager.all_rivals.all(func(f): return f.is_dissolved()))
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
		var f: EncounterIndividual = entry["individual"]
		var slot: GameSession.PartySlot = entry["slot"]
		GameSession.set_den(slot, f.den)
		GameSession.set_eth(slot, f.eth)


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
## The dialogue system that should decide this does not exist; this key is how the way out it
## will use — [method EncounterManager.pacify] — gets walked from start to finish in the
## meantime, all the way back to the map. Only while a character is choosing: that is when the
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
	return ", ".join(individuals.map(func(f): return f.display_name()))
