## The player's settings: language, master volume, mouse look sensitivity and fullscreen.
##
## Kept in `user://settings.cfg` (a [ConfigFile]), apart from the game save: they belong to the
## machine, not to a playthrough, and survive a new game. Read and applied by the boot scene,
## changed by the settings screen (`settings_screen.gd`), which writes them at once.
##
## Static, so that whoever needs a value reads it without a node: the exploration's mouse look
## reads [method look_factor] on every motion. No `class_name` (the CLI class-cache trap):
## preloaded, and every preload shares the one script and so the same static values.
extends RefCounted

const PATH := "user://settings.cfg"
const SECTION := "settings"

## The locales the game ships. "" stands for the system's language, when it is one of them.
const LOCALES: Array[String] = ["", "en", "fr"]

## Mouse look sensitivity is a factor on the exploration's own degrees per pixel
## (`player_input_handler.gd`, `mouse_sensitivity`, 0.14): 1 leaves it as tuned.
const LOOK_MIN := 0.25
const LOOK_MAX := 3.0

## Where the settings are written. A check points it elsewhere, so that it never touches the
## player's.
static var path := PATH

static var language := ""
## Linear, 0 (silent) to 1 (as mixed).
static var master_volume := 1.0
static var look_sensitivity := 1.0
static var fullscreen := false


static func reset_defaults() -> void:
	language = ""
	master_volume = 1.0
	look_sensitivity = 1.0
	fullscreen = false


## Reads the file, over the defaults. A missing or unreadable file leaves the defaults, and a
## value out of range is brought back into it.
static func load_settings() -> void:
	reset_defaults()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	var lang := String(cfg.get_value(SECTION, "language", ""))
	language = lang if lang in LOCALES else ""
	master_volume = clampf(float(cfg.get_value(SECTION, "master_volume", 1.0)), 0.0, 1.0)
	look_sensitivity = clampf(
		float(cfg.get_value(SECTION, "look_sensitivity", 1.0)), LOOK_MIN, LOOK_MAX
	)
	fullscreen = bool(cfg.get_value(SECTION, "fullscreen", false))


static func save_settings() -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "language", language)
	cfg.set_value(SECTION, "master_volume", master_volume)
	cfg.set_value(SECTION, "look_sensitivity", look_sensitivity)
	cfg.set_value(SECTION, "fullscreen", fullscreen)
	return cfg.save(path)


static func delete_file() -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Puts every setting into force.
static func apply() -> void:
	apply_language()
	apply_volume()
	apply_fullscreen()


## The chosen locale, or the system's when it is supported, and English otherwise.
static func apply_language() -> void:
	TranslationServer.set_locale(effective_locale())


static func effective_locale() -> String:
	if language != "":
		return language
	var system_locale := OS.get_locale_language()
	if system_locale in TranslationServer.get_loaded_locales():
		return system_locale
	return "en"


static func apply_volume() -> void:
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_mute(bus, master_volume <= 0.0)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(master_volume, 0.0001)))


## Fullscreen, or back to the maximised window the project opens in. A headless run has no
## window to change.
static func apply_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var mode := DisplayServer.window_get_mode()
	var is_full := (
		mode == DisplayServer.WINDOW_MODE_FULLSCREEN
		or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	)
	if fullscreen and not is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not fullscreen and is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)


## The factor the exploration's mouse look is multiplied by.
static func look_factor() -> float:
	return look_sensitivity
