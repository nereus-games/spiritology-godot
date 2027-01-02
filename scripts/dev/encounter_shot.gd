## Screenshot of the encounter UI, without having to walk up to a rival.
##
## In game the encounter is only reachable as an overlay from exploration, on contact with a
## rival, and so cannot be checked in a single command. This script opens it directly, leaves the
## player at the moment of choosing, and writes a PNG.
##
## Run with:
##   Godot --path . res://scenes/dev/encounter_shot.tscn -- <out.png> [duo] [rivals] [view] [log]
##   duo and rivals are comma-separated slugs; defaults below.
##   view: bar (default), abilities, objects or targets, for the first character of the duo;
##   a few objects are put in the inventory. agent: the bar, once a Coal Vetch agent has come.
##   dialogue: the first rival is made to say one of its species' dialogues, waiting for the answer
##   (basipik has one written). dialogue_open: the same, its mood open.
##   log: docked (default, the debug view) or open (the player's view, the LOG panel open).
## No --headless: a rendering context is needed, so a window opens briefly.
##
## Headless checks drive the screen (`encounter_menus_check`, `encounter_ui_feedback_check`) but
## cannot judge how it looks: that is what this one is for.
extends Node

const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const EncounterManager := preload("res://scripts/encounter/encounter_manager.gd")
const Dialogues := preload("res://scripts/encounter/encounter_dialogues.gd")
const CoalVetch := preload("res://scripts/encounter/encounter_coal_vetch.gd")

const ENCOUNTER := preload("res://scenes/encounter/encounter.tscn")

const DEFAULT_PLAYERS := "kalilk,fliritus"
const DEFAULT_RIVALS := "ravbak,skorpis"

## How many frames the UI is given to settle: font, layout, turn order.
const SETTLE_FRAMES := 40

## The seed forced on the encounter. Without it the turn order is random, and two shots of the
## SAME code differ, which makes A/B comparison useless.
const SEED := 20260909

## What the inventory is given, for the views that list or need it.
const OBJECTS: Array[StringName] = [&"notice", &"rune_stone", &"spade", &"smoke_bomb"]


func _ready() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "/tmp/encounter.png"
	var players: String = args[1] if args.size() > 1 else DEFAULT_PLAYERS
	var rivals: String = args[2] if args.size() > 2 else DEFAULT_RIVALS

	await get_tree().process_frame  # let the root finish installing its children
	var ui := ENCOUNTER.instantiate()
	get_tree().root.add_child(ui)
	ui.begin(players.split(","), rivals.split(","), {}, [], SEED)

	for _i in range(SETTLE_FRAMES):
		await get_tree().process_frame
	_show_view(ui, args[3] if args.size() > 3 else "bar")
	if args.size() > 4 and args[4] == "open":
		ui._toggle_debug_view()
		ui._toggle_log()
	for _i in range(SETTLE_FRAMES):
		await get_tree().process_frame

	# The active name fades in and out with the clock: shown in full, for two shots to compare.
	for cell in ui._timeline_row.get_children().filter(func(c): return c.has_meta("individual")):
		cell.set_process(false)
		cell._name_label.modulate.a = 1.0
	await get_tree().process_frame

	var image := get_viewport().get_texture().get_image()
	var err := image.save_png(out)
	print("[shot] encounter -> %s (%s)" % [out, "OK" if err == OK else "err %d" % err])
	get_tree().quit(0 if err == OK else 1)


## Puts the screen in the state to photograph, for the first character of the duo.
func _show_view(ui: Node, view: String) -> void:
	var manager: EncounterManager = ui._manager
	var who: EncounterIndividual = manager.players[0]
	for id in OBJECTS:
		GameSession.add_object(id)
	if view == "agent":
		CoalVetch.appears(manager, manager.VETCH_ABILITY)
	ui._actions.show_actions(who, manager)
	match view:
		"dialogue", "dialogue_open":
			var rival: EncounterIndividual = manager.rivals[0]
			if view == "dialogue_open":
				rival.mood.shift(Vector2i(4, 4))
			var written: Array = GameData.dialogues_for(rival.species_id())
			if written.is_empty():
				push_error("[shot] nothing is written for %s" % rival.species_id())
				return
			Dialogues.hold.call(manager, written[0], rival, who)
		"abilities":
			ui._actions.show_abilities(who, manager)
		"objects":
			ui._actions.show_objects(who, manager)
		"targets":
			ui._actions.show_targets(
				tr("UI_ENCOUNTER_ACTION_EXAMINE"),
				manager.living_opponents(who),
				func(_t): return null,
				func(): pass
			)
