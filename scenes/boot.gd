## The boot scene: the first node loaded (main_scene).
##
## Reads and applies the player's settings (the language among them), checks whether a save exists,
## then moves on to the title screen. The static data is already loaded by the [GameData] autoload,
## which initialises before this scene.
extends Node

const PLAY_SCENE := "res://scenes/ui/title_screen.tscn"
const EncyclopaediaRecent := preload("res://scripts/ui/encyclopaedia_recent.gd")
const GameSettings := preload("res://scripts/ui/game_settings.gd")


func _ready() -> void:
	# The language is the one chosen in the settings, or the system's when none was.
	GameSettings.load_settings()
	GameSettings.apply()
	# The encyclopaedia's selector starts on the last species it gained information on.
	EncyclopaediaRecent.watch()
	var has_save := SaveSystem.has_save()
	print("[Boot] locale=%s, save=%s" % [TranslationServer.get_locale(), has_save])
	TransitionManager.change_scene(PLAY_SCENE)
