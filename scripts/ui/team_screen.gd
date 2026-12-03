## The team view, from the pause menu or its key while exploring: the duo side by side — name,
## variety, DEN and ETH, talent — and what each knows, in the two tabs of the doc's "Known
## Abilities": Encounter Abilities and Exploration Abilities. Left and right switch the tab.
##
## "Known" is what a player character of the species may use ([method
## GameSession.usable_abilities]): its own abilities, minus those the encyclopaedia has not
## revealed yet. An exploration ability already spent this visit says so. Above PSY 40 a poisoned
## player cannot view the team (the doc's "User Interface"), so the view opens on the warning.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends "res://scripts/ui/menu_screen.gd"

const SLOTS: Array[GameSession.PartySlot] = [
	GameSession.PartySlot.MAIN,
	GameSession.PartySlot.TEAMMATE,
]

## Index of the tab on show: 0 encounter abilities, 1 exploration abilities.
var tab := 0

var _tabs: TabContainer


func _init() -> void:
	title_key = "UI_TEAM_TITLE"
	poison_gated = true
	close_action = &"open_team"


static func species_of(slot: GameSession.PartySlot) -> StringName:
	return (
		GameSession.main_character if slot == GameSession.PartySlot.MAIN else GameSession.teammate
	)


## The abilities of `type` a character of `species_id` knows, in data order.
static func known_abilities(species_id: StringName, type: GameEnums.AbilityType) -> Array:
	var out: Array = []
	if species_id == &"":
		return out
	for aid in GameSession.usable_abilities(species_id):
		var ab: AbilityData = GameData.ability(aid)
		if ab != null and ab.type == type:
			out.append(aid)
	return out


func _build_body(box: VBoxContainer) -> void:
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 40)
	box.add_child(cards)
	for slot in SLOTS:
		cards.add_child(_card(slot))

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_tabs)
	var types := [GameEnums.AbilityType.ENCOUNTER, GameEnums.AbilityType.EXPLORATION]
	var titles := ["UI_TEAM_TAB_ENCOUNTER", "UI_TEAM_TAB_EXPLORATION"]
	for i in types.size():
		var page := HBoxContainer.new()
		page.add_theme_constant_override("separation", 40)
		for slot in SLOTS:
			page.add_child(_ability_column(species_of(slot), types[i]))
		_tabs.add_child(page)
		_tabs.set_tab_title(i, tr(titles[i]))
	_tabs.current_tab = tab
	_hint.text = tr("UI_TEAM_HINT")


## One character: name, variety, DEN, ETH and talent.
func _card(slot: GameSession.PartySlot) -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(380, 0)
	# Half the width, like the ability columns below, so each character's stay in line.
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var species_id := species_of(slot)
	var sp: SpeciesData = GameData.species(species_id) if species_id != &"" else null
	var variety := tr(sp.name_key() if sp != null else "UI_TEAM_NOBODY")
	var shown_name := variety
	if slot == GameSession.PartySlot.MAIN and GameSession.player_name != "":
		shown_name = GameSession.player_name
	col.add_child(label(shown_name, 22))
	col.add_child(label(tr("UI_TEAM_VARIETY") % variety, 15, Color(0.65, 0.68, 0.75)))
	(
		col
		. add_child(
			label(
				(
					tr("UI_TEAM_GAUGES")
					% [
						tr("TERM_DEN"),
						GameSession.get_den(slot),
						GameSession.MAX_DEN,
						tr("TERM_ETH"),
						GameSession.get_eth(slot),
						GameSession.MAX_ETH,
					]
				),
				16
			)
		)
	)
	var talent: TalentData = GameData.talent(sp.talent) if sp != null and sp.talent != &"" else null
	if talent != null:
		col.add_child(label(tr("UI_TEAM_TALENT") % tr(talent.name_key()), 16))
		_add_description(col, talent.desc_key())
	return col


func _ability_column(species_id: StringName, type: GameEnums.AbilityType) -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(380, 0)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)
	var ids := known_abilities(species_id, type)
	if ids.is_empty():
		col.add_child(label(tr("UI_TEAM_NO_ABILITY"), 14, Color(0.55, 0.58, 0.65)))
	for aid in ids:
		var ab: AbilityData = GameData.ability(aid)
		var title := tr(ab.name_key())
		if (
			type == GameEnums.AbilityType.EXPLORATION
			and GameSession.is_exploration_ability_used(aid)
		):
			title = tr("UI_TEAM_SPENT") % title
		col.add_child(label(title, 16))
		_add_description(col, ab.desc_key())
	return scroll


## A description under its name, when the .po files have one: many are still to come, and a raw
## key would read as a bug. The same rule as the encounter's menu and the encyclopaedia page
## (`encounter_action_menu.gd`, `ability_description`): a translation equal to its key is not shown.
func _add_description(col: VBoxContainer, key: String) -> void:
	var text := tr(key)
	if text == "" or text == key:
		return
	var desc := label(text, 13, Color(0.65, 0.68, 0.75))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc)


## Shows the other tab.
func switch_tab() -> void:
	tab = 1 - tab
	if _tabs != null:
		_tabs.current_tab = tab


## The ability ids listed on the tab on show, for one slot: what a check reads.
func listed(slot: GameSession.PartySlot) -> Array:
	var type := GameEnums.AbilityType.ENCOUNTER if tab == 0 else GameEnums.AbilityType.EXPLORATION
	return known_abilities(species_of(slot), type)


func _unhandled_input(event: InputEvent) -> void:
	if (
		not is_forbidden()
		and (event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right"))
	):
		switch_tab()
		get_viewport().set_input_as_handled()
		return
	super(event)
