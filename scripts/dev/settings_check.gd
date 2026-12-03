## Headless check on the settings: opened from the title screen and the pause; the language, the
## master volume, the mouse look factor and fullscreen applied as they change; written to a
## config file of their own and read back, out-of-range values brought back in range. The file is
## one of the check's own ([member GameSettings.path]), never the player's.
##
## Run with: Godot --headless --path . res://scenes/dev/settings_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const GameSettings := preload("res://scripts/ui/game_settings.gd")
const SettingsScreen := preload("res://scripts/ui/settings_screen.gd")
const PauseMenu := preload("res://scripts/ui/pause_menu.gd")
const InputHandler := preload("res://scripts/exploration/player_input_handler.gd")
const TITLE := preload("res://scenes/ui/title_screen.tscn")
const CHECK_PATH := "user://settings_check.cfg"


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	GameSettings.path = CHECK_PATH
	GameSettings.delete_file()
	var locale_before := TranslationServer.get_locale()

	_check_defaults()
	await _check_screen()
	_check_file()
	await _check_pause()

	GameSettings.delete_file()
	GameSettings.path = GameSettings.PATH
	GameSettings.reset_defaults()
	GameSettings.apply_volume()
	TranslationServer.set_locale(locale_before)
	_finish()


func _check_defaults() -> void:
	print("[no file: the defaults]")
	GameSettings.language = "fr"
	GameSettings.load_settings()
	_check(GameSettings.language == "", "the system's language")
	_check(GameSettings.master_volume == 1.0, "full volume")
	_check(GameSettings.look_factor() == 1.0, "mouse look as tuned")
	_check(not GameSettings.fullscreen, "windowed")
	var handler = InputHandler.new()
	_check(is_equal_approx(handler.look_sensitivity(), 0.14), "0.14 degrees per pixel")
	handler.free()


func _check_screen() -> void:
	print("[from the title screen]")
	TranslationServer.set_locale("en")
	var title = TITLE.instantiate()
	get_tree().root.add_child(title)
	get_tree().current_scene = title
	await get_tree().process_frame
	_check(title.buttons.has(&"settings"), "the title screen offers Settings")
	title.buttons[&"settings"].pressed.emit()
	await get_tree().process_frame
	var screen = _open_screen()
	_check(screen != null and TransitionManager.is_screen_open(), "and opens them")
	if screen == null:
		return
	_check(title.process_mode == Node.PROCESS_MODE_DISABLED, "the title waits beneath")

	var quit_en: String = title.buttons[&"quit"].text
	screen.controls[&"language"].select(2)
	screen.controls[&"language"].item_selected.emit(2)
	await get_tree().process_frame
	_check(TranslationServer.get_locale() == "fr", "French is chosen")
	_check(screen._title.text == tr("UI_SETTINGS_TITLE"), "the screen is written again in it")
	_check(
		(
			title.buttons[&"quit"].text == tr("UI_TITLE_QUIT")
			and title.buttons[&"quit"].text != quit_en
		),
		"and so is the title screen beneath (%s)" % title.buttons[&"quit"].text
	)

	screen.controls[&"volume"].value = 40.0
	_check(is_equal_approx(GameSettings.master_volume, 0.4), "the volume is set")
	var db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master"))
	_check(is_equal_approx(db, linear_to_db(0.4)), "and applied to the master bus")
	screen.controls[&"volume"].value = 0.0
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "0 mutes it")
	screen.controls[&"volume"].value = 40.0

	screen.controls[&"look"].value = 200.0
	var handler = InputHandler.new()
	_check(is_equal_approx(handler.look_sensitivity(), 0.28), "mouse look doubled: 0.28 deg/px")
	handler.free()
	screen.controls[&"fullscreen"].button_pressed = true
	_check(GameSettings.fullscreen, "fullscreen is on")
	_check(screen.controls[&"fullscreen"].text == tr("UI_SETTINGS_ON"), "and the toggle says so")

	screen.controls[&"back"].pressed.emit()
	await get_tree().process_frame
	_check(not TransitionManager.is_screen_open(), "Back closes them")
	_check(title.process_mode == Node.PROCESS_MODE_INHERIT, "and the title goes on")
	title.queue_free()
	get_tree().current_scene = self
	await get_tree().process_frame


func _check_file() -> void:
	print("[the file]")
	_check(FileAccess.file_exists(CHECK_PATH), "every change was written")
	GameSettings.reset_defaults()
	GameSettings.load_settings()
	_check(GameSettings.language == "fr", "the language is read back")
	_check(is_equal_approx(GameSettings.master_volume, 0.4), "the volume")
	_check(is_equal_approx(GameSettings.look_factor(), 2.0), "the mouse look factor")
	_check(GameSettings.fullscreen, "fullscreen")

	var cfg := ConfigFile.new()
	cfg.set_value(GameSettings.SECTION, "language", "xx")
	cfg.set_value(GameSettings.SECTION, "look_sensitivity", 99.0)
	cfg.set_value(GameSettings.SECTION, "master_volume", -3.0)
	cfg.save(CHECK_PATH)
	GameSettings.load_settings()
	_check(GameSettings.language == "", "an unknown language falls back to the system's")
	_check(GameSettings.look_factor() == GameSettings.LOOK_MAX, "the look factor is capped")
	_check(GameSettings.master_volume == 0.0, "the volume is floored")
	_check(not GameSettings.fullscreen, "a missing value is the default")


func _check_pause() -> void:
	print("[from the pause in an encounter]")
	var menu = PauseMenu.new()
	menu.in_encounter = true
	add_child(menu)
	await get_tree().process_frame
	_check(not menu.buttons[&"settings"].disabled, "the encounter's pause offers Settings")
	var chosen: Array = []
	menu.screen_chosen.connect(func(id): chosen.append(id))
	menu.buttons[&"settings"].pressed.emit()
	_check(chosen == [&"settings"], "and asks for them")
	menu.queue_free()
	await get_tree().process_frame


func _open_screen():
	for layer in get_tree().root.get_children():
		if layer is CanvasLayer:
			for child in layer.get_children():
				if child.get_script() == SettingsScreen:
					return child
	return null
