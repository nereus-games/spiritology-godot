## Headless check on the seven save slots (design doc, "Save"): the two groups, the encyclopaedia
## the first one shares, the autosave and where it stands, and the question a new game asks.
## The saves go to files of their own ([member SaveSystem.save_path]), never the player's.
##
## Run with: Godot --headless --path . res://scenes/dev/save_slots_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const TITLE := preload("res://scenes/ui/title_screen.tscn")
const WORLD_MAP := "res://scenes/ui/world_map.tscn"
const SaveSlotsScreen := preload("res://scripts/ui/save_slots_screen.gd")
const CHECK_SAVE := "user://save_slots_check_save.json"
const SHARED := &"shared"
const SEPARATE := &"separate"
## A species of neither duo, whose page tells two encyclopaedias apart.
const READ := &"kalilk"


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	SaveSystem.save_path = CHECK_SAVE
	SaveSystem.delete_all()
	_check_slots()
	_check_groups()
	_check_shared_encyclopaedia()
	_check_separate_encyclopaedias()
	_check_lost_shared_file()
	_check_save_from_before_slots()
	await _check_screen()
	await _check_new_game()
	await _check_world_map()
	SaveSystem.delete_all()
	_check(not SaveSystem.has_any_save(), "deleting them all leaves none")
	SaveSystem.save_path = SaveSystem.SAVE_PATH
	GameSession.reset()
	_finish()


func _play(main: StringName, teammate: StringName, group := &"") -> void:
	GameSession.reset()
	GameSession.save_group = group
	if group == SHARED:
		SaveSystem.load_shared_encyclopaedia()
	GameSession.main_character = main
	GameSession.teammate = teammate


func _load(slot: StringName) -> bool:
	GameSession.reset()
	return SaveSystem.load_game(slot)


func _check_slots() -> void:
	print("— seven slots —")
	var slots := [SaveSystem.AUTOSAVE]
	slots += SaveSystem.slots_of(SHARED) + SaveSystem.slots_of(SEPARATE)
	var paths := {}
	for slot in slots:
		paths[SaveSystem.path_of(slot)] = true
	_check(slots.size() == 7, "three shared, three separate, one autosave")
	_check(paths.size() == 7 and not paths.has(SaveSystem.shared_encyclopaedia_path()), "7 files")
	_check(not SaveSystem.has_any_save(), "all empty to begin with")


func _check_groups() -> void:
	print("— a game stays in its group —")
	_play(&"ravbak", &"jezal")
	SaveSystem.save_game()
	_check(SaveSystem.summary(SaveSystem.AUTOSAVE)["group"] == &"", "a first game is in neither")
	_check(
		SaveSystem.can_save_to(&"shared_1") and SaveSystem.can_save_to(&"separate_1"),
		"and may go to either"
	)
	_check(not SaveSystem.can_save_to(SaveSystem.AUTOSAVE), "but not to the autosave by hand")
	_check(SaveSystem.save_to(&"shared_2") == OK, "saved into a shared slot")
	_check(SaveSystem.has_save(&"shared_2") and not SaveSystem.has_save(&"shared_1"), "that one")
	_check(SaveSystem.summary(SaveSystem.AUTOSAVE)["group"] == SHARED, "the autosave follows")
	_check(not SaveSystem.can_save_to(&"separate_1"), "the other group is then closed to it")
	_check(SaveSystem.save_to(&"separate_1") != OK, "and refuses it")
	_check(not SaveSystem.has_save(&"separate_1"), "writing nothing")
	_play(&"ravbak", &"jezal")
	_check(
		not SaveSystem.can_save_to(&"shared_1") and SaveSystem.can_save_to(&"separate_1"),
		"a game in neither cannot replace an encyclopaedia others share"
	)


func _check_shared_encyclopaedia() -> void:
	print("— one encyclopaedia for the shared slots —")
	_play(&"fopin", &"gelmi", SHARED)
	_check(GameSession.knows_species(&"ravbak"), "a second game starts with the first one's pages")
	_check(GameSession.page_ifp(&"fopin") == 45, "its own duo's pages added")
	GameSession.add_ifp(READ, 9)
	GameSession.exploration_examine_ifp[READ] = 9
	SaveSystem.save_to(&"shared_3")
	_check(_load(&"shared_2"), "back to the first game")
	_check(GameSession.main_character == &"ravbak", "with its own duo")
	_check(GameSession.page_ifp(READ) == 9, "and what the second one read")
	_check(GameSession.exploration_examine_ifp.get(READ) == 9, "examined decor counted once")
	GameSession.psy_score = 12
	GameSession.add_ifp(READ, 3)
	SaveSystem.save_game()
	_load(&"shared_3")
	_check(GameSession.page_ifp(READ) == 12, "the autosave writes the shared encyclopaedia too")
	_check(GameSession.psy_score == 0, "and nothing else is shared")


func _check_separate_encyclopaedias() -> void:
	print("— one each for the separate slots —")
	_play(&"ravbak", &"jezal", SEPARATE)
	_check(not GameSession.knows_species(READ), "a separate game knows nothing of the shared one")
	GameSession.add_ifp(READ, 30)
	SaveSystem.save_to(&"separate_1")
	_play(&"fopin", &"gelmi", SEPARATE)
	SaveSystem.save_to(&"separate_2")
	_load(&"separate_1")
	_check(GameSession.page_ifp(READ) == 30, "each keeps its own pages")
	_load(&"separate_2")
	_check(not GameSession.knows_species(READ), "and the other's stay out")
	_load(&"shared_3")
	_check(GameSession.page_ifp(READ) == 12, "the shared encyclopaedia has not moved")


func _check_lost_shared_file() -> void:
	print("— the shared encyclopaedia's file, lost —")
	_load(&"shared_3")
	SaveSystem.save_to(&"shared_3")
	DirAccess.remove_absolute(SaveSystem.shared_encyclopaedia_path())
	_load(&"shared_2")
	_check(GameSession.page_ifp(READ) == 12, "the latest copy a slot kept serves instead")
	SaveSystem.save_to(&"shared_2")
	_check(
		FileAccess.file_exists(SaveSystem.shared_encyclopaedia_path()), "and it is written again"
	)


func _check_save_from_before_slots() -> void:
	print("— a save from before the slots —")
	_play(&"ravbak", &"jezal")
	SaveSystem.save_game()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CHECK_SAVE))
	data.erase("group")
	data.erase("saved_at")
	var file := FileAccess.open(CHECK_SAVE, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	_check(_load(SaveSystem.AUTOSAVE), "is the autosave, and loads")
	_check(
		GameSession.save_group == &"" and GameSession.knows_species(&"ravbak"), "in neither group"
	)


func _open(saving: bool) -> Control:
	var screen := SaveSlotsScreen.new()
	screen.saving = saving
	add_child(screen)
	await get_tree().process_frame
	await get_tree().process_frame
	return screen


func _middle(control: Control) -> float:
	return control.get_global_rect().get_center().y


func _check_screen() -> void:
	print("— the slots screen —")
	var screen = await _open(false)
	var b: Dictionary = screen.buttons
	_check(
		b[&"shared_1"].disabled and not b[&"shared_2"].disabled and not b[&"autosave"].disabled,
		"loading: the empty slots are greyed"
	)
	_check(_middle(b[&"shared_1"]) < _middle(b[&"separate_1"]), "the shared ones are above")
	_check(
		(
			_middle(b[&"autosave"]) > _middle(b[&"shared_1"]) + 20
			and _middle(b[&"autosave"]) < _middle(b[&"separate_1"]) - 20
		),
		"the autosave of a game in neither group is in the middle"
	)
	var chosen: Array = []
	screen.load_chosen.connect(func(slot): chosen.append(slot))
	b[&"separate_2"].pressed.emit()
	_check(chosen == [&"separate_2"], "choosing one asks for it")
	screen.queue_free()

	for group in [SHARED, SEPARATE]:
		_load(StringName("%s_2" % group))
		screen = await _open(true)
		b = screen.buttons
		var own: Button = b[StringName("%s_1" % group)]
		_check(
			absf(_middle(b[&"autosave"]) - _middle(own)) < 20,
			"%s: the autosave is lined up with its group" % group
		)
		var other: StringName = SEPARATE if group == SHARED else SHARED
		_check(
			not own.disabled and b[StringName("%s_1" % other)].disabled and b[&"autosave"].disabled,
			"...and only the group's slots can be saved to"
		)
		screen.queue_free()

	screen = await _open(true)
	GameSession.psy_score = 7
	screen.buttons[&"separate_2"].pressed.emit()
	_load(&"separate_2")
	_check(GameSession.psy_score == 0, "saving over a game asks first")
	GameSession.psy_score = 7
	screen.buttons[&"separate_2"].pressed.emit()
	_load(&"separate_2")
	_check(GameSession.psy_score == 7, "and is done on the second press")
	screen.buttons[&"separate_3"].pressed.emit()
	_check(SaveSystem.has_save(&"separate_3"), "an empty slot is filled at once")
	screen.queue_free()


## Waits for a scene change through the fades to land.
func _settle() -> void:
	await get_tree().create_timer(TransitionManager.FADE_TIME * 2.0 + 0.3).timeout
	await get_tree().process_frame


func _open_title() -> Control:
	var title = TITLE.instantiate()
	get_tree().root.add_child(title)
	get_tree().current_scene = title
	await get_tree().process_frame
	return title


func _check_new_game() -> void:
	print("— the title screen —")
	for answer in [[&"share_yes", SHARED, true], [&"share_no", SEPARATE, false]]:
		var title = await _open_title()
		title.buttons[&"new_game"].pressed.emit()
		title.buttons[&"new_game"].pressed.emit()
		_check(title.buttons[&"share_yes"].is_visible_in_tree(), "a new game asks about sharing")
		title.buttons[answer[0]].pressed.emit()
		await _settle()
		_check(GameSession.save_group == answer[1], "%s: the game is %s" % [answer[0], answer[1]])
		_check(GameSession.knows_species(READ) == answer[2], "...and its encyclopaedia too")
		_check(get_tree().current_scene.scene_file_path == WORLD_MAP, "...and the map opens")

	var title = await _open_title()
	title.buttons[&"load"].pressed.emit()
	await get_tree().process_frame
	_check(TransitionManager.is_screen_open(), "Load opens the slots")
	title.load_slot(&"shared_3")
	await _settle()
	_check(not TransitionManager.is_screen_open(), "choosing one closes them")
	_check(GameSession.main_character == &"fopin" and GameSession.world_run, "and loads its game")

	SaveSystem.delete_all()
	title = await _open_title()
	_check(title.buttons[&"load"].disabled, "no save: Load is greyed")
	title.buttons[&"new_game"].pressed.emit()
	await _settle()
	_check(GameSession.save_group == &"", "no shared game yet: nothing is asked")


func _check_world_map() -> void:
	print("— saving from the world map —")
	var map := get_tree().current_scene
	_check(map.scene_file_path == WORLD_MAP and map.save_button != null, "the map has a Save")
	var screen = map.open_slots()
	_check(screen != null and screen.saving, "which opens the slots to save")
	screen.buttons[&"shared_1"].pressed.emit()
	_check(SaveSystem.has_shared_game(), "and saves there")
	TransitionManager.close_screen()
	GameSession.saves_on_exit = false
	var dev_map = load(WORLD_MAP).instantiate()
	add_child(dev_map)
	_check(dev_map.save_button == null, "a dev run has none")
	dev_map.queue_free()
