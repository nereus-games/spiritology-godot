## A minimal exploration HUD: the duo's DEN/ETH gauges plus a contextual action menu.
##
## Deliberately built IN CODE and kept minimal — an adjustable placeholder. Shows the duo's two
## slots ([enum GameSession.PartySlot]) with a name, a DEN bar, an ETH bar and current/max text
## (element 2 in the design doc), plus a contextual action menu bottom-left (element 3) fed by
## [method DungeonManager.actions_for] from the player's tile and facing. Navigation:
## `cycle_action` (Tab) cycles, `cycle_action_reverse` (Shift+Tab) cycles back, `interact`
## (Space/Enter) confirms. It updates live from [GameSession]'s DEN/ETH signals.
## The mini-map (element 1) is `exploration_minimap.gd`.
## The stack of known exploration abilities (element 4) is opened by the "Abilities" entry of the
## action menu; its logic is `exploration_ability_stack.gd`, drawn by
## `exploration_ability_stack_view.gd`. Encyclopaedia notices (a page progressing, an ability
## revealed) arrive through `encyclopaedia_notices.gd` and share the one-off message banner.
##
## Opacity ([method _update_opacity]). The doc: "By default, HUD is translucent (30% opacity).
## During movement (character movement or camera rotation), HUD is almost transparent (5% opacity),
## except for the map." Our reading of what is NOT that passive HUD, and so is shown in full:
## - the message banner, which keeps its own fade;
## - the action menu while the player cycles through it ([constant CHOICE_HOLD] seconds from the
##   last key, or until a step), and for the whole of Static Camouflage's watch, whose group is
##   described in the status banner: that banner too, then;
## - the stack of exploration abilities, which is only there while it is open;
## - the balance bar, which is played rather than consulted.
## TODO, from the design doc's "User Interface": the final look (round icons, art).
extends CanvasLayer

const DungeonManager := preload("res://scripts/exploration/dungeon_manager.gd")

const ExplorationActionMenu := preload("res://scripts/ui/exploration_action_menu.gd")
const ExplorationContext := preload("res://scripts/exploration/abilities/exploration_context.gd")
const ExplorationExtraActions := preload("res://scripts/exploration/exploration_extra_actions.gd")
const ExplorationAction := preload("res://scripts/exploration/exploration_action.gd")
const ExplorationMinimap := preload("res://scripts/ui/exploration_minimap.gd")
const AbilityStackView := preload("res://scripts/ui/exploration_ability_stack_view.gd")
const EncyclopaediaNotices := preload("res://scripts/ui/encyclopaedia_notices.gd")
const DevKeys := preload("res://scripts/ui/dev_keys.gd")

## The slots shown, in order: main character then teammate.
const SLOTS: Array[GameSession.PartySlot] = [
	GameSession.PartySlot.MAIN,
	GameSession.PartySlot.TEAMMATE,
]

const DEN_COLOR := Color(0.85, 0.27, 0.30)  ## density (health)
const ETH_COLOR := Color(0.30, 0.62, 0.90)  ## ether (energy)

var _name_label: Dictionary = {}  # slot -> Label
var _den_bar: Dictionary = {}  # slot -> ProgressBar
var _eth_bar: Dictionary = {}  # slot -> ProgressBar
var _den_text: Dictionary = {}  # slot -> Label
var _eth_text: Dictionary = {}  # slot -> Label

var _action_menu: Control
var _dungeon: DungeonManager
var _player: Node
var _extra_actions  # ExplorationExtraActions: exploration abilities and objects

var _balance_bar: ProgressBar
var _status_label: Label

## The one-off message banner — a dieverting's outcome and the like — and its fade-out.
var _message_label: Label
var _message_tween: Tween
## Seconds the current message still holds the banner; encyclopaedia notices wait for it to end.
var _message_hold_left := 0.0

var _stack_view: Control
var _notices
var _minimap: Control

## How long a message stays at full opacity, in seconds, then how long the fade takes.
const MESSAGE_HOLD := 4.0
const MESSAGE_FADE := 1.0

## How long the action menu stays readable after the last cycling key, in seconds.
const CHOICE_HOLD := 3.0
## How long the view must have been still for the HUD to come back, in seconds: between two steps of
## a walk, or two moves of the mouse, it would flicker otherwise.
const MOVE_SETTLE := 0.25
## Time constant of the change of opacity, in seconds: nearly all of it is done in three of these.
const OPACITY_EASE := 0.08

var _gauges: Control
var _choice_left := 0.0
var _still_for := MOVE_SETTLE
## Where the player's head was on the last frame, or null before the first one.
var _last_view: Variant = null


func _ready() -> void:
	layer = 10  # above the 3D, below the encounter overlay (TransitionManager)
	_build()
	_build_action_menu()
	_build_balance_bar()
	_build_minimap()
	_build_status()
	_build_message()
	_stack_view = AbilityStackView.new()
	_stack_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_stack_view)
	_notices = EncyclopaediaNotices.new()
	_notices.connect_session()
	GameSession.den_changed.connect(_on_den_changed)
	# The duo is set by whoever builds the level, after this HUD is ready: read the names then.
	GameSession.party_changed.connect(_refresh_names)
	GameSession.eth_changed.connect(_on_eth_changed)
	for slot in SLOTS:
		_refresh(slot)
	# Connected NOW when the dungeon is already in the tree, as it is in exploration.tscn: the
	# messages posted while the level is being entered (Reveal Traps) come before the first frame.
	_resolve_dungeon()
	for part in [_gauges, _action_menu, _status_label, _minimap]:
		part.modulate.a = BalanceData.current().hud_opacity


## Builds the UI tree: the DEN/ETH gauges side by side, bottom-centre, as the design doc wants.
func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_gauges = root

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	row.position.y = -12  # 12 px above the bottom edge
	root.add_child(row)

	for slot in SLOTS:
		row.add_child(_build_slot(slot))


## Builds one slot's panel and remembers its widgets.
func _build_slot(slot: GameSession.PartySlot) -> Control:
	var panel := PanelContainer.new()
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(220, 0)
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var name_label := Label.new()
	_name_label[slot] = name_label
	box.add_child(name_label)

	box.add_child(_build_bar(slot, tr("TERM_DEN"), DEN_COLOR, _den_bar, _den_text))
	box.add_child(_build_bar(slot, tr("TERM_ETH"), ETH_COLOR, _eth_bar, _eth_text))
	return panel


## Builds a caption + bar + current/max row, and remembers the bar and the text.
func _build_bar(
	slot: GameSession.PartySlot,
	caption: String,
	color: Color,
	bar_store: Dictionary,
	text_store: Dictionary
) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var caption_label := Label.new()
	caption_label.text = caption
	caption_label.custom_minimum_size = Vector2(34, 0)
	row.add_child(caption_label)

	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(150, 14)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	bar.add_theme_stylebox_override("fill", fill)
	bar_store[slot] = bar
	row.add_child(bar)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(56, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	text_store[slot] = value_label
	row.add_child(value_label)
	return row


## Fully refreshes one slot: name, bars and texts.
func _refresh(slot: GameSession.PartySlot) -> void:
	_name_label[slot].text = _slot_name(slot)
	_on_den_changed(slot, GameSession.get_den(slot))
	_on_eth_changed(slot, GameSession.get_eth(slot))


func _on_den_changed(slot: GameSession.PartySlot, value: int) -> void:
	if not _den_bar.has(slot):
		return
	_den_bar[slot].max_value = GameSession.MAX_DEN
	_den_bar[slot].value = value
	_den_text[slot].text = "%d/%d" % [value, GameSession.MAX_DEN]


func _on_eth_changed(slot: GameSession.PartySlot, value: int) -> void:
	if not _eth_bar.has(slot):
		return
	_eth_bar[slot].max_value = GameSession.MAX_ETH
	_eth_bar[slot].value = value
	_eth_text[slot].text = "%d/%d" % [value, GameSession.MAX_ETH]


## The name shown: the slot's species' translated name, or a generic fallback.
func _slot_name(slot: GameSession.PartySlot) -> String:
	var id := (
		GameSession.main_character if slot == GameSession.PartySlot.MAIN else GameSession.teammate
	)
	if id != &"":
		var sp: SpeciesData = GameData.species(id)
		if sp:
			return String(TranslationServer.translate(sp.name_key()))
	return tr("UI_HUD_CHARACTER_N") % (1 if slot == GameSession.PartySlot.MAIN else 2)


func _refresh_names() -> void:
	for slot in SLOTS:
		if _name_label.has(slot):
			_name_label[slot].text = _slot_name(slot)


# --------------------------------------------------------------------------
# The contextual action menu (element 3)
# --------------------------------------------------------------------------


## Builds the action menu, full-screen. The list itself anchors bottom-left and grows upwards, so
## every entry stays visible.
func _build_action_menu() -> void:
	_action_menu = ExplorationActionMenu.new()
	_action_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_action_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_action_menu)


## Asks every frame which contextual actions are available while the player is at rest, and
## updates the menu. The dungeon and the player are resolved lazily, since the HUD can be ready
## before them.
func _process(delta: float) -> void:
	_pump_notices(delta)
	if _dungeon == null:
		_resolve_dungeon()
	if _player == null:
		_player = get_tree().get_first_node_in_group("player")
	if _dungeon == null or _player == null:
		return
	if _player.is_at_rest():
		_refresh_actions()
	_update_status()
	_update_opacity(delta)


## Eases each part of the HUD towards its opacity of the moment; the rules are at the top.
func _update_opacity(delta: float) -> void:
	_still_for = 0.0 if _view_moved() else _still_for + delta
	_choice_left = maxf(0.0, _choice_left - delta)
	if not _player.is_at_rest():
		_choice_left = 0.0  # a step: the choice was given up
	var balance := BalanceData.current()
	var passive := balance.hud_opacity_moving if _still_for < MOVE_SETTLE else balance.hud_opacity
	var watching: bool = _dungeon.scouting.active
	var targets := {
		_gauges: passive,
		_minimap: balance.hud_opacity,
		_status_label: 1.0 if watching else passive,
		_action_menu: 1.0 if watching or _choice_left > 0.0 else passive,
	}
	var share := 1.0 - exp(-delta / OPACITY_EASE)
	for part: Control in targets:
		part.modulate.a = lerpf(part.modulate.a, targets[part], share)


## Whether the player's head has moved or turned since the last call. The CameraRig's, not the
## camera's own: that one sways on the spot when nothing happens.
func _view_moved() -> bool:
	var rig := _player.get_node_or_null("CameraRig") as Node3D
	var view: Transform3D = (rig if rig != null else _player).global_transform
	var moved: bool = _last_view != null and not view.is_equal_approx(_last_view)
	_last_view = view
	return moved


## Rebuilds the menu: the mechanisms' actions, for the current tile and the one being faced, plus
## exploration abilities and objects, through a persistent [ExplorationExtraActions] whose
## callables stay valid as long as the menu shows them.
func _refresh_actions() -> void:
	if _extra_actions == null:
		var context := ExplorationContext.new(_dungeon, _player)
		_extra_actions = ExplorationExtraActions.new(context)
		_action_menu.context = context
		_stack_view.bind(_extra_actions.stack)
	# Keeping one's balance leaves no room for anything else.
	if _player.has_method("is_held_by") and _player.is_held_by(&"bridge"):
		_action_menu.set_actions([])
		return
	# Static Camouflage's watch: its choice is all there is, abilities and objects included.
	if _dungeon.scouting.active:
		_action_menu.set_actions(_dungeon.scouting.actions())
		return
	# The tile ahead counts only while the player actually looks at it.
	var facing: Vector3i = _player.facing_delta() if _player.looks_ahead() else Vector3i.ZERO
	var contextual := _dungeon.actions_for(_player.tile, facing, _player)
	var actions: Array = _extra_actions.combine(contextual)
	# Leaving, on an exit. After the other actions, so that arriving on the entrance does not leave
	# it preselected.
	if _dungeon.layout.is_exit(_player.tile):
		actions.append(
			ExplorationAction.new(
				&"leave",
				"UI_ACTION_LEAVE",
				Callable(_dungeon, "request_exit").bind(_player.tile),
				false
			)
		)
	if GameSession.has_key_item(GameSession.KEY_ITEM_ENCYCLOPAEDIA):
		actions.append(
			ExplorationAction.new(
				&"encyclopaedia",
				"UI_ACTION_ENCYCLOPAEDIA",
				Callable(self, "_open_encyclopaedia"),
				false
			)
		)
	# The MENU entry is always there: the pause menu, as Escape opens it.
	actions.append(
		ExplorationAction.new(
			&"menu", "UI_ACTION_MENU", Callable(TransitionManager, "open_pause"), false
		)
	)
	_action_menu.set_actions(actions)


## The affliction status banner (poison, disarray), top-left.
func _build_status() -> void:
	_status_label = Label.new()
	_status_label.position = Vector2(16, 16)
	_status_label.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	add_child(_status_label)


## Updates the status banner from the player's afflictions.
func _update_status() -> void:
	if _status_label == null or _player == null:
		return
	var aff = _player.get("affliction")
	if aff == null:
		_status_label.text = ""
		return
	var parts: Array[String] = []
	if aff.has_poison():
		parts.append(tr("UI_STATUS_POISON") % [aff.poison_turns, aff.poison_per_turn])
	if aff.has_disarray():
		parts.append(tr("UI_STATUS_DISARRAY") % aff.remaining_disarray())
	if _dungeon != null and _dungeon.scouting.active:
		parts.append(_dungeon.scouting.description())
	_status_label.text = "\n".join(parts)


## The one-off message banner, top-centre: what the dungeon has to SAY to the player — "the die
## rolls a 3, rivals appear all around" — as opposed to the status banner, which describes a
## situation that lasts.
func _build_message() -> void:
	_message_label = Label.new()
	_message_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message_label.position.y = 56
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72))
	_message_label.add_theme_font_size_override("font_size", 20)
	_message_label.modulate.a = 0.0
	add_child(_message_label)


## Shows a one-off message: full opacity for [constant MESSAGE_HOLD] seconds, then a fade. A new
## message replaces the previous one, cancelling any fade in progress.
## Finds the dungeon and listens to its messages, once.
func _resolve_dungeon() -> void:
	_dungeon = get_tree().get_first_node_in_group("dungeon") as DungeonManager
	if _dungeon != null:
		_dungeon.message_posted.connect(show_message)


func show_message(text: String) -> void:
	if _message_label == null:
		return
	_message_label.text = text
	_message_label.modulate.a = 1.0
	_message_hold_left = MESSAGE_HOLD
	if _message_tween != null and _message_tween.is_valid():
		_message_tween.kill()
	_message_tween = create_tween()
	_message_tween.tween_interval(MESSAGE_HOLD)
	_message_tween.tween_property(_message_label, "modulate:a", 0.0, MESSAGE_FADE)


## Shows the next waiting encyclopaedia notice once the banner is free, so that a notice never
## cuts a dungeon message short and several notices follow one another.
func _pump_notices(delta: float) -> void:
	_message_hold_left = maxf(0.0, _message_hold_left - delta)
	if _notices != null and _message_hold_left <= 0.0 and _notices.has_pending():
		show_message(_notices.take())


func _exit_tree() -> void:
	if _notices != null:
		_notices.disconnect_session()


## The mini-map, anchored bottom-right (element 1 of the HUD).
func _build_minimap() -> void:
	var minimap := ExplorationMinimap.new()
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	minimap.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	minimap.grow_vertical = Control.GROW_DIRECTION_BEGIN
	minimap.position = Vector2(-186, -186)
	add_child(minimap)
	_minimap = minimap


## DEV: switches the minimap's rival-vision view on or off, and says so.
func toggle_rival_vision() -> void:
	_minimap.show_rival_vision = not _minimap.show_rival_vision
	show_message(
		tr("UI_DEV_RIVAL_VISION_ON" if _minimap.show_rival_vision else "UI_DEV_RIVAL_VISION_OFF")
	)


## The encyclopaedia, over the map. Its key, `open_encyclopaedia`, does the same from anywhere.
func _open_encyclopaedia() -> void:
	TransitionManager.open_encyclopaedia()


# --------------------------------------------------------------------------
# The balance bar (narrow bridge)
# --------------------------------------------------------------------------


## A horizontal bar centred at the top: the cursor in the middle means balanced, at the edges
## means falling.
func _build_balance_bar() -> void:
	_balance_bar = ProgressBar.new()
	_balance_bar.show_percentage = false
	_balance_bar.min_value = 0.0
	_balance_bar.max_value = 1.0
	_balance_bar.step = 0.0
	_balance_bar.custom_minimum_size = Vector2(300, 18)
	_balance_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_balance_bar.position = Vector2(-150, 24)
	_balance_bar.visible = false
	add_child(_balance_bar)


## Shows the current imbalance, in [-1, 1], where 0 is centred.
func show_balance(imbalance: float) -> void:
	_balance_bar.visible = true
	_balance_bar.value = clampf(0.5 + imbalance * 0.5, 0.0, 1.0)


func hide_balance() -> void:
	_balance_bar.visible = false


## Keyboard navigation for the action menu. Not modal: it does not block movement.
func _unhandled_input(event: InputEvent) -> void:
	if _handle_stack_input(event):
		return
	# DEV, F3: the minimap shows what each rival sees.
	if DevKeys.pressed(event, KEY_F3):
		toggle_rival_vision()
		get_viewport().set_input_as_handled()
		return
	if _action_menu == null or not _action_menu.has_actions():
		return
	if _held_still():
		return
	# Shift+Tab BEFORE Tab: `is_action_pressed` ignores modifiers by default, so Shift+Tab would
	# fire `cycle_action` too. The reverse direction is tested with exact_match, which requires
	# the Shift key, and the forward one picks up the rest.
	if event.is_action_pressed("cycle_action_reverse", false, true):
		_action_menu.cycle(-1)
		_choice_left = CHOICE_HOLD
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cycle_action"):
		_action_menu.cycle(1)
		_choice_left = CHOICE_HOLD
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact"):
		_action_menu.confirm()
		# The state may have changed — a tile dug, a gateway opened, an ability spent — so
		# refresh, the map included.
		if _dungeon != null and _player != null:
			_refresh_actions()
		_minimap.refresh()
		get_viewport().set_input_as_handled()


## While the ability stack is open it takes the menu's keys: the cycling keys move, `interact`
## accepts, Backspace or Escape goes back a level. Returns true when the event was used.
func _handle_stack_input(event: InputEvent) -> bool:
	if _extra_actions == null or not _extra_actions.stack.is_open() or _held_still():
		return false
	var stack = _extra_actions.stack
	if event.is_action_pressed("cycle_action_reverse", false, true):
		stack.move(-1)
	elif event.is_action_pressed("cycle_action"):
		stack.move(1)
	elif event.is_action_pressed("interact"):
		stack.accept()
		# An ability may have changed the menu (Static Camouflage replaces it).
		if _dungeon != null and _player != null:
			_refresh_actions()
	elif event.is_action_pressed("ui_cancel") or _is_backspace(event):
		stack.back()
	else:
		return false
	# Consumed: Escape would otherwise go on to free the mouse as well.
	get_viewport().set_input_as_handled()
	return true


## Whether the player is held still by something other than Static Camouflage's watch, whose
## choice is made from this very menu.
func _held_still() -> bool:
	return (
		_player != null
		and _player.input_locked
		and not (_dungeon != null and _dungeon.scouting.active)
	)


func _is_backspace(event: InputEvent) -> bool:
	return event is InputEventKey and event.pressed and event.keycode == KEY_BACKSPACE
