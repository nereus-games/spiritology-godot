## Headless check on two things the screens showed wrong when tested in a window: the
## exploration HUD's names lagging one level behind the duo actually picked, and the encounter
## menu showing an ability's raw description key when the .po files have no text for it — and
## the debug view's F4, pressed twice, which leaves an encounter for the scenario picker.
##
## Run with: Godot --headless --path . res://scenes/dev/party_display_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends Node

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"

var _fails: Array[String] = []


func _check(cond: bool, label: String) -> void:
	if cond:
		print("  OK   %s" % label)
	else:
		print("  FAIL %s" % label)
		_fails.append(label)


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	await _check_hud_names()
	await _check_descriptions()
	await _check_leave_encounter()
	print("")
	if _fails.is_empty():
		print("ALL OK")
	else:
		print("FAILURES: %s" % [_fails])
	get_tree().quit(0 if _fails.is_empty() else 1)


func _species_name(id: StringName) -> String:
	return String(TranslationServer.translate(GameData.species(id).name_key()))


func _check_hud_names() -> void:
	print("[the HUD names the duo of this level]")
	# A previous level's duo, as when coming back from another scenario.
	GameSession.main_character = &"ravbak"
	GameSession.teammate = &"ravbak"
	ScenarioCatalog.main_species = &"erzelak"
	ScenarioCatalog.teammate_species = &"razel"
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var hud = scene.get_node("HudExploration")
	var main_text: String = hud._name_label[GameSession.PartySlot.MAIN].text
	var mate_text: String = hud._name_label[GameSession.PartySlot.TEAMMATE].text
	_check(main_text == _species_name(&"erzelak"), "main character named (%s)" % main_text)
	_check(mate_text == _species_name(&"razel"), "teammate named (%s)" % mate_text)
	GameSession.main_character = &""
	main_text = hud._name_label[GameSession.PartySlot.MAIN].text
	_check(
		main_text == String(TranslationServer.translate(&"UI_HUD_CHARACTER_N")) % 1,
		"an empty slot falls back to a translated label (%s)" % main_text
	)
	scene.queue_free()
	await get_tree().process_frame
	ScenarioCatalog.main_species = &"ravbak"
	ScenarioCatalog.teammate_species = &"razel"


func _check_descriptions() -> void:
	print("[ability descriptions]")
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	await get_tree().process_frame
	var without: AbilityData = GameData.ability(&"tactical_retreat")
	var with_text: AbilityData = GameData.ability(&"ones_ethos")
	if with_text == null:
		with_text = GameData.ability(&"one_s_ethos")
	_check(
		ui._ability_description(without) == "",
		"no text in the .po: no description, not the key (%s)" % ui._ability_description(without)
	)
	_check(
		with_text != null and ui._ability_description(with_text) == tr(with_text.desc_key()),
		"a description that exists is shown"
	)
	_check(
		with_text != null and ui._ability_description(with_text) != with_text.desc_key(),
		"and it is a sentence, not its key"
	)
	ui.queue_free()
	await get_tree().process_frame


func _check_leave_encounter() -> void:
	print("[F4 leaves an encounter for the scenario picker]")
	ScenarioCatalog.selected_id = &"movement"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	# The scene change replaces the CURRENT scene: let it be the map, as in game, not this check.
	var check_scene := get_tree().current_scene
	get_tree().current_scene = scene
	await get_tree().process_frame
	TransitionManager.open_encounter([&"ravbak", &"razel"], [&"kalilk"])
	await get_tree().process_frame
	var ui = TransitionManager._encounter
	var picker: String = ui.SCENARIO_SELECT
	ui._debug_view = true
	var f4 := InputEventKey.new()
	f4.keycode = KEY_F4
	f4.pressed = true
	ui._unhandled_input(f4)
	_check(TransitionManager._encounter == ui, "a single press only asks for confirmation")
	_check(
		ui._log.get_parsed_text().contains(tr("LOG_DEV_LEAVE_CONFIRM")),
		"and the log says how to confirm"
	)
	ui._unhandled_input(f4)
	_check(TransitionManager._encounter == null, "a second press drops the encounter")
	await get_tree().create_timer(TransitionManager.FADE_TIME * 2 + 0.3).timeout
	var current = get_tree().current_scene
	_check(
		current != null and current.scene_file_path == picker,
		"the scenario picker is open (%s)" % (current.scene_file_path if current else "none")
	)
	_check(not is_instance_valid(ui), "the encounter screen is gone")
	_check(not is_instance_valid(scene), "and so is the map behind it")
	get_tree().current_scene = check_scene
