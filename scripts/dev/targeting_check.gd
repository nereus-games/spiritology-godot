## Headless check of whom an ability lets the player pick, and of the Variable energy.
##
## Each ability's script declares its targeting ([method AbilityScript.targeting]); the menu and
## the automatic agents both read it through [method EncounterManager.candidate_targets]. Before
## that, the tags guessed: Sneak Attack offered a choice it then ignored, Saving Face offered none,
## Self-Demand asked for a rival, and Thermal Beam took one pick out of three.
##
## Run with: Godot --headless --path . res://scenes/dev/targeting_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const EncounterAction := preload("res://scripts/encounter/encounter_action.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")

const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const SCRIPTS_DIR := "res://scripts/encounter/effects/abilities/"

## The last ability action the encounter played, caught from [signal EncounterManager.turn_taken].
var _played: EncounterAction = null
## Everyone's DEN right after that action, before anyone else acts.
var _den_after: Dictionary = {}


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	get_tree().root.size = Vector2i(1280, 720)
	_check_declarations()
	await _check_candidates()
	await _check_variable_without_weakness()
	await _check_sneak_attack()
	await _check_saving_face()
	await _check_thermal_beam()
	await _check_thermal_beam_alone()
	_finish()


func _tr(key: String) -> String:
	return String(TranslationServer.translate(key))


func _check_declarations() -> void:
	print("[every implemented ability declares its targeting]")
	var missing: Array = []
	for file in DirAccess.get_files_at(SCRIPTS_DIR):
		if not file.ends_with(".gd"):
			continue
		var source := FileAccess.get_file_as_string(SCRIPTS_DIR + file)
		if source.begins_with("# @unimplemented"):
			continue
		if not source.contains("\nfunc targeting() -> Targeting:"):
			missing.append(file.get_basename())
	_check(missing.is_empty(), "none left to the tags' guess (%s)" % ", ".join(missing))


## An encounter on screen, a player character choosing, against ravbak and skorpis.
func _open(duo: Array) -> Node:
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin(duo, [&"ravbak", &"skorpis"], {}, [], 5)
	for i in 30:
		await get_tree().process_frame
		if ui._agent.pending_individual != null:
			break
	_played = null
	ui._manager.turn_taken.connect(
		func(_who, action, _lines):
			if _played == null and action.kind == EncounterAction.Kind.ABILITY:
				_played = action
				for f in ui._manager.players + ui._manager.rivals:
					_den_after[f] = f.den
	)
	return ui


func _close(ui) -> void:
	ui.queue_free()
	for i in 3:
		await get_tree().process_frame


## The character choosing, with `ability` in its repertoire and the ETH to play it.
func _chooser(ui, ability: StringName) -> EncounterIndividual:
	var who: EncounterIndividual = ui._agent.pending_individual
	if who == null:
		return null
	if not who.ability_ids.has(ability):
		who.ability_ids.append(ability)
	who.eth = who.max_eth
	return who


func _teammate(ui, who: EncounterIndividual) -> EncounterIndividual:
	for p in ui._manager.players:
		if p != who:
			return p
	return null


func _options(ui) -> Array:
	var out := []
	for c in ui._options.get_children():
		if c is Button and not c.is_queued_for_deletion():
			out.append(c)
	return out


## Presses the ability called `ability` in the ability list.
func _choose(ui, who: EncounterIndividual, ability: StringName) -> bool:
	ui._actions.show_abilities(who, ui._manager)
	var name := _tr("ABILITY_%s_NAME" % GameEnums.key_token(ability))
	for b in _options(ui):
		if b.text.begins_with(name) and not b.disabled:
			b.pressed.emit()
			return true
	_check(false, "%s is in the list and playable" % name)
	return false


func _ability(id: StringName) -> AbilityData:
	return load("res://data/abilities/%s.tres" % id)


func _check_candidates() -> void:
	print("[whom each ability lets the player pick]")
	var ui = await _open([&"gaiaz", &"senskor"])
	var m = ui._manager
	var who: EncounterIndividual = _chooser(ui, &"sneak_attack")
	_check(who != null, "a character is choosing")
	if who == null:
		await _close(ui)
		return
	var mate := _teammate(ui, who)
	var rivals: Array = m.living_opponents(who)
	_check(rivals.size() == 2, "two rivals stand")
	_check(m.candidate_targets(who, _ability(&"sneak_attack")).is_empty(), "Sneak Attack: nobody")
	_check(m.candidate_targets(who, _ability(&"self_demand")).is_empty(), "Self-Demand: nobody")
	_check(
		m.candidate_targets(who, _ability(&"saving_face")) == [who, mate],
		"Saving Face: the user or its teammate"
	)
	_check(m.candidate_targets(who, _ability(&"priming")) == [mate], "Priming: the teammate only")
	_check(m.candidate_targets(who, _ability(&"thermal_beam")) == rivals, "Thermal Beam: a rival")
	_check(
		m.candidate_targets(who, _ability(&"warning")) == [mate] + rivals,
		"Warning: anyone but the user"
	)

	print("[Variable is the user's current weakness]")
	var weakness: GameEnums.Energy = m._weakness_now(who)
	_check(weakness != GameEnums.Energy.NONE, "the user has a weakness to read")
	_check(m.ability_energy(_ability(&"self_demand"), who) == weakness, "Self-Demand takes it")
	_check(
		m.ability_energy(_ability(&"self_demand"), mate) == m._weakness_now(mate),
		"and the teammate's own, when the teammate plays it"
	)
	_check(
		m.ability_energy(_ability(&"miasma_bomb"), who) == m._round_energy,
		"Random stays the round's energy"
	)
	var hint: String = ui._actions.ability_description(_ability(&"self_demand"), weakness)
	_check(
		hint.begins_with(_tr("UI_ENERGY_VARIABLE_HINT")),
		"the list explains what Variable means (%s)" % hint
	)
	await _close(ui)


## With no weakness to read, a Variable ability's energy is drawn at random: for each individual
## on its own, once a round, and without touching the encounter's main dice.
func _check_variable_without_weakness() -> void:
	print("[Variable without a weakness: random, one's own, redrawn every round]")
	var ui = await _open([&"senskor", &"gaiaz"])
	var m = ui._manager
	var ability := _ability(&"self_demand")
	var everyone: Array = m.all_players + m.all_rivals
	var steady := true
	var apart := 0
	var off_round := 0
	var seen: Dictionary = {}
	for i in 60:
		m._begin_round()
		var drawn: Array = []
		for f in everyone:
			f.override_weakness(GameEnums.Energy.NONE)
			drawn.append(m.ability_energy(ability, f))
			steady = steady and m.ability_energy(ability, f) == drawn.back()
			seen[drawn.back()] = true
			off_round += int(drawn.back() != m._round_energy)
		apart += int(drawn.count(drawn[0]) < drawn.size())
	_check(steady, "the same however often it is read in a round")
	_check(apart > 0, "not the same for everyone (%d rounds of 60)" % apart)
	_check(off_round > 0, "nor tied to the round's energy")
	_check(
		seen.size() == GameEnums.ELEMENTS.size() and not seen.has(GameEnums.Energy.NONE),
		"each of the five energies comes up, and never none"
	)
	var before: int = m.rng.state
	m._draw_own_energies()
	_check(m.rng.state == before, "the encounter's main dice are left alone")
	await _close(ui)


func _check_sneak_attack() -> void:
	print("[Sneak Attack is played at once, on the last rival in the order]")
	var ui = await _open([&"zuk", &"zuk"])
	var who := _chooser(ui, &"sneak_attack")
	if who == null or not await _choose_and_wait(ui, who, &"sneak_attack"):
		await _close(ui)
		return
	_check(_played != null and _played.targets.is_empty(), "no target asked for, none named")
	await _close(ui)


## Presses the ability and lets the encounter play it.
func _choose_and_wait(ui, who: EncounterIndividual, ability: StringName) -> bool:
	if not _choose(ui, who, ability):
		return false
	for i in 10:
		await get_tree().process_frame
		if _played != null:
			break
	return true


func _check_saving_face() -> void:
	print("[Saving Face asks which team member]")
	var ui = await _open([&"senskor", &"gaiaz"])
	var who := _chooser(ui, &"saving_face")
	if who == null or not _choose(ui, who, &"saving_face"):
		await _close(ui)
		return
	var mate := _teammate(ui, who)
	var options := _options(ui)
	_check(
		ui._prompt.text == _tr("UI_ENCOUNTER_CHOOSE_TARGET") % _tr("ABILITY_SAVING_FACE_NAME"),
		"it asks for a target"
	)
	_check(options.size() == 3, "the user, its teammate, and Back")
	mate.den = 1
	if options.size() == 3:
		options[1].pressed.emit()
		for i in 10:
			await get_tree().process_frame
			if _played != null:
				break
		_check(_played != null and _played.targets == [mate], "aimed at the teammate")
		_check(
			_den_after.get(mate, 0) > 1, "the teammate recovered DEN (%d)" % _den_after.get(mate, 0)
		)
	await _close(ui)


func _check_thermal_beam() -> void:
	print("[Thermal Beam: three picks, one at a time, Back undoing one]")
	var ui = await _open([&"razel", &"razel"])
	var who := _chooser(ui, &"thermal_beam")
	if who == null or not _choose(ui, who, &"thermal_beam"):
		await _close(ui)
		return
	var name := _tr("ABILITY_THERMAL_BEAM_NAME")
	var rivals: Array = ui._manager.living_opponents(who)
	_check(ui._prompt.text == _tr("UI_ENCOUNTER_PICK_COUNT") % [name, 1, 3], "first pick, 1/3")
	_options(ui)[0].pressed.emit()
	_check(ui._prompt.text == _tr("UI_ENCOUNTER_PICK_COUNT") % [name, 2, 3], "second pick, 2/3")
	_check(
		ui._description.text == _tr("UI_ENCOUNTER_PICKED_SO_FAR") % rivals[0].display_name(),
		"the first pick is shown"
	)
	_options(ui)[-1].pressed.emit()  # Back
	_check(ui._prompt.text == _tr("UI_ENCOUNTER_PICK_COUNT") % [name, 1, 3], "Back undoes it")
	_options(ui)[-1].pressed.emit()
	_check(
		ui._prompt.text.begins_with(_tr("UI_ENCOUNTER_CHOOSE_ABILITY").get_slice("%", 0)),
		"Back from the first pick returns to the abilities"
	)
	_choose(ui, who, &"thermal_beam")
	_options(ui)[0].pressed.emit()
	_options(ui)[1].pressed.emit()
	_check(ui._prompt.text == _tr("UI_ENCOUNTER_PICK_COUNT") % [name, 3, 3], "third pick, 3/3")
	_options(ui)[1].pressed.emit()
	for i in 10:
		await get_tree().process_frame
		if _played != null:
			break
	_check(
		_played != null and _played.targets == [rivals[0], rivals[1], rivals[1]],
		"the three picks are played, repeats kept"
	)
	await _close(ui)


func _check_thermal_beam_alone() -> void:
	print("[Thermal Beam against a single rival asks nothing]")
	var ui = await _open([&"razel", &"razel"])
	var who := _chooser(ui, &"thermal_beam")
	if who == null:
		await _close(ui)
		return
	var rivals: Array = ui._manager.living_opponents(who)
	rivals[1].den = 0
	var alone = rivals[0]
	if not await _choose_and_wait(ui, who, &"thermal_beam"):
		await _close(ui)
		return
	_check(
		_played != null and _played.targets == [alone, alone, alone],
		"all three on the one rival left"
	)
	await _close(ui)
