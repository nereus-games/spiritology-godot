# Data model

Everything under `data/` is hand-maintained game-design data, and it is the **source of
truth**. There is no generator: the `.tres` files are edited directly, and
`scripts/dev/data_integrity_check.gd` is what keeps them honest.

Design lives in Notion. When the design changes there, the data here is updated by hand
against it — this document records how each Notion field becomes a field in a `.tres`, so
that translation does not have to be re-derived every time.

Run after **any** edit under `data/` or `translations/`:

```bash
./tools/run_checks.sh data
```

---

## What lives where

| Path | Resource | Count |
|---|---|---|
| `data/species/<slug>.tres` | `SpeciesData` | 36 |
| `data/abilities/<slug>.tres` | `AbilityData` **and** `TalentData` | 111 + 10 |
| `data/objects/<slug>.tres` | `ObjectData` | 6 |
| `data/dialogues/<slug>.tres` | `DialogueData` | 3 |
| `data/dungeons/<slug>.tres` | `DungeonConfig` | 7, all for test scenarios; three of them (`dev_world_*`) make up the world map |
| `data/scenarios/<slug>.tres` | `ScenarioData` | 21 (the dev test scenarios) |

Abilities and talents deliberately share one directory: in Notion they are one database,
distinguished by a `Type` column. `GameData` routes them into separate registries by
resource type at load time.

## Slugs

The slug is the filename **and** the `id` field, and the two must match — several code
paths resolve data by string interpolation (`data/species/%s.tres`,
`assets/sprites/spirimonsters/%s.png`), so a divergence breaks them silently.

Rules: lowercase **ASCII**; every run of other characters becomes a single `_`; no leading
or trailing `_`.

Accents are folded in the slug but **kept in the name**: the species called *mastél* has id
`mastel`, file `data/species/mastel.tres`, key `SPECIES_MASTEL_NAME`, and the accented form
lives where it belongs — as the `.po` value that players actually see. The slug is an
identifier; the name is text. Docstrings that name a species keep the accent for the same
reason.

A Notion name wrapped in square brackets (`[Anomaly]`) marks a **provisional name**. Strip
the brackets for the display name; the slug never carries them.

## Translation keys

Display text never lives in a `.tres`. Each resource derives its keys from its id through
`GameEnums.key_token()` ([resources/game_enums.gd](../resources/game_enums.gd)), which
uppercases and folds accents to ASCII — `mastél` → `SPECIES_MASTEL_NAME`.

| Resource | Keys |
|---|---|
| `SpeciesData` | `SPECIES_<ID>_NAME` |
| `AbilityData` | `ABILITY_<ID>_NAME`, `ABILITY_<ID>_DESC` |
| `TalentData` | `TALENT_<ID>_NAME`, `TALENT_<ID>_DESC` |
| `ObjectData` | `OBJECT_<ID>_NAME`, `OBJECT_<ID>_DESC` |
| `DialogueData` | `DIALOGUE_<ID>_LINE`, then by format: `_INEFFECTIVE` (request), `_EFFECTIVE` and `_INEFFECTIVE` (trial, small talk), `_ANSWER_<n>` and `_REACTION_<n>` from 1 (confidence, multiple choice) |
| `DungeonConfig` | `DUNGEON_<ID>_NAME` |
| `ScenarioData` | `SCENARIO_<ID>_TITLE`, `SCENARIO_<ID>_DESC` |

Every key must exist in **both** `translations/en.po` and `translations/fr.po`. Species
names are common nouns and are not translated: both files carry the same accented value.

`_NAME` is mandatory. `_DESC` is written only where Notion actually provides a description
— today 6 abilities and 6 objects. The integrity check enforces `_NAME` and en/fr parity,
and reports missing descriptions as a count rather than a failure, so that content still
to be written never masks a real regression.

`ScenarioData` is the one resource whose text is **entirely** in the `.po` files: a
`data/scenarios/*.tres` carries an `id` and a rank in the list, nothing else. Both its keys
are therefore mandatory, and the integrity check treats them like any other data key —
`SCENARIO_` is in `DATA_PREFIXES`, so a key with no scenario behind it is an orphan and a
scenario with no key is a failure.

---

## Notion → enum vocabularies

These mappings are the part worth keeping: they were derived from the Notion pages and are
not recoverable from the data alone. Matching is case-insensitive; anything unrecognised
falls back to the last row.

**`Type` → `GameEnums.AbilityType`** — `talent` → `TALENT`, `exploration` → `EXPLORATION`,
anything else → `ENCOUNTER` (the common case, so most `.tres` omit the field entirely).

**`Energy` → `GameEnums.Energy`** — `heat`, `fluid`, `crystal`, `arcane`, `toxic`,
`random`, `variable`; empty → `NONE`.

**`Cost` → `GameEnums.Cost`** — `mini`, `normal`, `medium`, `a lot`; empty → `NONE`.

**`Origin` → `GameEnums.Spiricosm`** — `fiery` → `FIERY`, `wonderful` → `WONDERFUL`,
anything else → `GLOOM`. Displayed as Terne / Ardent / Merveilleux in French.

**`Damage` → `base_damage`** — Notion writes a tier and a number, `small (7)`. Only the
number is stored; **the first integer in parentheses**. No number → `-1`, meaning "no
direct damage" (a pure-effect ability). The tier words map to
`BalanceData.damage`: `mini` 5, `small` 7, `normal` 10, `big` 15 — the doc's figures,
see below.

**`Talker (def. chance of init.)` → `talker_chance`** — a Notion percentage normalised to
`[0.0, 1.0]`: `30%` → `0.30`. Empty → `0.0`, meaning a species that does not open dialogue
(the aggressive ones).

**`Can join …` → `can_join`** — a Notion relation. Non-empty → `true`. Only the boolean is
kept; which special-encounter groups the species can join stays in Notion.

## Species fields sourced from the ability database

Three fields do **not** come from the species page — they are the reverse side of a
relation declared on the ability rows, and must be kept consistent by hand:

- `talent` — the ability row of `Type=Talent` whose origin is this species. The relation is
  1:1 both ways, and the integrity check enforces it: every `TalentData.owner_species`
  points at a species whose `talent` points back.
- `origin_abilities` — every ability row whose `Origin Species` is this species.
- `also_used_abilities` — from the species page's own `also uses` links.

`encyclopaedia_abilities` comes from the species page's *Abilities unlock* block, in
unlock order: `1st:` at 15 fragments, `2nd:` at 30. `forlorn_ability` is that block's
`Extreme:` entry. The ability database's `Unlock` column (`1st`, `2nd`, `Forlorn`) says the same
from the other side, and settles it where a species page repeats one ability in the three places
(gaiaz, matzal: Forlorn only). The data also lists these abilities among `origin_abilities`; in play they are
the species' *gated* ones, which a player character only has once the encyclopaedia has revealed
them (see architecture.md), while a rival has them from the start.

`default_listening` / `default_drive` are the species' *Default Mood*, and `shunned_by` its *Shunned
by* (the one species that flees its appearance; as the doc stands, each species flees exactly one
other). *Default Mood* is an adjective in Notion; each axis takes the middle value of that adjective's
range, so -3, 0 or +3 (shy is +3 / -3, hostile -3 / +3), and a 0 is left out of the `.tres`.
`moods_check` holds the adjective of all 36.

`need` and `need_objects` are what the species needs from a dialogue: the empathy it responds to best
(*Need (empathy)*) and the objects it may ask for (*Need (objects)*). Every species has the first;
thirteen need no object. The "[unnamed]" object below is also needed by basipik, fopin and ravbak,
and left out for the same reason; it is the only one ravbak needs.

`loot` is the `Potential Loot` relation, slugified — the same slugs as `data/objects/`. Notion also
gives basipik, gaiaz and kalilk an object still called "[unnamed]" (it reveals one pair of matching
edges in the encyclopaedia): it has no slug and no resource until it has a name.

`sprite_idle` follows a naming convention rather than a Notion field:
`res://assets/sprites/spirimonsters/<slug>.png`, set only when the file exists. 29 of the
36 species have no sprite yet; leaving the field empty is correct, and the integrity check
only verifies that a **declared** path resolves.

## Dungeons and their rival groups

A `DungeonConfig` says how rival groups appear, and every figure is per dungeon:

| Field | Rule |
|---|---|
| `spawn_points` | S — the tiles a group may appear on |
| `initial_spawns` | P — groups on first entry |
| `spawns_per_wave` / `spawn_interval_turns` | N groups every T turns; T = 0, no waves |
| `random_composition_chance` | X, from 0.5 to 1 — a group drawn at random, else a special one (so presets are 0 to 50 % of spawns) |
| `possible_species` | the varieties a random group is drawn from |
| `common_species` / `rare_species` | subsets of `possible_species`; the others are normal. Weighted 3 : 2 : 1 by default |
| `dark` | the dungeon is dark: sight of one tile, rivals heard not seen (see `dungeon_sight.gd`); any dungeon is dark above PSY 40 |
| `rival_limit` | the most groups on the map at once; 0, no limit |
| `group_size_*`, `member_max_den_*`, `member_max_eth_*` | the random draw's bounds |
| `special_compositions` | `RivalGroupData`, picked when not drawn at random |
| `fixed_groups` | `RivalGroupData` with a `tile`: tutorials, bosses, once on entry |
| `activity` / `reaction` | what generated groups do before and after noticing the duo: wandering and pursuit by default |
| `talker_chance_bonus` | added to every rival's Talker chance, in points: 0.10 for Citérraine, -0.10 for the library, once those dungeons exist; a species at 0 stays at 0 |
| `mood_listening` / `mood_drive` | the dungeon's mood, added to every rival's starting mood (a tense dungeon: listening -1) |
| `coal_vetch_arrivals` | `CoalVetchArrival` — a `tile` and a `turn` of the visit: an agent arrives there then, and hunts the player. Empty, the Coal Vetch never comes |
| `has_corruptible_agent` / `corruptible_agent_tile` | one agent who, for a price in objects that rises each time, delays every agent still to arrive |
| `on_world_map` / `open_from_start` / `bonus` | listed on the world map; enterable from a new game; hidden there until unlocked |
| `unlocks` | what leaving by the main exit unlocks: every exit of the layout but the entrance and the side exits |
| `side_exits` | `DungeonSideExit` — a `tile` and its own `unlocks`: the doc's secondary exits, towards bonus dungeons |
| `decor_spots` | where a new examinable decor may stand on a later visit, in place of one that was examined; from the map's free tiles when empty |

A `RivalGroupData` lists `RivalMemberData` — a species, a maximum DEN and ETH, and `aggressive` for a
rival locked on hostile — as sub-resources of the dungeon file. With `sets_behaviour`, it has its
own `activity` and `reaction` instead of the dungeon's, a `patrol` (tiles to walk between, looping or
back and forth: a series of paths is a longer list) and an `area_radius`. It can impose its members'
starting mood (`imposes_mood`, `mood_listening`, `mood_drive`). The integrity check refuses rules that cannot spawn;
geometry_check, spawn tiles that are not floor.

A dungeon that also has map files (`data/dungeons/<id>/`) leaves to them whatever its config
leaves empty: the loader fills `spawn_points` from the map's `rival_spawn` points,
`coal_vetch_arrivals` from its `special_spawn faction=coal_vetch` points (their turns are
`rules.cfg`'s `[coal_vetch] arrival_turns`, in the points' reading order), `decor_spots` from the
free tiles the entry draws on, and sets `initial_spawns` from `[spawn_at_entry] rivals` when it is
written. The frozen lake's config (`norgzevod_frozen_lake.tres`) holds only species and limits, all
of them placeholders said so in its comments.

The session keeps the story's **key items** (`GameSession.key_items`, the encyclopaedia so far)
and the **dungeon events** that have happened (`fired_events`). A new game starts with neither; a
save from before key items loads as holding the encyclopaedia, so a game under way plays on as it
did. Each dungeon's saved state also counts its visits (`visits`, read by
`GameSession.dungeon_visits`).

## Objects

Objects are not a Notion database — they are a bullet list inside the *Game Design* page,
which is why their effects are mapped **by slug** rather than inferred from prose:

| Slug | `GameEnums.ObjectEffect` | Notes |
|---|---|---|
| `notice` | `NONE` | explicitly "no effect"; exists to be given away |
| `rune_stone` | `HEAL_DEN` | |
| `smoke_bomb` | `FLEE_ENCOUNTER` | |
| `spade` | `DIG` | |
| `tea_drop` | `CURE_POISON` | |
| `torment_veil` | `AVOID_PURSUIT` | `duration_moves = 15`, the one duration Notion states |
| `fopin_costume`, `malcouli_costume`, `niyat_costume`, `ravbak_costume` | `DISGUISE` | `species_id` = whose costume; `duration_moves = 15`, the doc's |

There is one costume per species ("its name indicates which spirimonster"), and the doc names
three: the fopin one, given as an example, and the malcouli and niyat ones, which gooey marks and
posters may hold (`decor_costume_chance`). Ravbak is there to try it with a variety that has a sprite.
Another is a file and two texts. The species that flees it is `shunned_by` on the species it looks
like: the Objects screen adds it to the description.

---

## Placeholders

These numbers are **not** design decisions taken here — Notion states them as `X %` and
`Y DEN`, literally highlighted placeholders. They can only be settled by playing.

They all live in one place — **`data/balance.tres`** — precisely because they are meant to
be tuned by playing rather than argued about in code. Editing it needs no programming, and
`data_integrity_check` only refuses values that would break the game silently (a negative
cost would *give* ETH back), never a particular balance.

| Field | Value | What Notion says |
|---|---|---|
| `base_den` / `base_eth` | 100 / 50 | no per-species stats yet |
| `cost_mini` … `cost_a_lot` | 3 / 6 / 10 / 15 | only MINI/NORMAL/MEDIUM/A_LOT, no numbers |
| `damage_mini` … `damage_big` | 5 / 7 / 10 / 15 | the doc's figures, written beside each tier name |
| `modifier_per_condition` | +36 % | the one figure the doc does give |
| `meditate_eth` / `meditate_damage_bonus` | 12 / +36 % | "recovers X ETH; damage +Y %" |
| `ethos_talk_bonus` / `business_card_talk_bonus` | +5 % / +25 % | the doc's: points added to a rival's chance of Talking. The second is "to be tested" there |
| `serene_waves_trap_range` | 4 | Serene Waves: Meditating "reveals traps at X tiles or less"; read as steps, on the same floor |
| `object_heal_den` | 20 | "gives Y DEN to a target", Y = 20 (decided, from a simulation) |
| `flee_distance_min` / `_max` | 3 / 5 | the doc's figures: "teleporting 3–5 tiles away" |
| `psy_flee_distance_min` / `_max` | 2 / 3 | the doc's "2 to 3 tiles", read as walkable steps; above PSY rung 1 |
| `flee_withdraw_chance` / `_turns` | 50 % / 8 | at or under PSY rung 1, a group fled from "goes away" with this chance, for this many turns (the doc's X, simulated) |
| `psy_talker_malus` | 0.1 | "rival's Talker chance is 10% less" above rung 1: a relative cut, for every rival |
| `affliction_poison_round_interval` | 1 | nothing — poison is counted in map turns; one tick every this many encounter rounds |
| `rival_rest_turns` | 3 | nothing — a group's pause after an encounter is our own |
| `spawn_weight_common` / `_normal` | 3 / 2 | a rare species weighs 1; the multipliers are the doc's, to be tested |
| `wave_psy_threshold` / `_extra_groups` | 30 / +1 | the threshold is the doc's ("more Rival Spawning" above PSY 30); the extra groups are not given |
| `forlorn_bonus_*` | +1 % / +1 % / +3 % / +3 % | the doc's modifiers to the Forlorn chance: main character, teammate of the rival's Spiricosm; its page complete; every other page complete |
| `decor_psy_threshold` / `decor_spawn_chance` | 20 / 45 % | the figures the doc gives |
| `decor_spawn_groups_max` / `decor_spawn_radius` | 2 / 4 | "one or more groups nearby" |
| `decor_costume_chance` | 5 % | the figure the doc gives: a malcouli costume in gooey marks, a niyat one in posters |
| `camouflage_unknown_chance` / `_litter_chance` | 15 % / 35 % | "X % chances (Y %" next to or on litter) of a group Static Camouflage shows including unknown species |
| `coal_vetch_examine_threshold` / `coal_vetch_chance` | 2 / 5 % | the doc's X: one roll at the 2nd Examine of a rival, one at the duo's first Use Ability |
| `coal_vetch_steal_appear_chance` / `_fail_chance` | 25 % / 50 % | Steal "has a risk" of an agent appearing; with one there, "50 % chance of failing" |
| `coal_vetch_talk_factor` | 0.5 | an agent "talks 50 % less" than the others: a factor on its Talker chance |
| `coal_vetch_agent_species` | 11 varieties | those linked to The Coal Vetch in the doc's *Special Encounters*, one drawn for each agent; empty: one of the varieties present |
| `coal_vetch_delay_turns` | 20 | nothing: how long a bribe holds the agents still to arrive |
| `coal_vetch_bribe_base` / `_step` | 1 / 1 | nothing: the price in objects, and what each bribe adds to the next |
| `coal_vetch_catch_den` | 20 | nothing: the DEN an agent takes from each of the duo when it reaches them |
| `mood_*` | see the file | rivals' moods: the axes, what shifts a starting mood, each event of an encounter (`mood_events`), the Talk factors. The doc's figures, all "to be tested" there |
| `mood_offence_weight` / `mood_retreat_weight` / `rival_flee_score` | 2 / 2 / 0.6 | nothing: "hostile favours offensive Abilities, fearful favours Meditate or running away" has no figure |
| `dialogue_refusal_drive` | -3 | the doc's, "to be tested": a fearful rival refuses from there down |
| `dialogue_gift_chance` | 20 % | "the occasional object" after an effective dialogue |
| `dialogue_pacify_group_chance` | 0 | "X % chance" for the others of the species: off until X has a figure |
| `dialogue_belittling_psy` | 1 | the doc's PSY +1 |
| `dialogue_second_chances` / `dialogue_trial_ease` / `dialogue_small_talk_listening` | 1 / 0.1 / 0 | "the more open, the easier", and small talk "resolved on the rival's mood": no figure |
| `rival_approach_distance` / `rival_approach_rounds` | 2 / 2 | the doc's, "to be tested" there |
| `rival_flight_distance` / `rival_shadow_distance` / `rival_area_radius` / `rival_wake_distance` / `mechanism_noise_radius` | 5 / 3 / 3 / 2 / 6 | nothing: the doc gives no distance |
| `coal_vetch_agent_locked` | false | open: the doc says both that an agent's mood is locked on hostile and that it talks half as much as others |
| `hud_opacity` / `hud_opacity_moving` | 30 % / 5 % | the doc's figures for the exploration HUD, at rest and while moving |
| `psy_destroy_bonus` | +20 % | "20 % more risk of losing damaged fragments" above PSY 20 |
| `puzzle_destroy_chance` | 25 % | "X % risk of being destroyed", for an already damaged fragment |
| `puzzle_stain_rate` / `puzzle_stain_max` | 0.02 per s / 0.85 | "slowly spreads to almost the whole fragment"; a comment asks for a surface per minute |

`ObjectData.magnitude` stays `0`, meaning "not stated by Notion"; consumers fall back to
the balance value above.

## Dialogues

One `.tres` per page of Notion's *Encounter Dialogues*. `format` is its format, `species` the varieties
that say it (empty: nobody does yet), `objects` what a request asks for, `attacks` its "(then
attacks)". For a confidence or a multiple choice, `answers` gives the tone of each answer in the order
of its keys (pleasing, neutral, provocative; the player sees them shuffled and unlabelled),
`about_teammate` keeps it for a duo and `belittling_answer` is the rank, from 0, of the answer that
costs PSY. `special_encounter` keeps a dialogue out of ordinary encounters. `provocative` marks a
dialogue, of any format, whose tone is a provocation: a rival says it to a character whose look it
shuns, and only then (none is written yet). A page with a text missing is not carried over: the
integrity check wants every key its format needs.

## Updating after a change in Notion

1. Compare the Notion pages with what `data/` holds — the vocabularies above are the whole
   translation layer.
2. Edit the `.tres` files, and add or remove the matching `.po` keys **in both languages**.
3. A new ability also needs an effect script in
   `scripts/encounter/effects/abilities/<slug>.gd` extending `AbilityScript`. Without one,
   `EffectCatalog` falls back to generic per-tag effects, which is a scaffold, not the
   real mechanic.

   A script whose first line is `# @unimplemented` is a placeholder: its docstring carries
   the mechanic copied from Notion, but `execute()` still defers to those generic effects.
   Implementing it means writing the real `execute()` and deleting that first line. 8 of
   the 111 abilities are in this state.
4. Run `./tools/run_checks.sh` — the integrity check catches dead references, out-of-range
   enums, missing or orphaned translation keys; the encounter check executes every ability.
