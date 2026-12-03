## The Settings screen, from the title screen and the pause menu: language, master volume, mouse
## look sensitivity, fullscreen. Each change applies and is written at once
## (`game_settings.gd`); there is nothing to confirm. A new language builds the screen again in it.
##
## No `class_name` (the CLI class-cache trap): preloaded.
extends "res://scripts/ui/menu_screen.gd"

const GameSettings := preload("res://scripts/ui/game_settings.gd")

## The controls, by id (`language`, `volume`, `look`, `fullscreen`, `back`), so a check can work
## them.
var controls: Dictionary = {}

var _volume_value: Label
var _look_value: Label


func _init() -> void:
	title_key = "UI_SETTINGS_TITLE"


func _build_body(box: VBoxContainer) -> void:
	controls.clear()
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 14)
	box.add_child(grid)

	var language := OptionButton.new()
	for locale in GameSettings.LOCALES:
		language.add_item(tr(_language_key(locale)))
	language.select(maxi(GameSettings.LOCALES.find(GameSettings.language), 0))
	language.item_selected.connect(_on_language)
	_add_row(grid, "UI_SETTINGS_LANGUAGE", language, null)
	controls[&"language"] = language

	var volume := _slider(0.0, 100.0, 5.0, GameSettings.master_volume * 100.0)
	_volume_value = label("")
	volume.value_changed.connect(_on_volume)
	_add_row(grid, "UI_SETTINGS_VOLUME", volume, _volume_value)
	controls[&"volume"] = volume

	var look := _slider(
		GameSettings.LOOK_MIN * 100.0,
		GameSettings.LOOK_MAX * 100.0,
		5.0,
		GameSettings.look_sensitivity * 100.0
	)
	_look_value = label("")
	look.value_changed.connect(_on_look)
	_add_row(grid, "UI_SETTINGS_LOOK", look, _look_value)
	controls[&"look"] = look

	# A toggle button that says its state: the default theme draws a CheckButton's switch as a
	# barely visible dot.
	var fullscreen := Button.new()
	fullscreen.toggle_mode = true
	fullscreen.button_pressed = GameSettings.fullscreen
	fullscreen.text = tr("UI_SETTINGS_ON" if GameSettings.fullscreen else "UI_SETTINGS_OFF")
	fullscreen.toggled.connect(_on_fullscreen)
	_add_row(grid, "UI_SETTINGS_FULLSCREEN", fullscreen, null)
	controls[&"fullscreen"] = fullscreen

	var back := Button.new()
	back.text = tr("UI_SETTINGS_BACK")
	back.custom_minimum_size = Vector2(200, 36)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(close)
	box.add_child(back)
	controls[&"back"] = back

	_show_values()
	focus_later(language)


func _add_row(grid: GridContainer, key: String, control: Control, value: Control) -> void:
	grid.add_child(label(tr(key)))
	control.custom_minimum_size = Vector2(300, 32)
	grid.add_child(control)
	grid.add_child(value if value != null else Control.new())


func _slider(lo: float, hi: float, step: float, value: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return slider


static func _language_key(locale: String) -> String:
	return "UI_SETTINGS_LANGUAGE_SYSTEM" if locale == "" else "LANGUAGE_NAME_" + locale.to_upper()


func _show_values() -> void:
	_volume_value.text = tr("UI_SETTINGS_PERCENT") % roundi(GameSettings.master_volume * 100.0)
	_look_value.text = tr("UI_SETTINGS_PERCENT") % roundi(GameSettings.look_sensitivity * 100.0)


func _on_language(index: int) -> void:
	GameSettings.language = GameSettings.LOCALES[index]
	GameSettings.apply_language()
	GameSettings.save_settings()
	# Everything on this screen was written in the old language.
	refresh()


func _on_volume(value: float) -> void:
	GameSettings.master_volume = value / 100.0
	GameSettings.apply_volume()
	GameSettings.save_settings()
	_show_values()


func _on_look(value: float) -> void:
	GameSettings.look_sensitivity = value / 100.0
	GameSettings.save_settings()
	_show_values()


func _on_fullscreen(on: bool) -> void:
	GameSettings.fullscreen = on
	GameSettings.apply_fullscreen()
	GameSettings.save_settings()
	controls[&"fullscreen"].text = tr("UI_SETTINGS_ON" if on else "UI_SETTINGS_OFF")
