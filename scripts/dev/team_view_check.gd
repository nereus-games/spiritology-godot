## Headless check on the team view: opened by its key or the pause entry while exploring; each
## character's variety, gauges and talent; the two tabs of known abilities, encounter and
## exploration, holding only what the encyclopaedia has revealed; a spent exploration ability
## marked; and the view shut, with the warning, for a poisoned player above PSY 40.
##
## Run with: Godot --headless --path . res://scenes/dev/team_view_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const StartingDuo := preload("res://scripts/exploration/starting_duo.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const TeamScreen := preload("res://scripts/ui/team_screen.gd")

const MAIN := GameSession.PartySlot.MAIN
const TEAMMATE := GameSession.PartySlot.TEAMMATE
## No species carries an exploration ability in the data yet: the check lends one to ravbak.
const LENT_ABILITY := &"fog_mantel"


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	ScenarioCatalog.selected_id = &"movement"
	StartingDuo.main_species = &"ravbak"
	StartingDuo.teammate_species = &"razel"
	GameSession.psy_score = 0
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	get_tree().current_scene = scene
	await get_tree().process_frame
	var player = scene.get_node("Player")
	var ravbak: SpeciesData = GameData.species(&"ravbak")
	ravbak.also_used_abilities.append(LENT_ABILITY)

	await _check_content()
	await _check_poison(player)
	await _check_ways_in()
	ravbak.also_used_abilities.erase(LENT_ABILITY)
	_finish()


func _action(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _texts(node: Node) -> Array:
	var out: Array = []
	for l in node.find_children("*", "Label", true, false):
		out.append(l.text)
	return out


func _check_content() -> void:
	print("[what the view shows]")
	var screen = TransitionManager.open_team()
	await get_tree().process_frame
	_check(screen != null and not screen.is_forbidden(), "the team view opens")
	var texts := _texts(screen)
	var razel := tr("SPECIES_RAZEL_NAME")
	_check(tr("UI_TEAM_VARIETY") % razel in texts, "the teammate's variety is shown")
	var talent := tr("UI_TEAM_TALENT") % tr("TALENT_REVEAL_TRAPS_NAME")
	_check(talent in texts, "and its talent")
	var gauges := (
		tr("UI_TEAM_GAUGES")
		% [
			tr("TERM_DEN"),
			GameSession.get_den(MAIN),
			GameSession.MAX_DEN,
			tr("TERM_ETH"),
			GameSession.get_eth(MAIN),
			GameSession.MAX_ETH
		]
	)
	_check(gauges in texts, "DEN and ETH are shown")
	var raw: Array = []
	for t in texts:
		if t.begins_with("ABILITY_") or t.begins_with("TALENT_"):
			raw.append(t)
	_check(raw.is_empty(), "no description shows as its raw key (%s)" % [raw])

	_check(screen.tab == 0, "it opens on the encounter abilities")
	var encounter: Array = screen.listed(TEAMMATE)
	_check(_all_of_type(encounter, GameEnums.AbilityType.ENCOUNTER), "encounter abilities only")
	var revealed := GameSession.unlocked_abilities(&"razel")
	var gated: Array = GameData.species(&"razel").encyclopaedia_abilities
	var wrong: Array = []
	for aid in gated:
		if (aid in encounter) != (aid in revealed):
			wrong.append(aid)
	_check(
		wrong.is_empty() and revealed.size() < gated.size(),
		"what the encyclopaedia gates shows once revealed, and only then (%s)" % [encounter]
	)
	_check(&"effort_of_neutrality" in encounter, "an ability nothing gates is known")
	_check(not (&"ejection_flurry" in encounter), "the Forlorn page's ability waits for it")
	screen._unhandled_input(_action(&"ui_right"))
	_check(screen.tab == 1, "right switches to the exploration abilities")
	var exploration: Array = screen.listed(MAIN)
	_check(exploration == [LENT_ABILITY], "ravbak's exploration ability (%s)" % [exploration])
	_check(screen.listed(TEAMMATE).is_empty(), "razél knows none")
	GameSession.mark_exploration_ability_used(LENT_ABILITY)
	screen.refresh()
	var spent := tr("UI_TEAM_SPENT") % tr("ABILITY_FOG_MANTEL_NAME")
	_check(spent in _texts(screen), "a spent one says so")
	_check(screen.tab == 1, "and the tab stays where it was")
	GameSession.reset_exploration_abilities()
	screen._unhandled_input(_action(&"ui_left"))
	_check(screen.tab == 0, "left switches back")
	screen._unhandled_input(_action(&"open_team"))
	await get_tree().process_frame
	_check(not TransitionManager.is_screen_open(), "the team key closes it")


func _all_of_type(ids: Array, type: GameEnums.AbilityType) -> bool:
	for id in ids:
		var ab: AbilityData = GameData.ability(id)
		if ab == null or ab.type != type:
			return false
	return not ids.is_empty()


func _check_poison(player) -> void:
	print("[poison above PSY 40]")
	player.affliction.add_poison(3, 1)
	GameSession.psy_score = 41
	var screen = TransitionManager.open_team()
	await get_tree().process_frame
	_check(screen != null and screen.is_forbidden(), "PSY 41, poisoned: the team is refused")
	_check(
		screen != null and tr("UI_PSY_POISON_FORBIDS_VIEW") in _texts(screen), "with the warning"
	)
	_check(
		(
			screen != null
			and not (tr("UI_TEAM_TALENT") % tr("TALENT_REVEAL_TRAPS_NAME") in _texts(screen))
		),
		"and nothing of the team"
	)
	TransitionManager.close_screen()
	GameSession.psy_score = 40
	screen = TransitionManager.open_team()
	await get_tree().process_frame
	_check(screen != null and not screen.is_forbidden(), "PSY 40, poisoned: shown")
	TransitionManager.close_screen()
	player.affliction.cure_poison()
	GameSession.psy_score = 0
	await get_tree().process_frame


func _check_ways_in() -> void:
	print("[the key and the pause entry]")
	TransitionManager._unhandled_input(_action(&"open_team"))
	await get_tree().process_frame
	_check(TransitionManager.is_screen_open(), "the team key opens it")
	TransitionManager.close_screen()
	await get_tree().process_frame
	var menu = TransitionManager.open_pause()
	_check(menu != null and menu.buttons.has(&"team"), "the pause lists the team")
	if menu == null:
		return
	menu.buttons[&"team"].pressed.emit()
	await get_tree().process_frame
	_check(not TransitionManager.is_paused(), "choosing it closes the pause")
	_check(TransitionManager.is_screen_open(), "and opens the team view")
	var screen = TransitionManager._screen_layer.get_child(0)
	screen._unhandled_input(_action(&"ui_cancel"))
	_check(TransitionManager.is_paused(), "cancel goes back to the pause")
	await get_tree().process_frame
	var back_menu = TransitionManager._pause.get_child(0) if TransitionManager.is_paused() else null
	_check(
		back_menu != null and back_menu.buttons[&"team"].has_focus(), "the cursor on the team entry"
	)
	_check(TransitionManager.toggle_pause() and not TransitionManager.is_paused(), "Escape resumes")
