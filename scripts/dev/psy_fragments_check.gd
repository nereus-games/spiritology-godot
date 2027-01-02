## Headless check of the PSY ladder's encyclopaedia consequences: above PSY 20 a damaged fragment
## is likelier to be destroyed and a temporary oddity (changed icons) may begin; above PSY 30 each
## batch of fragments brings one more parasitic fragment; above PSY 40 a poisoned player cannot
## open the encyclopaedia.
##
## Run with: Godot --headless --path . res://scenes/dev/psy_fragments_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const Desk := preload("res://scripts/encyclopaedia/puzzle_desk.gd")
const GridView := preload("res://scripts/ui/encyclopaedia_grid_view.gd")
const Art := preload("res://scripts/ui/encyclopaedia_art.gd")
const EncounterIndividual := preload("res://scripts/encounter/encounter_individual.gd")
const ENCOUNTER_SCENE := "res://scenes/encounter/encounter.tscn"
const MAIN := &"ravbak"
const TEAMMATE := &"razel"
const Screen := preload("res://scripts/ui/encyclopaedia_screen.gd")
const SPECIES := &"kalilk"


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_check_parasites()
	_check_destruction()
	_check_oddities()
	_check_grid_icons()
	await _check_ability_icons()
	await _check_view_refusal()
	GameSession.reset()
	_finish()


func _check_parasites() -> void:
	print("parasitic fragments")
	for psy in [0, 30, 31]:
		GameSession.reset()
		GameSession.psy_score = psy
		GameSession.add_ifp(SPECIES, 2)
		_check(GameSession.parasitic_fragments(SPECIES) == 0, "PSY %d: no batch, no parasite" % psy)
		GameSession.add_ifp(SPECIES, 1)
		var expected := 2 if psy > 30 else 1
		_check(GameSession.true_fragments(SPECIES) == 1, "PSY %d: one true fragment" % psy)
		_check(
			GameSession.parasitic_fragments(SPECIES) == expected,
			"PSY %d: %d parasitic" % [psy, expected]
		)
		GameSession.add_ifp(SPECIES, 6)
		_check(
			GameSession.parasitic_fragments(SPECIES) == expected + 2 + (1 if psy > 30 else 0),
			"PSY %d: one extra per batch, not per fragment" % psy
		)


func _check_destruction() -> void:
	print("destruction risk")
	for psy in [20, 21]:
		GameSession.reset()
		GameSession.psy_score = psy
		var desk := Desk.new(Vector2i(24, 16), 4, 7)
		desk.balance = BalanceData.current().duplicate() as BalanceData
		desk.balance.puzzle_destroy_chance = 0.0
		var live := BalanceData.current()
		var saved := live.psy_destroy_bonus
		live.psy_destroy_bonus = 1.0
		desk.destroy_bonus = GameSession.psy_destroy_bonus()
		live.psy_destroy_bonus = saved
		desk.add_correct(0, Vector2i(0, 0), PackedInt32Array([1, 7, 2, 3]))
		desk.add_correct(1, Vector2i(1, 0), PackedInt32Array([4, 9, 5, 56]))
		desk.add_correct(2, Vector2i(2, 0), PackedInt32Array([8, 10, 12, 56]))
		desk.place(0, Vector2i(2, 2))
		desk.place(2, Vector2i(9, 2))
		var destroyed := false
		for _i in 2:
			desk.move(2, Vector2i.LEFT)
		var r = desk.move(2, Vector2i.LEFT)
		for snap in r.snaps:
			destroyed = destroyed or not snap.destroyed.is_empty()
		_check(destroyed == (psy > 20), "PSY %d: damaged fragment destroyed = %s" % [psy, psy > 20])


func _check_oddities() -> void:
	print("oddities")
	GameSession.reset()
	var balance := BalanceData.current()
	GameSession.oddity_rng.seed = 1
	var saved := balance.psy_oddity_chance
	balance.psy_oddity_chance = 1.0
	GameSession.psy_score = 20
	GameSession.register_encounter_end(false)
	_check(GameSession.active_oddity == &"", "PSY 20: no oddity")
	GameSession.psy_score = 21
	GameSession.register_encounter_end(false)
	_check(GameSession.active_oddity == &"", "PSY 21 before event #3: no oddity")
	GameSession.fired_events[String(balance.psy_oddity_after_event)] = true
	GameSession.register_encounter_end(false)
	var begun := GameSession.active_oddity
	_check(begun in balance.psy_oddity_ids, "PSY 21 after event #3: an oddity begins (%s)" % begun)
	for _i in balance.psy_oddity_encounters - 1:
		GameSession.register_encounter_end(false)
	_check(GameSession.oddity_active(begun), "it lasts its encounters")
	GameSession.register_encounter_end(false)
	_check(GameSession.active_oddity == &"", "then it ends: temporary")
	var seen := {}
	for _i in 40:
		GameSession.register_encounter_end(false)
		seen[GameSession.active_oddity] = true
	_check(
		seen.has(&"encyclopaedia_icons") and seen.has(&"ability_icons"),
		"either oddity may begin (%s)" % [seen.keys()]
	)
	GameSession.reset()
	_check(GameSession.active_oddity == &"", "a new game starts clean")
	balance.psy_oddity_chance = saved


func _check_grid_icons() -> void:
	print("the encyclopaedia's icons")
	GameSession.reset()
	GameSession.main_character = MAIN
	GameSession.teammate = TEAMMATE
	var species: Array = GameData.all_species()
	# One page in three known, its icon black.
	for i in range(0, species.size(), 3):
		GameSession.add_ifp(species[i].id, 1)
	var own: Array = species.map(func(sp: SpeciesData) -> StringName: return sp.id)
	_check(_grid_icons(species) == _pictures(own), "no oddity: every species its own icon")
	GameSession.active_oddity = &"ability_icons"
	_check(_grid_icons(species) == _pictures(own), "nor does the other oddity change them")

	GameSession.active_oddity = &"encyclopaedia_icons"
	GameSession.oddity_seed = 1
	var first := _grid_icons(species)
	var duo := _pictures([MAIN, TEAMMATE])
	var strays := first.filter(func(icon: String) -> bool: return not icon in duo)
	_check(strays.is_empty(), "the oddity: only the duo's icons (%d others)" % strays.size())
	_check(duo[0] in first and duo[1] in first, "...the main character's and the teammate's both")
	_check(_grid_icons(species) == first, "...the same when the encyclopaedia is opened again")
	GameSession.oddity_seed = 2
	_check(_grid_icons(species) != first, "...drawn anew by another oddity")
	var grid := _grid(species)
	var misplaced := 0
	for i in species.size():
		misplaced += 1 if grid._icons[i].visible != GameSession.knows_species(species[i].id) else 0
	_check(misplaced == 0, "an unknown species still has none (%d misplaced)" % misplaced)
	grid.free()


func _grid(species: Array) -> Node:
	var grid := GridView.new()
	add_child(grid)
	grid.setup(species, &"")
	return grid


## What each cell of a freshly opened grid shows, as [method _picture] names it.
func _grid_icons(species: Array) -> Array:
	var grid := _grid(species)
	var out: Array = []
	for icon in grid._icons:
		out.append(_picture(icon.texture))
	grid.free()
	return out


func _pictures(ids: Array) -> Array:
	return ids.map(func(id: StringName) -> String: return _picture(Art.icon(id)))


## The file an icon is cut from, or the placeholder disc.
func _picture(icon: Texture2D) -> String:
	return icon.atlas.resource_path if icon is AtlasTexture else "disc"


func _check_ability_icons() -> void:
	print("the encounter Ability list's icons")
	GameSession.reset()
	GameSession.main_character = MAIN
	GameSession.teammate = TEAMMATE
	var ui = load(ENCOUNTER_SCENE).instantiate()
	get_tree().root.add_child(ui)
	ui.begin([MAIN, TEAMMATE], [&"skorpis"], {}, [], 5)
	for i in 30:
		await get_tree().process_frame
		if ui._agent.pending_individual != null:
			break
	var own := _list_icons(ui)
	_check(own.any(func(icon) -> bool: return icon != null), "abilities show their energy's icon")
	GameSession.active_oddity = &"encyclopaedia_icons"
	_check(_list_icons(ui) == own, "the encyclopaedia's oddity leaves them alone")
	GameSession.active_oddity = &"ability_icons"
	var changed := _list_icons(ui)
	var teammate := _picture(Art.icon(TEAMMATE))
	var wrong := 0
	for i in own.size():
		var as_expected: bool = (
			changed[i] == null if own[i] == null else _picture(changed[i]) == teammate
		)
		wrong += 0 if as_expected else 1
	_check(wrong == 0, "the oddity: each becomes the teammate's (%d do not)" % wrong)
	GameSession.active_oddity = &""
	_check(_list_icons(ui) == own, "...and its own again afterwards")
	ui.queue_free()
	await get_tree().process_frame


## The icons of the main character's Ability list, opened afresh, null where there is none.
func _list_icons(ui: Node) -> Array:
	var who: EncounterIndividual = ui._manager.players[0]
	ui._actions.show_abilities(who, ui._manager)
	var out: Array = []
	for option in ui._menu._options.get_children():
		out.append(option.icon)
	return out


func _check_view_refusal() -> void:
	print("poison and the encyclopaedia")
	for case in [[40, true, false], [41, false, false], [41, true, true]]:
		GameSession.psy_score = case[0]
		var screen := Screen.new()
		screen.poisoned = case[1]
		add_child(screen)
		await get_tree().process_frame
		_check(
			screen.is_forbidden() == case[2],
			"PSY %d, poisoned %s: forbidden %s" % [case[0], case[1], case[2]]
		)
		_check(
			(screen._grid == null) == case[2],
			"PSY %d, poisoned %s: grid shown only if allowed" % [case[0], case[1]]
		)
		screen.queue_free()
		await get_tree().process_frame
