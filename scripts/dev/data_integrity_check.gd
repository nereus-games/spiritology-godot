## Headless check on the integrity of `data/` and `translations/`. Exits 1 if any of it
## regresses.
##
## Run with: Godot --headless --path . res://scenes/dev/data_integrity_check.tscn
## As a start scene rather than --script; see geometry_check.gd.
##
## WHY this check matters: the .tres and .po files are WRITTEN BY HAND. While a generator
## produced them their consistency was guaranteed by construction; it no longer is. A typo in a
## slug, a forgotten translation key or an out-of-range enum raise NO error at load — the game
## starts and misbehaves later. This is where that has to stop, and nowhere else.
##
## What counts as a FAILURE: any internal inconsistency — a dead reference, a missing key, an
## en/fr divergence, an out-of-range enum. What is only a COUNT: known content gaps, such as
## descriptions not yet written or sprites not yet drawn. A check that fails on content still to
## be produced stops signalling regressions.
extends "res://scripts/dev/check_harness.gd"

const Reactions := preload("res://scripts/moods/reactions.gd")
const Parser := preload("res://scripts/dungeon/dungeon_map_parser.gd")

const SPECIES_DIR := "res://data/species/"
const ABILITIES_DIR := "res://data/abilities/"
const OBJECTS_DIR := "res://data/objects/"
const DIALOGUES_DIR := "res://data/dialogues/"
const DUNGEONS_DIR := "res://data/dungeons/"
const SCENARIOS_DIR := "res://data/scenarios/"
const SPRITE_DIR := "res://assets/sprites/spirimonsters/"

const PO_EN := "res://translations/en.po"
const PO_FR := "res://translations/fr.po"

## Key prefixes backed by data: each must have its .tres, and the other way round. UI_* keys are
## written by hand and out of scope.
const DATA_PREFIXES := [
	"SPECIES_", "ABILITY_", "TALENT_", "OBJECT_", "DUNGEON_", "SCENARIO_", "DIALOGUE_"
]

## Code constants holding species slugs whose NAME does not say so. The sweep only picks up
## constants with "SPECIES" in the name — hence the name of THIS one, which has to escape it so
## it does not check itself. The exceptions are listed by hand rather than renamed: renaming game
## code to suit a test is a test dressed up as a refactor.
const EXTRA_SLUG_CONSTANTS := {
	"res://scripts/exploration/mechanisms/examinable_decor.gd": ["POOLS"],
}

var _species: Dictionary = {}  ## id -> SpeciesData
var _abilities: Dictionary = {}  ## id -> AbilityData
var _talents: Dictionary = {}  ## id -> TalentData
var _objects: Dictionary = {}  ## id -> ObjectData
var _dialogues: Dictionary = {}  ## id -> DialogueData
var _dungeons: Dictionary = {}  ## id -> DungeonConfig
var _scenarios: Dictionary = {}  ## id -> ScenarioData (the exploration test scenarios)


## A failure listing the offenders, truncated: thirty slugs in a heap drown the useful part.
func _check_empty(offenders: Array, label: String) -> void:
	if offenders.is_empty():
		_check(true, label)
		return
	var shown := offenders.slice(0, 6)
	var suffix := "" if offenders.size() <= 6 else " … (+%d)" % (offenders.size() - 6)
	_check(false, "%s — %s%s" % [label, ", ".join(shown), suffix])


func _ready() -> void:
	_run_all()


func _run_all() -> void:
	await get_tree().process_frame  # let the autoloads (GameData) load
	_check_loading()
	_check_enums()
	_check_balance()
	_check_rival_spawns()
	_check_cross_refs()
	_check_dialogues()
	_check_code_species_refs()
	_check_translations()
	_check_sprites()
	_finish()


# --------------------------------------------------------------------------
# Loading: every .tres loads, types, and has an id matching its file name
# --------------------------------------------------------------------------


func _check_loading() -> void:
	print("— loading —")
	var unloadable: Array = []
	var untyped: Array = []
	var mismatched: Array = []
	var total := 0
	for dir_path in [
		SPECIES_DIR, ABILITIES_DIR, OBJECTS_DIR, DIALOGUES_DIR, DUNGEONS_DIR, SCENARIOS_DIR
	]:
		for file_name in _tres_files(dir_path):
			total += 1
			var path: String = dir_path + file_name
			var res := load(path)
			if res == null:
				unloadable.append(file_name)
				continue
			var registry = _registry_for(res)
			if registry == null:
				untyped.append(file_name)
				continue
			if not ("id" in res) or String(res.id) == "":
				untyped.append("%s (empty id)" % file_name)
				continue
			# The file name is authoritative elsewhere in the code (`data/species/%s.tres` % slug,
			# `assets/.../%s.png` % slug), so an id that drifts from it breaks those lookups
			# without a word. Compared through key_token so the file name's Unicode form does not
			# trip it up — macOS writes accents in NFD, not NFC.
			if GameEnums.key_token(file_name.get_basename()) != GameEnums.key_token(res.id):
				mismatched.append("%s != id '%s'" % [file_name, res.id])
				continue
			registry[res.id] = res
	_check(total > 0, "%d resources found under data/" % total)
	_check_empty(unloadable, "every resource loads")
	_check_empty(untyped, "every resource has a known type and id")
	_check_empty(mismatched, "each resource's id matches its file name")
	print(
		(
			"  ·    %d species, %d abilities, %d talents, %d objects, %d dungeons, %d scenarios"
			% [
				_species.size(),
				_abilities.size(),
				_talents.size(),
				_objects.size(),
				_dungeons.size(),
				_scenarios.size()
			]
		)
	)
	# GameData redoes this sorting at boot with its own routing logic, so a discrepancy would mean
	# the autoload is not seeing the same data as this check.
	_check(
		GameData.all_species().size() == _species.size(),
		"GameData sees the same species (%d)" % GameData.all_species().size()
	)


func _tres_files(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".tres"):
			out.append(f)
	out.sort()
	return out


## The registry matching a resource's type, or null when the type is unknown.
func _registry_for(res: Resource):
	if res is SpeciesData:
		return _species
	if res is TalentData:
		return _talents
	if res is AbilityData:
		return _abilities
	if res is ObjectData:
		return _objects
	if res is DialogueData:
		return _dialogues
	if res is DungeonConfig:
		return _dungeons
	if res is ScenarioData:
		return _scenarios
	return null


# --------------------------------------------------------------------------
# Enums: the .tres store bare integers, so an out-of-range value goes unnoticed
# --------------------------------------------------------------------------


func _check_enums() -> void:
	print("— enums —")
	var bad: Array = []
	for id in _species:
		var sp: SpeciesData = _species[id]
		_expect_enum(bad, id, "spiricosm", sp.spiricosm, GameEnums.Spiricosm)
		_expect_enum(bad, id, "need", sp.need, GameEnums.Empathy)
		for field in ["weakness_first", "weakness_middle", "weakness_last"]:
			_expect_enum(bad, id, field, sp.get(field), GameEnums.Energy)
		if sp.talker_chance < 0.0 or sp.talker_chance > 1.0:
			bad.append("%s.talker_chance = %.2f outside [0, 1]" % [id, sp.talker_chance])
	for id in _abilities:
		var ab: AbilityData = _abilities[id]
		_expect_enum(bad, id, "type", ab.type, GameEnums.AbilityType)
		_expect_enum(bad, id, "energy", ab.energy, GameEnums.Energy)
		_expect_enum(bad, id, "cost", ab.cost, GameEnums.Cost)
	for id in _objects:
		_expect_enum(bad, id, "effect", _objects[id].effect, GameEnums.ObjectEffect)
	for id in _dialogues:
		_expect_enum(bad, id, "format", _dialogues[id].format, GameEnums.DialogueFormat)
		for tone in _dialogues[id].answers:
			_expect_enum(bad, id, "answers", tone, DialogueData.Tone)
	_check_empty(bad, "every enum value is within range")


func _expect_enum(bad: Array, id, field: String, value, enum_dict: Dictionary) -> void:
	if not enum_dict.values().has(int(value)):
		bad.append("%s.%s = %s" % [id, field, value])


# --------------------------------------------------------------------------
# Balance: numbers meant to be tuned, but not to just anything
# --------------------------------------------------------------------------


## `data/balance.tres` exists to be TUNED by hand — that is exactly why it lives in data. These
## bounds therefore impose no value: they only forbid the ones that would break the game silently
## (a negative cost would give ETH back, a base DEN of zero would dissolve everyone on turn one).
func _check_balance() -> void:
	print("— balance —")
	var b := BalanceData.current()
	_check(b != null, "data/balance.tres loads")
	if b == null:
		return
	var bad: Array = []
	for field in [
		"base_den", "base_eth", "damage_mini", "damage_small", "damage_normal", "damage_big"
	]:
		if int(b.get(field)) <= 0:
			bad.append("%s = %s (must be > 0)" % [field, b.get(field)])
	for field in [
		"cost_mini", "cost_normal", "cost_medium", "cost_a_lot", "object_heal_den", "meditate_eth"
	]:
		if int(b.get(field)) < 0:
			bad.append("%s = %s (must be >= 0)" % [field, b.get(field)])
	for field in [
		"modifier_per_condition",
		"meditate_damage_bonus",
		"examine_bonus_step",
		"action_weight_bonus",
		"business_card_talk_bonus",
		"ethos_talk_bonus",
		"rival_talker_weight",
		"rival_weight_commonly",
		"rival_weight_sometimes",
		"rival_weight_rarely",
		"rival_support_need",
		"rival_finish_bonus"
	]:
		if float(b.get(field)) < 0.0:
			bad.append("%s = %s (must be >= 0)" % [field, b.get(field)])
	# Rival decisions: shares stay shares, and every option must keep a chance to be drawn.
	for field in ["rival_talk_chance_base", "rival_repeat_malus"]:
		if not (0.0 <= float(b.get(field)) and float(b.get(field)) <= 1.0):
			bad.append("%s = %s (must be 0..1)" % [field, b.get(field)])
	for field in ["rival_utility_score", "rival_meditate_base", "rival_choice_sharpness"]:
		if float(b.get(field)) <= 0.0:
			bad.append("%s = %s (must be > 0)" % [field, b.get(field)])
	if not (0.0 <= b.hardening_talk_penalty and b.hardening_talk_penalty <= 1.0):
		bad.append("hardening_talk_penalty = %s (must be 0..1)" % b.hardening_talk_penalty)
	if b.listing_abilities_per_hit < 1:
		bad.append("listing_abilities_per_hit = %d (must be >= 1)" % b.listing_abilities_per_hit)
	# Running away must actually move the duo.
	if b.flee_distance_min < 1 or b.flee_distance_max < b.flee_distance_min:
		bad.append(
			(
				"flee_distance_min/max = %d/%d (need 1 <= min <= max)"
				% [b.flee_distance_min, b.flee_distance_max]
			)
		)
	if b.rival_rest_turns < 0:
		bad.append("rival_rest_turns = %d (must be >= 0)" % b.rival_rest_turns)
	# A species must keep a chance of being drawn, and the decor figures must make sense.
	for field in ["spawn_weight_common", "spawn_weight_normal"]:
		if int(b.get(field)) < 1:
			bad.append("%s = %s (must be >= 1)" % [field, b.get(field)])
	for field in ["wave_psy_threshold", "wave_psy_extra_groups", "decor_psy_threshold"]:
		if int(b.get(field)) < 0:
			bad.append("%s = %s (must be >= 0)" % [field, b.get(field)])
	if b.decor_spawn_groups_max < 1 or b.decor_spawn_radius < 1:
		bad.append("decor_spawn_groups_max / decor_spawn_radius must be >= 1")
	if not (0.0 <= b.decor_costume_chance and b.decor_costume_chance <= 1.0):
		bad.append("decor_costume_chance = %s (must be 0..1)" % b.decor_costume_chance)
	# Page assembly: chances stay probabilities, and the stain must leave the edges visible.
	if not (0.0 <= b.puzzle_destroy_chance and b.puzzle_destroy_chance <= 1.0):
		bad.append("puzzle_destroy_chance = %s (must be 0..1)" % b.puzzle_destroy_chance)
	if b.puzzle_stain_rate < 0.0:
		bad.append("puzzle_stain_rate = %s (must be >= 0)" % b.puzzle_stain_rate)
	if not (0.0 <= b.puzzle_stain_max and b.puzzle_stain_max < 1.0):
		bad.append("puzzle_stain_max = %s (must be 0..<1)" % b.puzzle_stain_max)
	# The Coal Vetch: probabilities stay probabilities, and a bribe must delay and cost something.
	for field in [
		"coal_vetch_chance",
		"coal_vetch_steal_appear_chance",
		"coal_vetch_steal_fail_chance",
		"coal_vetch_talk_factor",
		"examine_reaction_chance",
		"flee_withdraw_chance",
		"psy_talker_malus",
		"dialogue_gift_chance",
		"dialogue_pacify_group_chance"
	]:
		if not (0.0 <= float(b.get(field)) and float(b.get(field)) <= 1.0):
			bad.append("%s = %s (must be 0..1)" % [field, b.get(field)])
	for id in b.coal_vetch_agent_species:
		if GameData.species(id) == null:
			bad.append("coal_vetch_agent_species: unknown variety %s" % id)
	for field in [
		"coal_vetch_examine_threshold",
		"coal_vetch_delay_turns",
		"coal_vetch_bribe_base",
		"flee_withdraw_turns"
	]:
		if int(b.get(field)) < 1:
			bad.append("%s = %s (must be >= 1)" % [field, b.get(field)])
	for field in [
		"coal_vetch_bribe_step",
		"coal_vetch_catch_den",
		"dialogue_belittling_psy",
		"dialogue_second_chances"
	]:
		if int(b.get(field)) < 0:
			bad.append("%s = %s (must be >= 0)" % [field, b.get(field)])
	# A HUD at 0 would be gone rather than translucent, and it fades when moving, not the reverse.
	if not (0.0 < b.hud_opacity_moving and b.hud_opacity_moving <= b.hud_opacity):
		bad.append("hud_opacity_moving = %s (must be > 0, <= hud_opacity)" % b.hud_opacity_moving)
	if b.hud_opacity > 1.0:
		bad.append("hud_opacity = %s (must be <= 1)" % b.hud_opacity)
	if b.dialogue_trial_ease < 0.0:
		bad.append("dialogue_trial_ease = %s (must be >= 0)" % b.dialogue_trial_ease)
	bad.append_array(_mood_faults(b))
	_check_empty(bad, "the balance values stay playable")


## The moods: axes with three ranges, factors that are not negative, and a shift for every event the
## code announces, no other.
func _mood_faults(b: BalanceData) -> Array:
	var bad: Array = []
	if b.mood_range_from < 1 or b.mood_axis_max < b.mood_range_from:
		bad.append(
			(
				"mood_range_from/axis_max = %d/%d (need 1 <= from <= max)"
				% [b.mood_range_from, b.mood_axis_max]
			)
		)
	for field in [
		"mood_talk_open",
		"mood_talk_neutral",
		"mood_talk_closed",
		"mood_offence_weight",
		"mood_retreat_weight",
		"rival_flee_score"
	]:
		if float(b.get(field)) < 0.0:
			bad.append("%s = %s (must be >= 0)" % [field, b.get(field)])
	var known: Array = BalanceData.new().mood_events.keys()
	for event in known:
		if not b.mood_events.get(event) is Vector2i:
			bad.append("mood_events: %s has no (listening, drive)" % event)
	for event in b.mood_events:
		if not known.has(event):
			bad.append("mood_events: %s is no event" % event)
	return bad


# --------------------------------------------------------------------------
# Rival spawns: figures a dungeon can be given, but not any
# --------------------------------------------------------------------------


## A dungeon's spawn rules are level design, tuned by hand like the balance. What is refused is
## what would quietly spawn nothing, or nonsense: an inverted range, a random-composition chance
## outside the design doc's 50-100 %, spawns asked for with nowhere to put them, a group with
## nobody in it.
func _check_rival_spawns() -> void:
	print("— rival spawns —")
	var bad: Array = []
	for id in _dungeons:
		var dg: DungeonConfig = _dungeons[id]
		if dg.rival_limit < 0:
			bad.append("%s.rival_limit = %d (0 or more)" % [id, dg.rival_limit])
		for sid in dg.common_species + dg.rare_species:
			if not dg.possible_species.has(sid):
				bad.append("%s: %s is ranked by rarity but not in possible_species" % [id, sid])
		for sid in dg.common_species:
			if dg.rare_species.has(sid):
				bad.append("%s: %s is both common and rare" % [id, sid])
		if dg.random_composition_chance < 0.5 or dg.random_composition_chance > 1.0:
			bad.append(
				"%s.random_composition_chance = %s (0.5 to 1)" % [id, dg.random_composition_chance]
			)
		for field in ["initial_spawns", "spawns_per_wave", "spawn_interval_turns"]:
			if int(dg.get(field)) < 0:
				bad.append("%s.%s = %s (must be >= 0)" % [id, field, dg.get(field)])
		for range_name in ["group_size", "member_max_den", "member_max_eth"]:
			var low: int = dg.get(range_name + "_min")
			var high: int = dg.get(range_name + "_max")
			if low > high:
				bad.append("%s.%s_min/_max = %d/%d (inverted)" % [id, range_name, low, high])
		if dg.group_size_min < 1 or dg.member_max_den_min < 1 or dg.member_max_eth_min < 0:
			bad.append("%s: a random group needs at least 1 member with at least 1 DEN" % id)
		var spawns_asked := (
			dg.initial_spawns > 0 or (dg.spawns_per_wave > 0 and dg.spawn_interval_turns > 0)
		)
		# A dungeon with map files takes its spawn points from the map (`dungeon_loader.gd`).
		if spawns_asked and dg.spawn_points.is_empty() and not _map_has_spawn_points(id):
			bad.append("%s: spawns asked for, but no spawn point" % id)
		if spawns_asked and dg.possible_species.is_empty() and dg.special_compositions.is_empty():
			bad.append("%s: spawns asked for, but nothing to compose a group from" % id)
		if dg.random_composition_chance < 1.0 and dg.special_compositions.is_empty():
			bad.append("%s: a chance of special compositions, but none is listed" % id)
		for list_name in ["special_compositions", "fixed_groups"]:
			var groups: Array = dg.get(list_name)
			for i in groups.size():
				var group: RivalGroupData = groups[i]
				if group == null or group.members.is_empty():
					bad.append("%s.%s[%d] has no member" % [id, list_name, i])
					continue
				for member in group.members:
					if member == null or member.max_den < 1 or member.max_eth < 0:
						bad.append("%s.%s[%d] has a member with no DEN" % [id, list_name, i])
		for i in dg.coal_vetch_arrivals.size():
			var arrival: CoalVetchArrival = dg.coal_vetch_arrivals[i]
			if arrival == null or arrival.turn < 1:
				bad.append("%s.coal_vetch_arrivals[%d] needs a turn of 1 or more" % [id, i])
		if dg.has_corruptible_agent and dg.coal_vetch_arrivals.is_empty():
			bad.append("%s: a corruptible agent, but no agent ever arrives" % id)
	_check_empty(bad, "every dungeon's rival spawn rules can actually spawn")


## Whether `id` has map files holding at least one basic rival spawn point.
func _map_has_spawn_points(id: StringName) -> bool:
	if not Parser.slugs().has(id):
		return false
	for p in Parser.load_slug(id).placements:
		if p["kind"] == &"rival_spawn":
			return true
	return false


# --------------------------------------------------------------------------
# Cross-references: a dead slug only shows up when something follows it
# --------------------------------------------------------------------------


func _check_cross_refs() -> void:
	print("— references —")
	var dead: Array = []
	for id in _species:
		var sp: SpeciesData = _species[id]
		if sp.talent != &"" and not _talents.has(sp.talent):
			dead.append("%s.talent → %s" % [id, sp.talent])
		for field in ["origin_abilities", "also_used_abilities", "encyclopaedia_abilities"]:
			for aid in sp.get(field):
				if not _abilities.has(aid):
					dead.append("%s.%s → %s" % [id, field, aid])
		if sp.forlorn_ability != &"" and not _abilities.has(sp.forlorn_ability):
			dead.append("%s.forlorn_ability → %s" % [id, sp.forlorn_ability])
		if sp.shunned_by != &"" and not _species.has(sp.shunned_by):
			dead.append("%s.shunned_by → %s" % [id, sp.shunned_by])
		if sp.shunned_by == id:
			dead.append("%s.shunned_by → itself" % id)
		for oid in sp.need_objects:
			if not _objects.has(oid):
				dead.append("%s.need_objects → %s" % [id, oid])
		for oid in sp.loot:
			if not _objects.has(oid):
				dead.append("%s.loot → %s" % [id, oid])
	for id in _talents:
		var td: TalentData = _talents[id]
		if td.owner_species != &"" and not _species.has(td.owner_species):
			dead.append("%s.owner_species → %s" % [id, td.owner_species])
	for id in _abilities:
		var ab: AbilityData = _abilities[id]
		if ab.origin_species != &"" and not _species.has(ab.origin_species):
			dead.append("%s.origin_species → %s" % [id, ab.origin_species])
	for id in _objects:
		var ob: ObjectData = _objects[id]
		if ob.species_id != &"" and not _species.has(ob.species_id):
			dead.append("%s.species_id → %s" % [id, ob.species_id])
	for id in _dialogues:
		for sid in _dialogues[id].species:
			if not _species.has(sid):
				dead.append("%s.species → %s" % [id, sid])
		for oid in _dialogues[id].objects:
			if not _objects.has(oid):
				dead.append("%s.objects → %s" % [id, oid])
	for id in _dungeons:
		var dg: DungeonConfig = _dungeons[id]
		for sid in dg.possible_species:
			if not _species.has(sid):
				dead.append("%s.possible_species → %s" % [id, sid])
		for sid in dg.all_rival_species():
			if not _species.has(sid):
				dead.append("%s rival group member → %s" % [id, sid])
	_check_empty(dead, "no dead reference between data")
	var clashes: Array = []
	for id in _dungeons:
		for fault in Reactions.faults(_dungeons[id]):
			clashes.append("%s: %s %s" % [id, fault[0], fault[2]])
	_check_empty(clashes, "every rival group's mood goes with its reaction")

	# The 1:1 talent-to-species relation: every talent is carried, every carrier is acknowledged.
	var unowned: Array = []
	for id in _talents:
		var owner: StringName = _talents[id].owner_species
		if owner == &"" or not _species.has(owner) or _species[owner].talent != id:
			unowned.append("%s (owner_species=%s)" % [id, owner])
	_check_empty(unowned, "every talent is carried by the species that declares it")


# --------------------------------------------------------------------------
# Species named by CODE: a dead slug there triggers nothing at all
# --------------------------------------------------------------------------


## The exploration mechanisms hard-code lists of species: which spirimonster litter can reveal,
## which decor points at whom. A wrong slug there is INVISIBLE — the list simply gives nothing,
## with no error. The `.tres` cross-reference check does not see them, since they are not in the
## data.
##
## The loaded scripts' constants are read rather than parsing GDScript: the constant table is
## exact where a regular expression would only approximate.
func _check_code_species_refs() -> void:
	print("— species named by code —")
	var dead: Array = []
	var checked := 0
	for path in _gd_files("res://scripts/"):
		var script := load(path) as GDScript
		if script == null:
			continue
		var extras: Array = EXTRA_SLUG_CONSTANTS.get(path, [])
		for name in script.get_script_constant_map():
			if not (String(name).contains("SPECIES") or extras.has(String(name))):
				continue
			for slug in _flatten_slugs(script.get_script_constant_map()[name]):
				checked += 1
				if not _species.has(slug):
					dead.append("%s.%s → %s" % [path.get_file(), name, slug])
	_check(checked > 0, "%d species slugs named in the code" % checked)
	_check_empty(dead, "every species named by code exists in data/species/")


## The slugs held in a constant, whether it is an array or a dictionary of arrays — the decor
## pools are indexed by type.
func _flatten_slugs(value) -> Array:
	var out: Array = []
	if value is Array:
		for v in value:
			if v is StringName or v is String:
				out.append(StringName(v))
	elif value is Dictionary:
		for k in value:
			out.append_array(_flatten_slugs(value[k]))
	return out


func _gd_files(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for d in dir.get_directories():
		out.append_array(_gd_files(dir_path.path_join(d)))
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	out.sort()
	return out


# --------------------------------------------------------------------------
# Dialogues: what a format needs to be played
# --------------------------------------------------------------------------


func _check_dialogues() -> void:
	print("— dialogues —")
	var bad: Array = []
	var waiting: Array = []
	for id in _dialogues:
		var d: DialogueData = _dialogues[id]
		if d.species.is_empty():
			waiting.append(id)
		if d.is_question():
			if d.answers.size() < 2 or d.answers.size() > 3:
				bad.append("%s: %d answers (2 or 3)" % [id, d.answers.size()])
			if not d.answers.has(DialogueData.Tone.PLEASING):
				bad.append("%s: no pleasing answer, it cannot be won" % id)
		elif not d.answers.is_empty():
			bad.append("%s: answers, but its format asks no question" % id)
		if d.belittling_answer >= d.answers.size():
			bad.append("%s: belittling_answer %d is no answer" % [id, d.belittling_answer])
		if d.belittling_answer >= 0 and not d.about_teammate:
			bad.append("%s: belittles a teammate it is not about" % id)
		var request := d.format == GameEnums.DialogueFormat.REQUEST
		if not request and (d.attacks or not d.objects.is_empty()):
			bad.append("%s: objects or attacks, but it is no request" % id)
	_check_empty(bad, "every dialogue has what its format needs")
	# A count, not a failure: the doc has yet to say who says them.
	print("  ·    %d dialogues, %d linked to no species yet" % [_dialogues.size(), waiting.size()])


# --------------------------------------------------------------------------
# Translations: a missing key breaks nothing, it just displays its own name
# --------------------------------------------------------------------------


func _check_translations() -> void:
	print("— translations —")
	var en := _parse_po(PO_EN)
	var fr := _parse_po(PO_FR)
	_check(not en["keys"].is_empty() and not fr["keys"].is_empty(), "both .po files parse")
	_check_empty(en["dupes"] + fr["dupes"], "no duplicate msgid")

	# en/fr parity: a key translated on one side only shows its raw slug in the other language.
	var only_en: Array = []
	var only_fr: Array = []
	for k in en["keys"]:
		if not fr["keys"].has(k):
			only_en.append(k)
	for k in fr["keys"]:
		if not en["keys"].has(k):
			only_fr.append(k)
	_check_empty(only_en + only_fr, "en.po and fr.po carry the same keys")

	# Every piece of data has its name translated, in both languages. A dungeon that exists only as
	# a folder of maps (no DungeonConfig yet) counts too.
	var map_names: Array = []
	for slug in Parser.slugs():
		if not _dungeons.has(slug):
			map_names.append("DUNGEON_%s_NAME" % GameEnums.key_token(slug))
	var missing: Array = []
	for key in map_names:
		for po in [["en", en], ["fr", fr]]:
			if not po[1]["keys"].has(key):
				missing.append("%s (%s)" % [key, po[0]])
	for registry in [_species, _abilities, _talents, _objects, _dungeons, _scenarios]:
		for id in registry:
			var key: String = registry[id].name_key()
			for po in [["en", en], ["fr", fr]]:
				if not po[1]["keys"].has(key):
					missing.append("%s (%s)" % [key, po[0]])
	for id in _dialogues:
		for key in _dialogues[id].text_keys():
			for po in [["en", en], ["fr", fr]]:
				if not po[1]["keys"].has(key):
					missing.append("%s (%s)" % [key, po[0]])
	_check_empty(missing, "every piece of data has its text translated in en and fr")

	# The converse: an orphaned data key outlives the data it belonged to and stays invisible.
	# With no idempotent generator to rewrite the .po files, this is the only way to see it.
	var expected := {}
	for key in map_names:
		expected[key] = true
	for id in _dialogues:
		for key in _dialogues[id].text_keys():
			expected[key] = true
	for registry in [_species, _abilities, _talents, _objects, _dungeons, _scenarios]:
		for id in registry:
			var res = registry[id]
			expected[res.name_key()] = true
			for method in ["desc_key", "description_key"]:
				if res.has_method(method):
					expected[res.call(method)] = true
	var orphans: Array = []
	for k in en["keys"]:
		if _is_data_key(k) and not expected.has(k):
			orphans.append(k)
	_check_empty(orphans, "no orphaned data key in the .po files")

	# Every key the code writes out whole must exist: until this was checked, a fallback showing
	# the action's id prettified hid nine missing ones, and French players read "Dig".
	var code_missing: Array = []
	for key in _keys_in_code():
		for po in [["en", en], ["fr", fr]]:
			if not po[1]["keys"].has(key):
				code_missing.append("%s (%s)" % [key, po[0]])
	_check_empty(code_missing, "every key the code names is translated in en and fr")

	# Counts, not failures: content still to write, not inconsistency.
	print(
		(
			"  ·    %d keys en / %d fr; %d empty msgstr en, %d fr"
			% [en["keys"].size(), fr["keys"].size(), en["empty"], fr["empty"]]
		)
	)


## The translation keys written out whole in the game's code, as string literals. A literal that
## ends in "_" is the prefix of keys built at run time, and is not one.
func _keys_in_code() -> Dictionary:
	var keys := {}
	var literal := RegEx.create_from_string('"((?:UI|LOG|TERM)_[A-Z0-9_]*[A-Z0-9])"')
	for root in ["res://scripts", "res://autoloads", "res://resources"]:
		for path in _scripts_under(root):
			if path.begins_with("res://scripts/dev/"):
				continue  # checks name keys to test them, missing ones included
			var text := FileAccess.get_file_as_string(path)
			for m in literal.search_all(text):
				keys[m.get_string(1)] = true
	return keys


func _scripts_under(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir_path):
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	for d in DirAccess.get_directories_at(dir_path):
		out.append_array(_scripts_under(dir_path.path_join(d)))
	return out


func _is_data_key(key: String) -> bool:
	for prefix in DATA_PREFIXES:
		if key.begins_with(prefix):
			return true
	return false


## Minimal .po reading: msgid/msgstr on one line, which is what our files write. Multi-line
## continuations, as in the header, are ignored, with no effect on the keys.
func _parse_po(path: String) -> Dictionary:
	var out := {"keys": {}, "dupes": [], "empty": 0}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var pending := ""
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.begins_with('msgid "') and line.ends_with('"'):
			var key := line.substr(7, line.length() - 8)
			if key == "":
				pending = ""  # the .po header
				continue
			if out["keys"].has(key):
				out["dupes"].append(key)
			out["keys"][key] = ""
			pending = key
		elif line.begins_with('msgstr "') and line.ends_with('"') and pending != "":
			var value := line.substr(8, line.length() - 9)
			out["keys"][pending] = value
			if value == "":
				out["empty"] += 1
			pending = ""
	return out


# --------------------------------------------------------------------------
# Sprites: a declared path must exist; declaring none is simply missing art
# --------------------------------------------------------------------------


func _check_sprites() -> void:
	print("— sprites —")
	var broken: Array = []
	var without := 0
	for id in _species:
		var sp: SpeciesData = _species[id]
		var declared := false
		for field in ["sprite_idle", "sprite_forlorn"]:
			var path: String = sp.get(field)
			if path == "":
				continue
			declared = true
			if not ResourceLoader.exists(path):
				broken.append("%s.%s → %s" % [id, field, path])
		if not declared:
			without += 1
	_check_empty(broken, "every declared sprite exists on disk")
	print("  ·    %d species with no sprite declared (art still to produce)" % without)
