## The encounter's balance figures, gathered in one place.
##
## None of these is a decision taken in code. The design doc writes them as "X %" and
## "Y DEN" — literally highlighted as outstanding — and they can only be settled by
## PLAYING. Scattered across four files they had to be hunted down to be tuned; here one
## data file carries them, and adjusting them needs no code at all.
##
## Single instance: `data/balance.tres`, reached through [method current].
class_name BalanceData
extends Resource

## Starting DEN and ETH, the same for everyone.
## TODO: per-species stats once the doc provides them.
@export var base_den: int = 100
@export var base_eth: int = 50

## ETH per cost tier. The doc only names the tiers; these figures are a calibration —
## with base_eth = 50, an encounter affords about eight NORMAL abilities or three A_LOT.
@export var cost_mini: int = 3
@export var cost_normal: int = 6
@export var cost_medium: int = 10
@export var cost_a_lot: int = 15

## Damage per tier, used when an ability states a tier but no number.
@export var damage_mini: int = 5
@export var damage_small: int = 7
@export var damage_normal: int = 10
@export var damage_big: int = 15

## Damage added per CONDITION met — weakness touched, shared Spiricosm, completed
## encyclopaedia page, same species. Conditions add up before being applied. The one
## figure the doc actually gives.
@export var modifier_per_condition: float = 0.36

## Meditate: "recovers X ETH; damage +Y % until next turn". Neither X nor Y is given;
## the bonus reuses the step the game already applies per condition.
@export var meditate_eth: int = 12
@export var meditate_damage_bonus: float = 0.36

## Rune stone: "gives Y DEN to a target", Y = 20 (decided 2026-12-11). Used whenever
## [member ObjectData.magnitude] is 0. Simulated (4 stones, a stone between encounters on whoever
## misses at least Y): an early encounter won costs the duo about 62 DEN, 31 a character, so a
## stone of 20 gives back two thirds of it; 25 was judged too much (80 %).
@export var object_heal_den: int = 20

## What one point of "info bonus" is worth on an Examine: its IFP are multiplied by
## `1 + points * examine_bonus_step`. The doc writes the bonuses as "more info" without a figure
## (Halo Effect, Priming, Catatonia), so the step is a placeholder; the one figure it does give,
## Reconnaissance Glide's 10 %, is the value used here.
@export var examine_bonus_step: float = 0.10

## Examine: "rival may react with Talk or Challenge". The chance the examined rival reacts to a
## player character's Examine, on its next turn and in place of its usual choice (never at
## once: no double turn, 2026-12-11). The doc gives no figure: a placeholder. Talk or Challenge
## is then decided by the rival's own chance of opening a dialogue (`rival_tactics.gd`).
@export_range(0.0, 1.0) var examine_reaction_chance: float = 0.25

## Rivals choosing an action "more often": a probability added to the chance of Talking, Meditating
## or using an object on a turn. The step is Misty Secret's "25 % more likely" (to be tested);
## Radiant Secret, Hyping Up and Giving the Floor have no figure in the doc and borrow it. Two have
## their own: One's Ethos, "+5 %", and Business Card, 25 % (to be tested).
@export var action_weight_bonus: float = 0.25
@export var business_card_talk_bonus: float = 0.25
@export var ethos_talk_bonus: float = 0.05

## Rivals carrying objects: the chance that a spawned rival carries each object its variety may
## drop (`loot` in its data). The doc lists "Potential Loot" per variety and no odds, so this is a
## placeholder, rolled once per potential object when the rival is spawned.
@export_range(0.0, 1.0) var rival_object_chance: float = 0.5
## RIVAL DECISIONS. How a rival chooses its action (`scripts/encounter/agents/rival_tactics.gd`).
## Only the existence of a default Talk chance, raised by the variety's Talker chance, comes from
## the design doc; every figure below is a placeholder, and the scoring itself is invented.
##
## Default chance a rival opens a dialogue on its turn, and the share of its variety's Talker
## chance added to it.
@export var rival_talk_chance_base: float = 0.05
@export var rival_talker_weight: float = 0.5
## How often a rival plays an ability, by the doc's words ("Rivals"): ordinary rivals "commonly
## use their 2 native Abilities, sometimes use one they learned from a different species, and
## rarely use the special one from their Forlorn variant"; a Forlorn rival commonly uses its 3
## natives, the Forlorn one included. Each ability's draw weight (its score raised to
## [member rival_choice_sharpness]) is multiplied by its word's figure, so the figures are the
## ratios themselves: commonly 10 times sometimes and 50 times rarely (2026-12-08, to be tested).
@export var rival_weight_commonly: float = 1.0
@export var rival_weight_sometimes: float = 0.1
@export var rival_weight_rarely: float = 0.02
## The ability played on the rival's previous turn scores this share less.
@export var rival_repeat_malus: float = 0.5
## How much a missing share of DEN or ETH makes healing, recovering or Meditating worth.
@export var rival_support_need: float = 2.0
## Score of an ability that hinders or protects (weakness, actions, ETH loss, turn order...).
@export var rival_utility_score: float = 0.6
## Score of a hit that would dissolve its target: this much more, relatively.
@export var rival_finish_bonus: float = 1.0
## Meditate's score with a full ETH.
@export var rival_meditate_base: float = 0.2
## Scores are raised to this power before the draw: 1 keeps their ratios, higher favours the
## best option.
@export var rival_choice_sharpness: float = 2.0

## Running away from an encounter: "teleporting 3 to 5 tiles away", counted in steps actually
## walkable from where the encounter took place. Figures the doc gives.
@export var flee_distance_min: int = 3
@export var flee_distance_max: int = 5

## Running away above the first PSY rung ([method GameSession.psy_above]): "fleeing no longer
## makes the rival go away" and the duo lands only this many walkable steps off, facing the
## rival. The doc says "2 to 3 tiles"; PLACEHOLDERS for the walkable-step reading, like the
## figures above.
@export var psy_flee_distance_min: int = 2
@export var psy_flee_distance_max: int = 3

## Running away at or under the first PSY rung: the group fled from gives the duo up with this
## chance, and walks away from it for this many map turns instead of resting (design doc,
## "Rivals", 2026-12-08). The chance is the doc's; the turns were simulated on the frozen lake
## (2026-12-11, about 250 flights each): the share of flights after which the group fled from
## is back next to a duo standing still within 10 turns. Above PSY rung 1 (rest only) 49 %;
## under it, with no withdrawal 52 % (the gap the designers found too small); with the 50 %
## withdrawal, 38 % at 3 or 5 turns and 28 % at 8. A group that withdraws 8 turns comes back
## within 10 turns in 7 % of flights, against 28 % for one that rests 8 turns in place: walking
## away is what counts, not the pause alone.
@export var flee_withdraw_chance: float = 0.5
@export var flee_withdraw_turns: int = 8

## Above the first PSY rung, "rival's Talker chance is 10% less": the share taken off every
## rival's Talker chance, as a fraction, in everything it drives (a rival opening a Talk, and
## the proxy for whether a Talk works). Relative, not 10 points; see
## [method EncounterManager.talker_chance].
@export var psy_talker_malus: float = 0.1

## Poison carried into an encounter takes its DEN every this many rounds, after the round's last
## turn, and one such tick uses up one turn of the poison. The doc counts poison in map turns and
## says nothing of encounters: one tick a round is the placeholder.
@export var affliction_poison_round_interval: int = 1

## Turns a group still on the map stays put after an encounter, so that it does not open the
## next one straight away. The doc says nothing about it: a placeholder, see
## [method RivalBehavior.rest].
@export var rival_rest_turns: int = 3

## Rival spawning, where the doc leaves the figure open. A species is drawn with a weight by
## its rarity in the dungeon: rare 1, normal [member spawn_weight_normal], common
## [member spawn_weight_common]. The doc has 3 and 2 for common and normal, to be tested.
@export var spawn_weight_common: int = 3
@export var spawn_weight_normal: int = 2

## Spawn waves "should grow wider first" at a high PSY: above [member wave_psy_threshold], each
## wave brings [member wave_psy_extra_groups] more groups. The threshold is the doc's (PSY above
## 30, "more Rival Spawning"); how many more groups is not given yet.
@export var wave_psy_threshold: int = 30
@export var wave_psy_extra_groups: int = 1

## Examining decor, or digging, above [member decor_psy_threshold] PSY has a
## [member decor_spawn_chance] chance (the doc: PSY 20, 45 %) of bringing 1 to
## [member decor_spawn_groups_max] groups within [member decor_spawn_radius] tiles. The doc says
## "one or more" and "nearby": the last two figures are placeholders.
@export var decor_psy_threshold: int = 20
@export_range(0.0, 1.0) var decor_spawn_chance: float = 0.45
@export var decor_spawn_groups_max: int = 2
@export var decor_spawn_radius: int = 4
## How likely gooey marks hold a malcouli costume, and posters a niyat one: the doc's 5 %.
@export_range(0.0, 1.0) var decor_costume_chance: float = 0.05

## The doc's PSY ladder, "numbers need testing": a consequence applies once the score is
## strictly above its rung. [method psy_above] reads them, so that no effect hardcodes a
## threshold.
@export var psy_rung_1: int = 10
@export var psy_rung_2: int = 20
@export var psy_rung_3: int = 30
@export var psy_rung_4: int = 40

## Above rung 4 the teammate refuses an action: always the first of the first encounter of a
## dungeon visit, then this chance each time it is asked to act. The doc says "1 in 5".
@export_range(0.0, 1.0) var psy_teammate_refusal_chance: float = 0.2

## "In the Dark": how far the player sees (1 tile), how far a rival is still heard, and for how
## many moves Meditate shows the rivals (2). The first and last are the doc's; the hearing range
## is a placeholder.
@export var dark_sight_range: int = 1
@export var dark_hearing_range: int = 4
@export var dark_reveal_moves: int = 2

## Tiresome Listing: "damage for every X Ability recorded in the encyclopaedia". The doc gives no X.
## A complete page reveals 2 abilities and so does the duo's start, which makes 2 one hit per
## complete page, and one at the start.
@export_range(1, 100) var listing_abilities_per_hit: int = 2

## Serene Waves: Meditating in a dungeon "reveals traps at X tiles or less". PLACEHOLDER: the doc
## gives no X.
@export var serene_waves_trap_range: int = 4

## Hardening: "info penalty on Talk". The doc gives no figure; the penalty reuses the step the
## game already applies per condition, so the Talks of the user's team yield
## (1 - hardening_talk_penalty) of the IFP it would. Between 0 (no penalty) and 1 (nothing).
@export_range(0.0, 1.0) var hardening_talk_penalty: float = 0.36

## The quick-time event behind Slick Merchant's Run Away ("QTE" in the doc, which describes
## nothing of it): a marker sweeps back and forth along a bar and the player presses Accept while it
## is inside a zone. All four figures are placeholders; see `qte.gd`.
## Seconds for the marker to go from one end of the bar to the other and back.
@export_range(0.1, 10.0) var qte_period: float = 1.2
## Where the zone is centred along the bar, 0 (start) to 1 (end).
@export_range(0.0, 1.0) var qte_zone_center: float = 0.5
## The zone's width as a fraction of the bar.
@export_range(0.01, 1.0) var qte_zone_width: float = 0.3
## Seconds before the attempt is given up, which fails it.
@export_range(0.1, 30.0) var qte_time_limit: float = 3.0

## Page assembly ("Page Assembly / Fragment Manipulation"). The doc writes the chance of
## destroying an already damaged fragment as "X %", and says the stain spreads "slowly",
## with a comment asking for a surface per minute: all three are placeholders for play-testing.
## Chance, in 0..1, that a fragment which was ALREADY damaged is destroyed by another incorrect
## assembly.
@export_range(0.0, 1.0) var puzzle_destroy_chance: float = 0.25
## Stain growth per second of handling, as a fraction of the fragment's area (0.02 reaches the
## cap after about 40 s of manipulation).
@export_range(0.0, 1.0) var puzzle_stain_rate: float = 0.02
## The stain stops at this fraction of the fragment: "almost the whole fragment, until only the
## edges are visible". Strictly below 1, or the edges would vanish too.
@export_range(0.0, 0.99) var puzzle_stain_max: float = 0.85

## PSY above the second rung: "more risk of losing damaged fragments". Added to
## [member puzzle_destroy_chance] (the sum is capped at 1). The doc's 20 %, to be tested.
@export_range(0.0, 1.0) var psy_destroy_bonus: float = 0.2
## PSY above the third rung: every time fragments are produced, this many wrong (parasitic)
## fragments come on top of the usual one per true fragment. The doc says "one more".
@export var psy_extra_parasites: int = 1
## PSY above the second rung: "weird random but temporary oddities" (the icons of the encyclopaedia
## or of the encounter's Ability list change: see `psy_oddity_icons.gd`). When an encounter
## ends, an oddity begins with this chance, picked among [member psy_oddity_ids], and lasts
## [member psy_oddity_encounters] further encounters. Chance and length are PLACEHOLDERS ("TBD").
## None begins before the story event [member psy_oddity_after_event] has happened
## ([member GameSession.fired_events]): the doc's "only after [event #3]", the dungeon of doubles
## in *Story + Characters / Dissociative Disorders*. Not built yet, so no oddity happens yet.
@export_range(0.0, 1.0) var psy_oddity_chance: float = 0.3
@export var psy_oddity_encounters: int = 3
@export
var psy_oddity_ids: PackedStringArray = PackedStringArray(["encyclopaedia_icons", "ability_icons"])
@export var psy_oddity_after_event: StringName = &"event_3"
## The Coal Vetch in an encounter (design doc, "Rivals"): "if players use Examine twice on the same
## rival or Use Ability (even just once), there is a X % chance that an agent [...] appears".
## The [member coal_vetch_examine_threshold]th Examine of one rival, and the player side's first
## Use Ability of the encounter, each roll [member coal_vetch_chance] once (a PLACEHOLDER: the
## doc's X), until an agent comes. Steal rolls [member coal_vetch_steal_appear_chance] (granop's
## talent: "a risk of a member appearing") and, with an agent there, fails with
## [member coal_vetch_steal_fail_chance] (the talent's "50 %").
##
## The agent is a rival individual of the encounter (2026-12-08), which talks
## [member coal_vetch_talk_factor] as much as the others: its Talker chance is cut by that share.
## Otherwise an ordinary rival (2026-12-11) of one of [member coal_vetch_agent_species], "a limited
## set of rival species that can work for the Coal Vetch" listed in the doc's Special
## Encounters; were it empty, of one of the varieties present in the encounter.
##
## 20 % was judged too high (2026-12-11): an agent is one more rival. Simulated on the lake's
## varieties (3000 encounters, 1 to 3 rivals of 50 DEN), the share of encounters with an agent
## is about the chance itself, and the duo wins 72 % of encounters without one, 32 to 39 % with
## one, with 100 then about 40 of its 200 DEN left. At 5 %, about 1 encounter in 18.
@export var coal_vetch_examine_threshold: int = 2
@export_range(0.0, 1.0) var coal_vetch_chance: float = 0.05
@export_range(0.0, 1.0) var coal_vetch_steal_appear_chance: float = 0.25
@export_range(0.0, 1.0) var coal_vetch_steal_fail_chance: float = 0.5
@export_range(0.0, 1.0) var coal_vetch_talk_factor: float = 0.5
@export var coal_vetch_agent_species: Array[StringName] = []

## The Coal Vetch in a dungeon. A corruptible agent delays every agent still to arrive by
## [member coal_vetch_delay_turns] turns; the price is a number of objects, [member
## coal_vetch_bribe_base] the first time and [member coal_vetch_bribe_step] more each time after.
## An agent that reaches the player takes [member coal_vetch_catch_den] DEN from each member of the
## duo, never below 1, and leaves.
@export var coal_vetch_delay_turns: int = 20
@export var coal_vetch_bribe_base: int = 1
@export var coal_vetch_bribe_step: int = 1
@export var coal_vetch_catch_den: int = 20

@export_group("Moods")

## Rivals' moods (design doc, "Moods + Behaviours"; `scripts/moods/mood.gd`). Every figure of this
## group is the doc's, marked there as still to be tested, unless said otherwise.
##
## Each axis goes from -max to +max; from [member mood_range_from] on either side it leaves its
## neutral range.
@export var mood_axis_max: int = 4
@export var mood_range_from: int = 2
## What a starting mood is shifted by: PSY above the first rung, a player character whose
## appearance the individual shuns, its own species' costume.
@export var mood_psy_listening: int = -1
@export var mood_shunned_drive: int = -3
@export var mood_costume_listening: int = 2
## By how much an open, neutral or closed mood multiplies a rival's chance of opening a dialogue.
@export var mood_talk_open: float = 2.0
@export var mood_talk_neutral: float = 1.0
@export var mood_talk_closed: float = 0.0
## What happens in an encounter, and what it does to a rival's mood: event -> (listening, drive).
## An event moves an individual's mood once per round at most.
@export var mood_events: Dictionary = {
	&"talk_need": Vector2i(3, 0),
	&"talk_effective": Vector2i(1, 0),
	&"talk_ineffective": Vector2i(-1, 0),
	&"provoked": Vector2i(-3, 2),
	&"object_given": Vector2i(1, 0),
	&"meditates": Vector2i(1, 0),
	&"same_origin_meditates": Vector2i(1, 0),
	&"sympathetic_ability": Vector2i(1, 0),
	&"hindered": Vector2i(-1, 0),
	&"member_suffers": Vector2i(-1, 0),
	&"examined_again": Vector2i(-1, 0),
	&"unmasked": Vector2i(-3, 0),
	&"deals_damage": Vector2i(0, 1),
	&"takes_damage": Vector2i(0, -1),
	&"outnumbers": Vector2i(0, 1),
	&"outnumbered": Vector2i(0, -1),
	&"member_lost": Vector2i(0, -1),
	&"under_half": Vector2i(0, -1),
	&"under_quarter": Vector2i(0, -1),
}
## "Hostile favours offensive Abilities, fearful favours Meditate or running away": how many times
## likelier these are drawn. The doc gives no figure: PLACEHOLDERS, and so is the score of running
## away, for a fearful rival that can.
@export var mood_offence_weight: float = 2.0
@export var mood_retreat_weight: float = 2.0
@export var rival_flee_score: float = 0.6
## Whether a Coal Vetch agent's mood is locked on hostile, in which case it never talks. The doc
## says both that it is and that agents talk half as much as others, with lines of their own; the
## question is open there, and the game keeps the second until it is settled.
@export var coal_vetch_agent_locked := false

@export_group("Dialogues")

## Dialogues with rivals (design doc, "Dialogues"; `scripts/encounter/encounter_dialogues.gd`).
##
## A fearful rival refuses once its drive is this low. The doc's, still to be tested there.
@export var dialogue_refusal_drive: int = -3
## The chance a rival gives one of the objects it carries after an effective dialogue. The doc says
## "occasionally": PLACEHOLDER.
@export var dialogue_gift_chance: float = 0.2
## "When a rival is pacified, each other individual of the same species in its group has X % chance
## of being pacified as well." X has no figure in the doc: 0, the rule is off until it has one.
@export var dialogue_pacify_group_chance: float = 0.0
## The PSY that belittling one's teammate costs.
@export var dialogue_belittling_psy: int = 1
## "The more open, the easier", without figures: PLACEHOLDERS. How many neutral answers an open
## rival lets pass before it settles on one, and by how much each point of listening slows and
## widens a trial.
@export var dialogue_second_chances: int = 1
@export var dialogue_trial_ease: float = 0.1
## Small talk is "resolved on the rival's mood": it goes well from this listening up. PLACEHOLDER.
@export var dialogue_small_talk_listening: int = 0

@export_group("Rivals on the map")

## The doc's "within 2 tiles", then "into contact if the duo stays 2 rounds" (an approach). Both
## are marked there as still to be tested.
@export var rival_approach_distance: int = 2
@export var rival_approach_rounds: int = 2
## The distances the doc leaves open: PLACEHOLDERS. How far a fleeing group keeps, how far behind a
## shadowing one follows, the area of a sedentary or guarding one, how near one may come to a
## sleeper before it wakes, and how far a mechanism is heard.
@export var rival_flight_distance: int = 5
@export var rival_shadow_distance: int = 3
@export var rival_area_radius: int = 3
@export var rival_wake_distance: int = 2
@export var mechanism_noise_radius: int = 6

@export_group("Exploration HUD")

## The doc's "HUD is translucent (30% opacity)", and "almost transparent (5% opacity)" while the
## duo moves or the camera turns. The mini-map keeps the first figure throughout. What the player is
## reading or choosing in is not concerned: see `hud_exploration.gd`.
@export_range(0.0, 1.0) var hud_opacity: float = 0.3
@export_range(0.0, 1.0) var hud_opacity_moving: float = 0.05

const PATH := "res://data/balance.tres"

static var _current: BalanceData


## The shared instance, loaded once.
##
## Static because the callers are RefCounted objects with no access to autoloads —
## [EncounterContext], [AbilityData] — and threading a balance object down to them would
## have run through the whole encounter engine.
static func current() -> BalanceData:
	if _current == null:
		_current = load(PATH)
	return _current


## ETH cost of a [enum GameEnums.Cost] tier.
## Is a PSY `score` strictly above rung `rung` (1 to 4) of the doc's ladder? Every PSY
## consequence asks this, through [method GameSession.psy_above] or, in an encounter, through
## [method EncounterManager.psy_above], rather than comparing the score itself.
func psy_above(score: int, rung: int) -> bool:
	var rungs := [psy_rung_1, psy_rung_2, psy_rung_3, psy_rung_4]
	return score > rungs[clampi(rung, 1, 4) - 1]


func cost_eth(cost: GameEnums.Cost) -> int:
	match cost:
		GameEnums.Cost.MINI:
			return cost_mini
		GameEnums.Cost.NORMAL:
			return cost_normal
		GameEnums.Cost.MEDIUM:
			return cost_medium
		GameEnums.Cost.A_LOT:
			return cost_a_lot
	return 0


## One damage tier up from `amount`: the smallest tier figure above it, or `amount` itself when
## it already reaches the top tier (mini to small to normal to big). An amount between two tiers
## goes up to the next one. Priming.
func step_up_damage(amount: int) -> int:
	for tier in [damage_mini, damage_small, damage_normal, damage_big]:
		if tier > amount:
			return tier
	return amount


## Damage for a named tier: "mini", "small", "normal", "big".
func damage(tier: StringName) -> int:
	match tier:
		&"mini":
			return damage_mini
		&"small":
			return damage_small
		&"big":
			return damage_big
	return damage_normal


## Forlorn variants. The doc: about 1 % of spawned rivals are Forlorn ([member forlorn_chance]),
## and a Forlorn rival is a stronger, richer-yielding variant; the bonuses are still marked X, Y
## or TBD there. PLACEHOLDERS: a Forlorn rival's maximum DEN and ETH are its group's, times these
## factors ([method RivalMember.make_forlorn]); the extra IFP it yields is in
## [constant GameSession.IFP_TABLE]. Under Static Camouflage a watched group holding a Forlorn
## member is [member camouflage_forlorn_weight] times as likely to be among the groups shown, the
## doc having Forlorn shapes "likelier than by default" without a figure.
@export_range(0.0, 1.0) var forlorn_chance: float = 0.01
## The doc's modifiers to [member forlorn_chance] ("Rival Spawning"), added for each that holds
## ([method RivalSpawner.forlorn_chance_for]): the main character, then the teammate, of the
## rival's Spiricosm of origin; the rival's species' main encyclopaedia page complete; every other
## species' main page complete. The doc's other rows (preferred region, costume, late game) have
## nothing to read yet.
@export_range(0.0, 1.0) var forlorn_bonus_main_origin: float = 0.01
@export_range(0.0, 1.0) var forlorn_bonus_teammate_origin: float = 0.01
@export_range(0.0, 1.0) var forlorn_bonus_page_complete: float = 0.03
@export_range(0.0, 1.0) var forlorn_bonus_all_pages_complete: float = 0.03
@export var forlorn_den_factor: float = 1.25
@export var forlorn_eth_factor: float = 1.25
@export var camouflage_forlorn_weight: int = 4
## Static Camouflage's unknown groups: the chance that each place of a watch shows a group that
## is not on the map, holding a species the encyclopaedia knows nothing of, and the same used
## next to litter. The doc writes "X %" and "Y %": PLACEHOLDERS. See `scouting.gd`.
@export_range(0.0, 1.0) var camouflage_unknown_chance: float = 0.15
@export_range(0.0, 1.0) var camouflage_unknown_litter_chance: float = 0.35
