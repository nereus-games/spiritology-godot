## Headless check on what examinable decor and grounds hand out, against the design doc's "Walls +
## Decors": which varieties each one informs about, and the costume gooey marks and posters may
## hold. The rivals they may stir up are in spawn_rules_check.gd.
##
## Runs on the "rivals" scenario. Run with:
## Godot --headless --path . res://scenes/dev/decor_finds_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
extends "res://scripts/dev/check_harness.gd"

const ScenarioCatalog := preload("res://scripts/dev/scenario_catalog.gd")
const Placer := preload("res://scripts/exploration/mechanism_placer.gd")
const EXPLORATION := preload("res://scenes/exploration/exploration.tscn")
const Decor := preload("res://scripts/exploration/mechanisms/examinable_decor.gd")
const Litter := preload("res://scripts/exploration/mechanisms/litter.gd")
const CrumblyGround := preload("res://scripts/exploration/mechanisms/crumbly_ground.gd")

const TILE := Vector3i(4, 0, 4)

var _messages: Array[String] = []


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame
	_check_pools()
	ScenarioCatalog.selected_id = &"rivals"
	var scene = EXPLORATION.instantiate()
	get_tree().root.add_child(scene)
	await get_tree().process_frame
	var dm = scene.get_node("DungeonManager")
	var player = scene.get_node("Player")
	player.teleport_to(Vector3i(4, 0, 5))
	dm.message_posted.connect(func(text: String): _messages.append(text))
	await _check_costumes(dm, player)
	scene.queue_free()
	await get_tree().process_frame
	_finish()


## The doc's table, minus néarog and mazir, which have no species page.
func _check_pools() -> void:
	print("[who each one informs about]")
	_check_pool(
		CrumblyGround.INFO_SPECIES,
		["mastel", "kurkab", "sopiark", "firulis", "skorpis", "yilir"],
		"crumbly ground"
	)
	_check_pool(
		Litter.INFO_SPECIES,
		["firulis", "razel", "kalilk", "vilgane", "zuk", "hibulus", "fonechal"],
		"litter"
	)
	_check_pool(
		Decor.POOLS[Decor.DecorType.GOOEY_MARKS],
		["kurkab", "malcouli", "senskor", "spodra", "sadakbia", "kalilk", "sopiark"],
		"gooey marks"
	)
	_check_pool(
		Decor.POOLS[Decor.DecorType.POSTERS],
		["jezal", "zuk", "fopin", "oleni", "erzelak", "ravbak", "gelmi", "niyat"],
		"posters"
	)
	_check_pool(
		Decor.POOLS[Decor.DecorType.SCRATCH_MARKS],
		["yadol", "gaiaz", "draka", "kalilk", "razel", "erdouss", "vernal"],
		"scratch marks"
	)


func _check_pool(pool: Array, expected: Array, label: String) -> void:
	var names: Array = pool.map(func(id): return String(id))
	names.sort()
	expected.sort()
	_check(names == expected, "%s: the doc's varieties (%s)" % [label, ", ".join(names)])


func _check_costumes(dm, player) -> void:
	print("[costumes]")
	var balance := BalanceData.current()
	_check(is_equal_approx(balance.decor_costume_chance, 0.05), "the chance is the doc's 5 %")
	var saved_chance := balance.decor_costume_chance
	var saved_spawn := balance.decor_spawn_chance
	var saved_psy: int = GameSession.psy_score
	GameSession.psy_score = 0

	balance.decor_costume_chance = 1.0
	await _expect(dm, player, Decor.DecorType.GOOEY_MARKS, &"malcouli_costume", &"malcouli")
	await _expect(dm, player, Decor.DecorType.POSTERS, &"niyat_costume", &"niyat")
	var before := _costumes()
	await _examine(dm, player, Decor.DecorType.SCRATCH_MARKS)
	_check(_costumes() == before, "scratch marks hold none")

	balance.decor_costume_chance = 0.0
	await _examine(dm, player, Decor.DecorType.POSTERS)
	_check(_costumes() == before and _messages.is_empty(), "a null chance gives and says nothing")

	# With rivals on top, the banner shows one message: it must say both.
	balance.decor_costume_chance = 1.0
	balance.decor_spawn_chance = 1.0
	GameSession.psy_score = balance.decor_psy_threshold + 1
	await _examine(dm, player, Decor.DecorType.POSTERS)
	_check(
		(
			_messages.size() == 1
			and _messages[0].contains(tr("OBJECT_NIYAT_COSTUME_NAME"))
			and _messages[0].contains(tr("UI_DECOR_RIVALS"))
		),
		"a costume and rivals are told in one message (%s)" % [_messages]
	)

	balance.decor_costume_chance = saved_chance
	balance.decor_spawn_chance = saved_spawn
	GameSession.psy_score = saved_psy


## Examining `type` gives one `costume`, which disguises as `species`, and says so.
func _expect(dm, player, type: int, costume: StringName, species: StringName) -> void:
	var before := GameSession.object_count(costume)
	await _examine(dm, player, type)
	_check(GameSession.object_count(costume) == before + 1, "%s is found" % costume)
	var data: ObjectData = GameData.object(costume)
	_check(
		(
			data != null
			and data.effect == GameEnums.ObjectEffect.DISGUISE
			and data.species_id == species
			and _messages.size() == 1
			and _messages[0].contains(tr(data.name_key()))
		),
		"...a costume of %s, and the player is told (%s)" % [species, _messages]
	)


func _costumes() -> int:
	return (
		GameSession.object_count(&"malcouli_costume") + GameSession.object_count(&"niyat_costume")
	)


## Examines a fresh piece of decor of `type`; what it says is in [member _messages].
func _examine(dm, player, type: int) -> void:
	var decor = Placer.place(dm, Decor, TILE, {"decor_type": type})
	await get_tree().process_frame
	_messages.clear()
	await decor.examine(player)
	await get_tree().process_frame
	decor.queue_free()
	await get_tree().process_frame
