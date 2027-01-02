# What isn't built yet

The source carries 17 `TODO` markers, in 16 files;
`git grep -nw TODO -- '*.gd' ':!scripts/dev'` lists them.
Scattered through the code they read like neglect; grouped, they are an accurate map of what
the game still needs, and most of them are not debt at all — they are one system waiting on
another.

This page groups them by what they are waiting for, **in the order they are worth doing**.
Each `TODO` stays in the source, next to the code it affects; this is the index. When one is
done, or turns out to be stale, fix this page in the same commit.

The order follows three questions, asked in turn: does the game contradict the design doc
today? does one piece of work unlock several markers at once? can it be done without waiting
on Notion?

## 1. The game contradicts the design doc — do these first

Each is explicit in the doc, has no prerequisite, and is wrong in play right now.

Nothing known at present, but the doc has not been reread in full against the game.

What remains of rival spawning waits on a system, and is listed in section 4.

## 2. What the encounter abilities still wait on

The four pieces this page used to list are built, and with them most of the abilities that
waited on them (see [architecture.md](architecture.md), *The encounter loop*): **reactions**
(an ability watches what others do or suffer for as long as its text says), an **encounter
history**, **weighted rival choices**, and **next-turn modifiers**; the one-offs — Shuffle,
Deflection, Self-Denial, Tactical Retreat — are done too. A few markers are left in the
encounter abilities, and they no longer share a missing piece of engine. The amount an Examine
yields is built too (`examine_yield.gd`, see *The encounter loop*): Halo Effect, Priming and
Catatonia raise it, as Reconnaissance Glide does, and so do the other "Examine bonus" abilities
(Absorption Guard, Steep In, Shadow Work, Bystander Effect and the generic effect). Deflection
enforces its condition through the history.

**Four abilities implement nothing** — Avoidant Gaze, Distancing, Flow State,
Self-Sabotage — and fall back on generic per-tag effects: their first line is `# @unimplemented`
(`grep -rl '@unimplemented' scripts/encounter/effects/abilities/`). None waits on the engine: the
design doc gives them no mechanic ("still to be defined", or flavour text only), so they are in
section 5. Three more abilities carried the marker in error and no longer do — Cranny Crossing,
Fog Mantel and Static Camouflage are *exploration* abilities, implemented on that side; their
encounter-side scripts are now explicit no-ops that say so.

## 3. Joining exploration and encounters

- **Static Camouflage's finish.** The watch is built (2 to 4 groups, one at a time, take one on
  or keep waiting; `scouting.gd`), Forlorn shapes are likelier in it (a group holding a Forlorn
  member weighs `camouflage_forlorn_weight` in the draw, and is shown as such), and so are the
  doc's unknown species, in groups that are not on the map, likelier next to litter (see
  *Decisions taken in code*). What is left: the doc's "rare colours", which no variety has
  (section 5); and the groups are shown as text, not as their sprites.

Trick to Reveal now reaches the dungeon through a narrow handle the encounter is given
(`EncounterManager.map_reveal`, like `object_provider`), and reveals the closest hidden chest or
trap after an effective dialogue — the rule is ours, the doc does not give one.

## 4. Systems not started

Larger pieces, each of which a handful of markers wait on. Roughly in order of how much they
unblock.

- **The scenes around the world map.** Built: leaving by an exit, the world map, the dungeon state
  between visits (see architecture.md, *Leaving, the world map, and coming back*), the title
  screen boot leads to, the pause menu over the map and over encounters, and the screens it opens:
  Objects, Settings, the team view and the dungeon map (see *Decisions taken in code*, *The menu
  screens*). Left: the personality quiz a new game should start with. Three dev dungeons and the frozen lake are on the map; a real dungeon joins it by a
  `DungeonConfig` with `on_world_map`. (`title_screen.gd`, `pause_menu.gd`) The dev scenario picker stays reachable from the title screen in a debug
  build only, like F1 to F4 (`dev_keys.gd`). Nothing in the game needs `scripts/dev/` or
  `scenes/dev/` to load (`dev_scenarios.gd` is the one door, held by `dev_boundary_check`), so an
  export can leave them out; no export preset exists yet.
- **Dialogue.** The formats, the outcomes and the screen are there (`encounter_dialogues.gd`); the
  text is not. The doc's Encounter Dialogues database holds three that can be played: *forgotten
  job* (basipik, a species picked at random there), *new quest* and *nothing to eat*, both linked to
  no species, so nobody says them. The second names no object, and would ask for what the species
  that says it needs (`need_objects`). *Lost something*, *unexplained
  suffering* and *friend or foe* are incomplete there and are not in the data. **When no written
  dialogue fits, a Talk is still settled by a proxy**, the species' `talker_chance`, which really
  describes how likely the *rival* is to open a conversation. Also waiting for the doc: the
  chance X of pacifying the rest of a group, riddles and bargaining, the text of
  a provocation (the rule is in: `DialogueData.provocative`; until one is written, a rival that shuns
  the speaker's look puts it to a trial), and a Coal Vetch agent's own lines.
- **Dungeon tooling** is built (see [dungeon-tooling.md](dungeon-tooling.md)): a text format for a
  dungeon (`data/dungeons/<slug>/floor_*.map` and `rules.cfg`), its parser, writer and validator
  (CI runs it), a loader that builds one into a playable dungeon, an importer from the designers'
  map viewer, water in the engine, preview tools (`dump`, `png`, `stats`, `walk`) and a graphical
  editor. One real dungeon is in, the Norgzévod frozen lake. What is left:
  - **The lake's underground is work in progress** (floors -2 and -1): its one known fault is
    waived in `rules.cfg` (`BRIDGE_NO_WAY_BACK`), and the waiver reports itself the day the way
    back up is drawn, so the line gets removed.
  - **The lake's `DungeonConfig`** (`data/dungeons/norgzevod_frozen_lake.tres`) is in, and the
    lake is on the world map; but every figure in it is a placeholder: the species (the doc's
    draft list for Haut Norgzévod), the limits, the trap types, and the turns of its 5 Coal Vetch
    arrivals (`rules.cfg`, `[coal_vetch] arrival_turns`). Design has to give them.
  - **Spawn rules at entry and the event area** are built (`dungeon_entry.gd`, `dungeon_events.gd`;
    see *Decisions taken in code*). What is left: Shadako is a banner line, with no character on
    the map and no dialogue. The encyclopaedia, a key item a new game starts without, stays shut
    until it is given (decided 2026-12-03): no entry for it in the action menu, the pause menu or
    the encounter's corner, and the I key does nothing. Still open: whether IFP can be earned
    before it is held (an Examine of decor in a dungeon with no such rule); today they are.
  - **Scenery** (columns, stone trees, the submarine) is read and kept but not drawn
    (`dungeon_loader.gd`).
  - **Ice** (`i`) is plain floor with `surface=ice`; if it is to change how you walk, that is not
    written anywhere.
  - **Validator rules not written**: that the edge falls drawn on the designers' maps match the
    ledges of the layout (the importer drops them), and the rules a second reading of the doc finds
    (see *Waiting on Notion*). The rules of the doc's "Mechanisms" page on lift safeguards, teleport
    gates, cracked walls and stairs, and the Coal Vetch's arrival points, are checked. A linked lift
    serving a safe area (`LIFT_LINKED_SAFE`), a locked gate's cost against its tier
    (`GATE_COST_TIER`, with an optional `cost=` on the gate), events and Coal Vetch turns are
    checked now, and the three old `TODO(dungeon checker)` comments cite
    the codes that check them.
  - **The importer is a bootstrap** (`tools/import_mapper.py`): a second run overwrites hand edits;
    it reads stair directions, gate edges, cracked-wall axes and exit lines off the floor images
    by colour, which breaks quietly if the viewer's art changes; it guesses the start tile's
    facing (north) and drops locked gates and elevators (the lake has none).
  - **The editor** was looked at in screenshots and covered by checks, not exercised by hand tool
    by tool: expect rough edges. A save loses the comments written by hand in a `.map` file (use
    `note=`); `rules.cfg` is never rewritten but for the emerge tiles, so waivers and spawn rules
    are edited by hand; a stranger's first dungeon is `New dungeon` in the Dungeons tab, untried.
  - **40 empty cells of the lake** sit beside floor with nothing below, most of them underground
    (T13 on floor 0, K11 on floor 1 and J19 on floor 2 among the others). The game makes walls of
    them, and the validator says so (`WALL_NOT_DRAWN`): design has to draw each as `#`, a wall, or
    `:`, a hole, once the floors below are finished.
- **Encyclopaedia detail.** The *model* is built (see architecture.md): pages and Forlorn pages
  with their own percentage, fragments (3 IFP: one true, one parasitic), the 99 % cap, the
  assembly API, the 15 / 30 / Forlorn-15 ability thresholds, the starting duo, and persistence.
  The amount an Examine yields follows the info bonuses (`examine_bonus_step` in
  `data/balance.tres`, a placeholder), and the Forlorn variant on the individual
  (`EncounterIndividual.is_forlorn`) earns its higher IFP. The signals reach the player on the
  exploration HUD's banner (`encyclopaedia_notices.gd`): fragments formed, an ability revealed, a
  page assembled (the main one also opens its Forlorn page); progress and page changes are not
  announced, only the screens listen to them. Nothing announces them in an encounter or on the
  assembly screen, which have their own feedback. (`encounter_manager.gd`, `encyclopaedia_model.gd`)
- **The encyclopaedia's screens.** The grid and the read-only page view are built and read the
  fragment model (see [architecture.md](architecture.md), *The encyclopaedia screens*), reachable
  from anywhere (see *Decisions taken in code*). The assembly screen is built too (*The assembly screen*), reached from a page's
  Accept. What is left: sounds for it (a hook only), art for the fragments, its controls page
  in the doc (TBD there); real icons and the pages'
  remaining sections (personality, environment, routine, the illustration carousel); the order
  of the pages, which is by identifier meanwhile; and the look of its way in from the menus.
  The selector's starting species is remembered by `encyclopaedia_recent.gd`, not
  saved with the session.
- **Forlorn rivals at spawn** are built: each member of a composed group (drawn, or from a
  preset composition; not a hand-placed fixed group) is Forlorn with `forlorn_chance`, 1 %,
  plus the doc's modifiers that hold (`RivalSpawner.forlorn_chance_for`: +1 % for the main
  character, +1 % for the teammate, of the rival's Spiricosm; +3 % for its species' page complete;
  +3 % for every other species' page complete), and carries the flag as `RivalMember.forlorn` into the encounter's
  `EncounterIndividual.is_forlorn`. The rest of "Rival Spawning" is built too: species weighted
  by dungeon rarity, the spawn limit, a new group pushing the occupant of a taken spawn point
  aside, preset compositions in 0 to 50 % of spawns, waves wider at a high PSY, and examined
  decor spawning rivals above PSY 20. What is left are the rows of the doc's Forlorn table that
  have nothing to read: the species' preferred region (no data says it), the costume (X) and the
  late-game modifiers (Y); see section 5.
- **The exploration HUD's final form** — the functional side is built: the stack of known
  abilities with its USE / CANCEL submenu (`exploration_ability_stack.gd`, drawn by
  `exploration_ability_stack_view.gd`, opened by the action menu's "Abilities" entry), and the
  encyclopaedia notices (see *Encyclopaedia detail*). So is its translucency (`hud_opacity`, 30 %,
  and `hud_opacity_moving`, 5 %, in `balance.tres`; what stays readable is listed at the top of the
  script). What is left is the look: the doc's layout and round icons, which are art.
  (`hud_exploration.gd`)
- **The Coal Vetch**, a faction with two entrances, both built on a placeholder reading (see
  *Decisions taken in code*). In an encounter, a second Examine of one rival, the duo's first Use
  Ability, or a Steal can call an agent, which joins the rivals as an individual and makes Steal
  fail half the time (`encounter_coal_vetch.gd`). In a dungeon, agents arrive at hand-placed points on hand-set turns,
  take the shortest path to the player, and a corruptible agent delays them for a price that rises
  (`coal_vetch.gd`). The price now carries over between visits; the arrivals restart with each
  visit, the time "too long" being counted from the visit's start. What is left: the agent has no
  art of its own, its mood is an open question; the bribe has no screen to choose
  the objects paid with; the lake's arrival turns are placeholders.
- **PSY's consequences.** Built so far (`GameSession.psy_above`): the IFP bands, the narrow
  bridge, the width of spawn waves, rivals spawned by examined decor, and parts of every rung.
  At or under 10: a group fled from gives the duo up half the time, and walks away from it for
  `flee_withdraw_turns` (8, simulated) turns instead of resting (`RivalBehavior.withdraw`). Above 10: the group never gives up, the duo lands 2 to 3 walkable steps off,
  facing the group (`psy_flee_*` in `balance.tres`), and
  every rival's Talker chance is 10 % lower, relatively (`psy_talker_malus`,
  `EncounterManager.talker_chance`; "global", 2026-12-08). Each rival also starts one step less
  willing to listen (`mood_psy_listening`).
  Above 30: a rival's density is hidden in the encounter's turn order (Talk's IFP already drops
  to its top-tier row). Above 40: rivals have no cooldown turn on the map, a poisoned player
  cannot Meditate or use objects, in exploration or in encounters, with a warning
  (`UI_PSY_POISON_FORBIDS`), and the teammate refuses the first action of a visit's first
  encounter, then one action in five (`EncounterManager.enable_refusal`,
  `psy_teammate_refusal_chance`).
  Above 20: damaged fragments are likelier to be destroyed on the assembly desk
  (`psy_destroy_bonus`), and temporary oddities may begin after an encounter, the icons of the
  encyclopaedia grid or of the encounter's Ability list changing for the duo's (`psy_oddity_*`, `GameSession._tick_oddities`, `psy_oddity_icons.gd`), but only
  once the story's event #3 has happened (`psy_oddity_after_event`), which no dungeon plays yet. Above 30:
  one more wrong fragment each time fragments are produced (`psy_extra_parasites`), and wider spawn waves
  (`wave_psy_threshold`, the doc's 30; how many more groups is still a placeholder, section 5). Above 40: poison also forbids
  the encyclopaedia, the dungeon map and the team view (`GameSession.psy_forbids_while_poisoned`,
  asked by each screen on opening), and so does the Objects screen. Still unbuilt: event #3 itself
  (*Story + Characters / Dissociative Disorders*), and further oddities beyond these two (the doc's "etc."). Dungeons staying dark above 40 is built: see *Dark dungeons*, below. (`game_session.gd`)
- **Dark dungeons** ("In the Dark"). The model is built (`DungeonManager.sight`, `dungeon_sight.gd`):
  a dungeon is dark when `DungeonConfig.dark` is set or PSY is above 40; sight is then one tile;
  rivals out of sight are hidden and, within earshot, announced by a message (`UI_DARK_HEARD`);
  Meditate shows every rival for 2 moves; and `sight.light_tiles`, `light_radius` and `light_box`
  light an area, which is what an NPC quest would call. The dark is drawn (`dungeon_darkness.gd`):
  floors, walls, mechanisms and props out of sight and unlit are black in 3D. Left: the NPC quests
  themselves, which need NPCs; the look of it, which is the bare rule with no gradient, light
  source or art, and where a wall in sight is only barely lighter than the black around it; and the
  hearing cue is a message only, with no sound. (`dungeon_sight.gd`, `dungeon_darkness.gd`)
- **The QTE's finish.** Slick Merchant's Run Away is behind a working quick-time event
  (`qte.gd`, `encounter_qte_overlay.gd`), but a minimal one: no art, no sound, no controls page in
  the doc, and the form itself (a marker over a zone) is ours. See section 5.
- **Save migration** between versions. Only matters once a save format has shipped.
  (`save_system.gd`)

## 5. Waiting on Notion

Not ours to settle. Placeholders live together in `data/balance.tres` where possible and are
tunable without touching code (see [data-model.md](data-model.md)); these are the figures or
pages the doc has not given yet.

- **Four abilities with no mechanic**: Avoidant Gaze, Distancing, Flow State and Self-Sabotage have
  only tags, flavour text or a name in the doc. They need a mechanic written in Notion before there
  is anything to implement.
- **What an object is worth**, for Anti-Stress: the doc bases the DEN it gives on the destroyed
  object's value, and gives no object a value. Until then each is worth `ObjectData.heal_amount()`.
- **The name of the "[unnamed]" object** (one pair of matching edges revealed in the encyclopaedia),
  which basipik, gaiaz and kalilk may carry, and basipik, fopin and ravbak need.
- Per-species DEN and ETH (`balance_data.gd`, `game_session.gd` `MAX_ETH`).
- **A reading of the level-design rules against the doc.** The validator's rules, the kinds and
  property names in `dungeon_kinds.gd` (trap types, gate types and tiers, decor types) and the
  water rules above were written from the code and from the designers' answers, not from the Notion
  page: a second pass should check them against it.
- Object magnitudes, written "X %" and "Y DEN" (`object_data.gd`).
- Trap poison damage and duration, still letters (`trap.gd`).
- The dieverting's rival count and distance, "specifics TBD" (`dieverting.gd`).
- The generic ETH loss amount (`eth_loss_effect.gd`), which Unavailability also uses.
- "More often": Misty Secret's 25 %, to be tested (`action_weight_bonus`), is borrowed by the three
  abilities the doc gives no figure for, Radiant Secret, Hyping Up and Giving the Floor. One's
  Ethos has its 5 % (`ethos_talk_bonus`) and Business Card its 25 %, to be tested
  (`business_card_talk_bonus`). Hardening's Talk penalty is `hardening_talk_penalty`,
  0.36, the per-condition step borrowed. Tiresome Listing hits once for every 2 abilities the
  encyclopaedia has revealed (`listing_abilities_per_hit`), and once at least. All in `data/balance.tres`.
- Whether those three add up with themselves: the doc only rules it out for Misty Secret ("perhaps
  a good idea"). In code none of the four does, since each lasts to the end of the encounter.
- The worth of "more info": one point of info bonus is +10 % of an Examine's IFP
  (`examine_bonus_step`; the 10 % is Reconnaissance Glide's figure, borrowed). Halo Effect gives 2
  points per criterion, Catatonia 2 per step, Priming 2, Shadow Work 2 per species, the generic
  effect 1 (all placeholders in their scripts). Bystander Effect gives 5: the doc's +50 %.
- Catatonia's step: each step it earns makes the next Meditate recover and leave a damage bonus
  larger by the per-condition step (`modifier_per_condition`, 0.36, borrowed).
- Self-Disclosure's unit (one "small" tier per ability used, split equally among the living) and
  Tactical Retreat's rate (1 DEN avoided for 1 ETH).
- The multipliers for common and normal species against rare ones in spawning (proposed 3 and
  2, not yet answered; `spawn_weight_common` and `spawn_weight_normal` in `data/balance.tres`),
  and the Forlorn modifiers still marked X, Y or TBD (costume, late game), plus a "preferred
  region" the species data does not carry. In `data/balance.tres`: the chance
  (`forlorn_chance`, 1 %, which the doc does give), the Forlorn variant's DEN and ETH
  (`forlorn_den_factor` and `forlorn_eth_factor`, 1.25 each), and how much likelier a group with
  a Forlorn member is to be shown by Static Camouflage (`camouflage_forlorn_weight`, 4 against
  1). The extra IFP are the doc's own table (`GameSession.IFP_TABLE`).
- Static Camouflage's "X % chances (Y % next to or on litter)" of unknown species
  (`camouflage_unknown_chance`, 15 %, and `camouflage_unknown_litter_chance`, 35 %, in
  `data/balance.tres`), and its "rare colours", described nowhere: no variety has any.
- Spawning figures the doc leaves open, placeholders in `data/balance.tres`: by how many groups
  waves widen above PSY 30 (`wave_psy_extra_groups`, +1), how many groups and
  how near "one or more groups nearby" is for examined decor (`decor_spawn_groups_max` and
  `decor_spawn_radius`; 2 and 4), and whether the spawn limit counts rival groups or
  individuals (groups, in `DungeonConfig.rival_limit`; the figures set so far, 12 on the lake
  and 2 in a dev dungeon, are ours).
- Which costumes exist: Notion has no list, and only names fopin's, malcouli's and niyat's.
- Species pages for *néarog* and *mazir*, listed in the doc's pools but absent from `data/`
  (`litter.gd`, `examinable_decor.gd`).

Decisions taken in code, where the doc has to catch up — or say otherwise:

- **PSY and the encyclopaedia** (`balance.tres`, placeholders unless the doc's figure is given). "More risk
  of losing damaged fragments" above PSY 20 adds `psy_destroy_bonus` (0.2, the doc's 20 %) to the
  destruction chance of an already damaged fragment, read when the assembly desk opens. "One more wrong fragment each
  time" above PSY 30 is one extra parasitic fragment per batch of fragments formed by an IFP
  award (not per fragment, not for the starting duo; confirmed 2026-12-08). "Temporary oddities
  after event 3": event #3 is the dungeon of doubles in *Dissociative Disorders*, an event of
  `GameSession.fired_events` that no dungeon fires yet, so no oddity happens in a game; the `psy_mid`
  dev scenario marks it as past. Once it has, above PSY 20, each encounter end starts an oddity with chance `psy_oddity_chance` (0.3), chosen in `psy_oddity_ids`, lasting
  `psy_oddity_encounters` (3) encounters, in memory only (not saved). `encyclopaedia_icons`
  turns every icon of the grid into the main character's or the teammate's, each drawn on its own, once per
  oddity, and keeps the state (black, gray, colour) of the cell's own page; `ability_icons` turns every
  energy icon of the encounter's Ability list into the teammate's.
  Poison above PSY 40 closes the encyclopaedia screen on opening, with a notice, reading poison
  from the player node when the screen is not told (`poisoned`).
- **Slick Merchant's QTE** (`qte.gd`, `qte_*` in `balance.tres`, all placeholders): the doc says
  only that Run Away is "behind a QTE" that can fail. A marker sweeps a bar (1.2 s from end to end
  and back), the player presses Accept once, and the press succeeds when the marker is inside a
  zone 30 % of the bar wide at its middle; no press within 3 s fails. The 10 ETH are paid whether
  it succeeds or not; a failure leaves the character in the encounter with its turn spent. Only a
  player character plays it: a rival with the talent gets away unconditionally. Run Away 2 has none,
  as its text says. Where `EncounterManager.qte_runner` is not set (checks, headless) the QTE is
  skipped and passed.
- **Deflection's condition**: "hasn't used any action twice during this encounter" covers the whole
  encounter, and using an ability is one action whichever the ability (settled in the doc's
  comments; a pass is no action). It is `is_usable`: greyed out in the menu, left alone by
  the automatic agent, and a no-op if used regardless, as Moral Elevation.
- **The "Examine bonus" abilities** make a real Examine (`ExamineYield.examine`): Absorption Guard
  and Steep In a plain one (their text gives no bonus, so 0 points; Absorption Guard's only if the
  rival it struck acts on its user the same turn), Shadow Work one per species present, not per
  individual, with 2 points each (placeholder), the generic effect 1 point on each target
  (placeholder). Bystander Effect's "far more" is 5 points on the others' Examines (+50 %) and the
  same factor on the IFP of their Talks, until the user's next turn (the doc's figure).
- **The Forlorn individual.** The doc says only that a Forlorn rival is a variant, yields more
  IFP once the ordinary page is complete, and has an exclusive ability. Read as: a stronger
  rival (the DEN and ETH factors above, applied to a spawned member's maximums and to an
  individual made without a map state), rolled per member rather than per group, only at spawn
  and not for fixed groups, and never a player character. An ordinary rival has the Forlorn
  ability too, and uses it "rarely" (see *Rival decisions*); for the Forlorn one it is a native. A Forlorn flag survives encounters the way DEN does. The encyclopaedia's
  Forlorn tab shows the page's completion, the ability (revealed at 15 arranged fragments) and a
  line saying the page fills only once the ordinary page is complete; its fragments open the
  same assembly desk.

- **Info bonuses** add up as points, then multiply with talents (Reconnaissance Glide), and the IFP
  of an Examine are rounded **up** when the factor is above 1 (a penalty rounds down), so that a
  bonus always gives at least one point more. Only a player character's Examine of a rival earns
  IFP, whoever an ability "Examines".

- **"Origin"** (Business Card, One's Ethos) is read as the species' Spiricosm, and **"X % more
  often"** as percentage points added to the chance of the action that turn, drawn before the
  rival's usual choice. Slick Merchant's "15 % more likely to Talk" is read the same way: 15 points
  per bearer on a rival's own chance of Talking, whatever its mood except closed, which never
  Talks. A rival bearer does nothing for its own side.
- **Rival decisions** (`scripts/encounter/agents/rival_tactics.gd`). The doc gives a default
  Talk chance raised by the variety's Talker chance, and how often each ability is played:
  natives "commonly", abilities learned from other varieties "sometimes", an ordinary rival's
  Forlorn ability "rarely". The rest is invented: a rival first Talks on `rival_talk_chance_base`
  plus half its Talker chance, otherwise draws among every usable ability on every legal target,
  and Meditate, in proportion to a score squared, times the ability's frequency
  (`rival_weight_commonly` / `_sometimes` / `_rarely`, 1 / 0.1 / 0.02 as asked on 2026-12-08:
  simulated, about 79 % / 20 % / 1 % of a rival's abilities, the rare one in 12 to 18 % of
  encounters). A hit scores its damage against an ordinary one, raised by the doc's
  conditions (exposed weakness, shared Spiricosm, same variety) and doubled when it would
  dissolve the target; a recovery scores the missing share of its gauge; anything that hinders
  or protects scores a flat 0.6; the ability played last turn ×0.5; Meditate 0.2 plus the
  missing share of ETH. Every figure is in `data/balance.tres`
  (`rival_*`). Player characters played headless keep the old first-ability rule. A rival does not
  guess what it cannot see: a hidden weakness or DEN simply adds nothing to a hit's score.
- **Moods** (`scripts/moods/mood.gd`, `mood_*` in `balance.tres`). Ours, where the doc is silent:
  a "condition" that closes a rival is an action lost or forbidden, or a weakness changed, by a
  player character's ability; the "sympathetic abilities" still to be listed are, so far, whatever
  gives a rival DEN or ETH back; a member that "suffers" is one the player characters hurt, drain or
  hinder. A rival afraid of an appearance is *fearful* as long as its drive is in the withdrawal
  range: read off the axes alone, -3 drive with a neutral listening would only be *cautious*. A
  mood outlasts the encounter, on the map and between visits.
- **Dialogues** (`encounter_dialogues.gd`, `dialogue_*` in `balance.tres`). Ours, where the doc is
  silent:
  - a refusal costs the turn; only a player's Talk can be refused, a rival that opens one having
    decided to;
  - a neutral answer is ineffective, but an open rival lets one pass and asks again;
  - an open rival names the object it would like and only that is offered; any other leaves the
    player to look through the inventory. A wrong object is not taken. What was asked for still
    satisfies the rival when given later in the encounter;
  - small talk goes well from a neutral listening up; a trial is the quick-time event of Run Away,
    slower and wider the more open the rival;
  - "turns hostile" is taken at its word: -3 / +2 alone would leave an open rival short of it, so
    its mood is brought to the nearest hostile one;
  - a dialogue teaches the player about the rival whoever opened it; a Talk settled on the proxy
    still does only when the player opened it;
  - the occasional object is one of those the rival carries.
- **What rivals do on the map** (`rival_conduct.gd`). Ours, where the doc is silent: a lookout sees
  the quarter it faces, and turns a quarter each turn (nothing shows the player which way it looks);
  a woken sleeper stays awake and keeps to its area; what wakes it is the duo in sight within two
  tiles, or a trap, a die or a lift within six; "if the duo stays" means within two tiles, still or
  not; a group that flees or shadows never touches the duo, one that disregards it may walk into it;
  only a pursuit follows the duo to another floor; a reaction the mood had overridden comes back
  when the mood allows it again. The default reaction of a dungeon stays pursuit, as before, until
  level design says otherwise, though an indifferent mood's own would be disregard. The species'
  default moods narrow it: shy, serene, cautious and fearful rule a pursuit out, so a group of
  ravbak, serene, disregards the duo. A group still
  shows its first member's variety, which the doc's "no leader" calls into question.
- **Costume and torment veil** (`duo_look.gd`, `encounter_moods.gd`). Ours, where the doc is silent:
  a second costume replaces the first; leaving the dungeon ends it; once it is off, a rival's mood
  about it goes too, and only being seen through leaves a mark (-3 listening). Under a veil, a group
  that would pursue, guard or approach carries on with its activity, and one that flees or shadows
  still does. The veil no longer ends with an encounter: it lasts its moves.
- **"Recently"** (Moral Elevation's mutual aid, Catatonia's damage) is this round or the
  previous one.
- **How long effects last** (settled in the doc's comments, 2026-12-30). **"This turn"**, "the
  current turn" or "before the turn ends" is the round being played, over once everyone has played;
  a weakness changed or removed with no duration given lasts that long too. An effect that lasts
  until an individual's own next turn is always written out: "until their next turn" is the
  target's when the sentence is about the target. "During next turn" (Business Card, Caustic Wave,
  Cold Wave, Placebo Sprinkle) is the whole next round and nothing before it. "In following turns"
  (Misty Secret, Radiant Secret, Hyping Up, Giving the Floor, Hardening's Talk penalty) is from
  next turn to the end of the encounter, unless another effect changes it. "Until their next turn"
  is the target's in Warning, the user's in Gray-Gray, Fake News and Self-Forgiveness.
- **Effects counted in turns**: Self-Denial's "for as many turns as they had rivals" counts the turn
  it is used in, for the drain as for the bar on using it again; Anodyne Excess draws its weaknesses
  anew every turn, each for that turn; Barrier's halved hit waits however long it takes. Hardening's
  "except if they used Active Listening" spares the one Talk that ability turns into an Examine.
- **Effort of Neutrality**: the teammate keeps its weakness until it has acted, and loses it from
  then if the action dealt no damage, until its own next turn.
- **Trick to Reveal** reveals the closest hidden chest or trap to the player after an effective
  dialogue; **Static Camouflage** draws the groups of the map it shows at random.
- **Static Camouflage's unknown groups** (`scouting.gd`). The doc: each group shown has "X %
  chances (Y % if this ability is used while next to or on litter) of including unknown species
  and variations". Read as:
  - the roll is made for each of the 2 to 4 places of the watch, and a success shows a group that
    is not on the map *instead of* one that is (no unknown member is added to a group of the
    map). So a watch can show groups on an empty map;
  - **unknown** is a species the encyclopaedia has no information on (0 IFP), among those the
    dungeon draws groups from (`possible_species`; not those only in preset or fixed groups),
    weighted by rarity. It is the group's first member; the size, the others, DEN, ETH and
    objects follow the dungeon's random draw, never a preset composition;
  - **variations**: its members are Forlorn with their usual chance (the base and its modifiers)
    times `camouflage_forlorn_weight` (4 % with no modifier), the weight borrowed rather than a new figure;
  - **next to or on litter** is unrecycled litter on one of the four tiles beside the player, on
    their floor, whichever way they face, when the watch begins. Recycled litter is ordinary
    floor and does not count;
  - the player is not told which groups are unknown: they are presented like the others;
  - **taking it on** puts the group on the map, on the free tile fewest walkable steps from the
    player with no mechanism on it, outside safe areas, and opens its encounter as for any
    group. Afterwards it is an ordinary group: it stays if it survives, and counts against the
    spawn limit. Waited past, it never existed, and another watch composes anew;
  - there is none in a dungeon with no random draw (or no spawn rules), once all its species are
    known, when the spawn limit is reached, or when there is no tile for it to appear on. Its
    place in the watch then goes to a group of the map, if one is left.

- **Rivals carrying objects** (`rival_spawner.gd` `roll_objects`, `rival_member.gd`,
  `encounter_manager.gd`). At spawn a rival rolls each object its variety may drop (`loot`, the
  doc's "Potential Loot") with the chance `rival_object_chance` (0.5, a placeholder: the doc gives
  no odds), once, so Examine only reveals what is already there. The objects live on the map
  member and ride into encounters with its state (`objects`, `objects_known`), so a stolen one
  stays stolen and a revealed one stays revealed. Examine reveals them all, by name in the log;
  only a player character's Examine does, and it also counts when an ability makes one (Halo
  Effect is untouched). Steal takes one at random from the target's objects (the thief does not
  choose), costs the turn when there is none, and can fail while a Coal Vetch agent is there; the
  object goes to the inventory through `EncounterManager.object_obtained`, as a spent one leaves
  it through `object_consumed`. The engine reaches the inventory through one more handle,
  `EncounterManager.inventory_view` (a copy of slug -> count), which Altruism alone reads: it
  needs an object to be usable, destroys one, then heals. A player picks it from the inventory
  list, after choosing the ability (the doc's "user-picked"); the pick travels as
  `EncounterAction.object_id`, and one the players no longer own destroys nothing. With no pick
  (headless play, a disarray that swaps an action for Altruism) it is the players' most plentiful
  stack, ties by slug; a rival always pays with its first. A rival uses
  on itself what would help it now (`rival_tactics.gd`, `_object_options`), drawn against its other
  actions: a rune stone scores like a healing ability, a tea drop against poison like any useful one,
  a smoke bomb like running away and only when it is fearful. Under Misty Secret's weight it uses its
  first object whatever it is. Either way it spends its own belongings, never the players' inventory.
  It gives an object only as a gift, in a dialogue. Dissolving a
  rival drops nothing, and giving a rival an object does not make it carry it.
- **What an ability asks its user.** Ours, where the sheets are silent: preselected weaknesses never
  include the current one (Retroflection only says "3 Weaknesses"), unless the user's side cannot
  see it, as leaving it out would give it away; Dark Gambit and Dark Caroussel
  may take the user itself as a target; Sublimation's "after all allies" is right after the last of
  them, and is not offered without one. Rivals choose at random, but go first with Sublimation and
  Keep the Distance. Emotional Blackmail asks for a Talk or an object and is always refused, until
  the doc gives the chance of refusal.
- **A group and the duo on one tile** is an encounter (`RivalBehavior.meet_duo`,
  `PlayerController.fall_to`, `elevator.gd`). The doc says so of a rival group that falls onto the
  player, unless it is entirely devitalised. Ours: so is a group that comes up out of water, is
  dropped by a teleport trap or rides a lift onto the duo, whatever its behaviour, but not under a
  torment veil; and the duo falling onto a group, or carried onto one by a lift. Falling onto a
  group takes the place of the turn, as on stairs. A trap on the tile springs first. A duo
  devitalised by the fall meets nobody.
- **Disarray on a rival's moves**: a deflected step past an unprotected edge is a fall, as for the
  duo, and into a bottomless hole the end of the group; over water (an open question) or a safe
  area it stays a bump.
- **Poison on a rival group** takes its DEN from every member, each turn, as from both of the duo.
- **Fleeing** never lands the duo on a tile with a trap or a rival, whatever the PSY; with none
  available in range, it lands closer. It
  takes out only the character who runs, and the rivals stay on their tile; the
  "50 % chance the rival disappears" was dropped on 2026-09-18, because from the map it looked
  exactly like the whole group being devitalised. What came back on 2026-12-08, at or under PSY
  10, is a group that walks away in sight and stops chasing for a while (`exploration.gd`,
  `_run_away`; `RivalBehavior.withdraw`): it steps to whichever neighbour takes it farthest from
  the player, never onto a plank, stairs, a gate or into a safe area.
- **The Coal Vetch in an encounter** (`coal_vetch_*` in `balance.tres`, `encounter_coal_vetch.gd`).
  The doc: "if players use Examine twice on the same rival or Use Ability (even just once), there
  is a X % chance" of an agent; granop's Steal has "a risk" of one and fails half the time while
  one is there. Read as one roll per condition met: the second Examine of each rival (an
  ability's Examine counts), the player side's first Use Ability of the encounter, each Steal.
  The first two roll `coal_vetch_chance`, 5 % (placeholder; 20 % was too high: an agent halves the
  duo's wins), a Steal `coal_vetch_steal_appear_chance`, 25 % (placeholder); at most one agent. The agent is a rival individual
  (2026-12-08) that joins at the end of the turn order and plays from the next round; it is an ordinary
  rival (2026-12-11) of one of `coal_vetch_agent_species`, "a limited set of rival species that
  can work for the Coal Vetch" (the 11 the doc's *Special Encounters* links to it), with that
  variety's abilities, page and IFP, the maximums of a rival present, and it goes back to no
  group. It talks half as much (`coal_vetch_talk_factor` on its Talker chance). Its own art is
  still to come.
- **The Coal Vetch in a dungeon.** "Stays too long" is the arrivals' own turn, counted from the
  start of the visit; the turn is the map's unit of time. An arriving agent appears on its tile, or
  the nearest free one, and does not move the turn it arrives. It takes one step a turn along the
  shortest path (`TileSearch.shortest_path`), across floors by staircase and not by elevator or
  fall, sees through stealth, and respects safe areas; with no path or a rival in the way it waits.
  Reaching the player opens an encounter (the doc: agents "search for the player's characters to
  attack them"), on a plank a fall for both first, as with a rival group. Ours: the agent is drawn
  when it arrives, as one called into an encounter is, with the maximums of a rival then on the map
  (the base ones if there is none); while it is there no other is called, and Steal can fail;
  afterwards it is a group like another, gone if devitalised or pacified, else resting or giving the
  duo up, then hunting again; two agents make two encounters. It leaves with the visit. The
  corruption price is objects (1, then 1 more each time), taken from the biggest stacks unless the
  caller names them; a bribe delays every arrival still to come by 20 turns, not the agents already
  walking. It is offered next to the corruptible agent while an arrival is pending. Where the
  doc is silent on the currency or the delay, these are placeholders to change.
- **Reading an encounter.** Individuals of one variety are told apart by a number (ravbak 1,
  ravbak 2, player characters first), no turn-order number is written beside names, and the target lists show a rival's DEN only where the turn order does (known to the
  encyclopaedia, PSY not above 30). A rival not in the encyclopaedia still shows a weakness an
  ability gave it, or took from it, for as long as that lasts.
- **The encounter screen around its log** (`encounter_layout.gd`). Docked (the debug view), the
  log keeps a strip down the right edge and the turn order, the rivals and the bottom panel are
  centred in what is left. Opened by the player, it stops above the bottom panel, and gets shorter
  as a list gets longer. The lists of sub-choices are a centred column (460 px at least) and the
  description under the prompt a centred 720 px.
- **What each side sees** (`encounter_sight.gd`). Ours, where the doc is silent:
  - Denial-Driven Fantasy and Anodyne Excess trouble the sight of their user's side. Used by a
    rival, they leave the screen alone, and it is the rivals who decide without the weaknesses (and
    the DEN, for the second). Tumult turns the one screen there is upside down whoever uses it;
  - Gaslighting and Emotional Blackmail hide a weakness for as long as they change it, this turn.
    What a rival hides with them is hidden from the players, on their own character too;
  - with the turn order hidden, the portraits stand in two groups, the duo and the rivals, and every
    weakness is unknown, since it follows from the place in the order. So is the energy of a
    Variable ability. The log still tells who has played;
  - Anodyne Excess has no energy yet: until it does, no weakness corresponds to it and it hides them
    all;
  - a small crossed-out eye marks what the rivals cannot see of the duo. The log does not say what a
    weakness hidden from the players becomes. The debug view lifts all of it, but not Tumult.
- **Sorting the abilities** (`encounter_ability_filter.gd`). The doc lists the sortings, not how they
  are told apart or shown. Each one is a filter: an energy (Random and Variable under the one they
  have right now) or the abilities' `tags`, "alterations" covering weakness, turn order, limited or
  regained actions, damage reduction or immunity and redirected damage. "Gives info/Examine bonus"
  fits none of them, so such an ability is found under its energy. A sorting lasts through the
  targets and Back, and the action bar drops it.
- **Losing DEN on screen** (`hurt_feedback.gd`): half a second, several hits of one turn showing as
  one, and no turn waits for it.
- **Restrictions, bans, lost actions, forced Talk** (`action_rules.gd`). A rule names base
  actions, abilities by energy, or abilities by id, and either permits only those or forbids them.
  Passing ("…") is never forbidden. A restriction that names only abilities ("only Fluid
  abilities": Giving the Floor, Self-Demand, Miasma Bomb, Parasiting) judges abilities alone and
  leaves Talk, Examine, Meditate and Objects free. Durations come from each ability's text: the
  target's next turn (Prohibition, Keep the Distance, Outlet Note, Self-Demand, Miasma Bomb, and
  Unfocused Complaint's Meditate ban); the turn being played (Dark Gambit, Dark Caroussel); until
  the user's next turn (Giving the Floor); the whole encounter (Parasiting, Spirit Searching, Litmus Test); the
  encounter or until it Meditates (Troublesome Secret, Numbing Secret). Parasiting keeps a quarter
  of the abilities it has then, rounded up and drawn at random; a second one draws again in place
  of the first. Litmus Test bans the last two different abilities the target used, read from the
  history. "Losing an action" bans one kind of action (Meditate, Use Ability, Talk, Examine, Use
  Object if it owns one, or Run Away / Steal if a talent added them) for its next turn, drawn as
  that turn begins among those still allowed; it is not skipping the turn. Regaining N actions
  cancels N lost ones; "all actions" (Placebo Sprinkle) also lifts every restriction and ban, at
  once. A forced Talk is the next action, aimed at whoever forced it (or a random talk target): the
  agent is not asked, disarray does not deflect it, and it overrides restrictions and bans, since
  Giving the Floor both restricts everyone and forces a Talk. A forbidden action submitted anyway
  costs the turn. The menu greys a forbidden action, the automatic agent never picks one, and
  disarray never swaps to one. Reactive Depreciation still reads "the last rival that acted
  differently" as a random rival.
- **The rival's reaction to an Examine** (`examine_reaction_chance`, 0.25, a placeholder). After a
  player character's Examine, the examined rival reacts on its next turn, in place of its usual
  choice (2026-12-11: at once gave it two turns in a row): it Talks to the examiner on its own
  chance of opening a dialogue (the rival tactics' talk chance), otherwise plays the tactics'
  scored draw among its abilities aimed at the examiner; with only one possible, that one.
- **Opening the encyclopaedia.** Once it is held, from anywhere: the I key, an entry in the
  map's menu and a button in the encounter's corner (`TransitionManager.open_encyclopaedia`). It
  opens over what is on screen, which pauses beneath. Its look in the menus is still to do.
- **Leaving and coming back** (`dungeon_state.gd`, `world_map.gd`). The doc gives the rules for
  rivals, spawns and decor; the rest is ours. Leaving is an action on any exit tile, the entrance
  included, never automatic on stepping there. A devitalised duo unlocks nothing, even on an exit.
  Chests, traps, paid gates, recycled litter and a consumed die keep their state (as their pages
  already implied); a rearming trap rearms but stays visible (the "User Interface" page). A group
  keeps its members and their state but not its chase, rest or afflictions. A group left on the
  entrance tile moves next to it. Examined decor that finds no free `decor_spot` is simply gone. A
  visit in progress is not saved: quitting mid-dungeon loses what happened in it. The Coal Vetch's
  arrivals restart with each visit. The world map writes each path out of a dungeon under it,
  in place of drawn paths.
- **The title screen and the pause menu** (`title_screen.gd`, `pause_menu.gd`). The doc names
  them and lists the pause entries, nothing more. The autosave is written on every exit
  from a dungeon and when a new game starts; New game over it asks for a second press. A new game's
  duo is the scenario picker's, ravbak and razél by default, until the quiz exists. Escape opens
  and closes the pause, so it no longer frees the cursor in exploration (the pause does). The
  Monstropaedia entry opens the encyclopaedia. Leave The Gloom goes to the title screen, from an
  encounter too, after a second confirmation, and loses what happened since the last exit.
- **The save slots** (`save_system.gd`, `save_slots_screen.gd`). The doc gives the seven slots, the two
  groups and where the autosave stands; the rest is ours. A game is saved by hand from the world map
  only, a visit in progress not being saved. It stays in its group: one in neither joins the group of
  the first slot it is saved to, but not the shared one once other games share an encyclopaedia, which
  its own would replace. Saving by hand writes the autosave too. What is shared is the encyclopaedia's
  pages and the 15-IFP decor allowance that goes with them, as the last of those games left them; a new
  game that joins adds its duo's own pages, and still starts without the encyclopaedia in hand. Loading
  a slot does not warn that the autosave, if it holds another game, will be replaced at the next exit.
- **The menu screens** (`menu_screen.gd` and its four screens, `TransitionManager.open_screen`).
  The doc lists the pause entries but not the views it forbids under poison; the team view and the
  dungeon map join the exploring pause, between Encyclopaedia and Objects, with keys of their own
  (physical T and C). A screen chosen from the pause returns to it, the cursor on its entry; the
  encyclopaedia, reachable from anywhere, still returns to the game. Objects: under PSY-40 poison the
  screen is shut like the views (2026-12-08), and Use asks for
  no character, since every effect usable in exploration works on the duo; during a Static
  Camouflage watch Use is greyed. Team view: "known" abilities are what the variety may use, the
  encyclopaedia's gated ones only once revealed; a spent exploration ability is marked;
  descriptions with no text yet are hidden. Dungeon map: the mini-map's drawing fitted to the
  screen, its rules unchanged. Settings (`user://settings.cfg`, apart from the save): written at
  once; the language defaults to the system's (English when unsupported); mouse look is a factor
  from ×0.25 to ×3; fullscreen off means the maximised window. Screens already open keep the old
  language until rebuilt; volume sets the master bus, which carries no sound yet.
- **Dungeon entry rules and events** (`dungeon_entry.gd`, `dungeon_events.gd`, `dungeon_state.gd`).
  The encyclopaedia is a key item (`GameSession.key_items`): a new game starts without it, a save
  from before key items loads holding it, and test scenarios hold it. `[spawn_at_entry]` traps and
  decor are drawn once per game, not per visit, since the doc keeps "environments and examinable
  decor" the same on reentry: traps on the first visit, decor on the first visit `[conditions]`
  allows, on reachable floor level design left bare (no placement, exit, entrance, safe area,
  staircase end, lift path, teleport arrival, water emerge tile or `unreachable_ok` tile). The
  same tiles serve as decor spots when the config names none; what the map places stays, the drawn
  things come on top. `rivals_require_item` is read every turn: waves start the turn the item is
  given, and the initial spawns happen at the first entry made with it. "After 4 steps taken from
  the area": the step that first enters the area is step 0, the event fires on the 4th step after
  it wherever the player goes, a quarter turn is not a step, the count starts over on a new visit,
  and an event that would give an item already held does not fire. Being given mid-visit, the item
  is lost with the visit if the player quits before leaving by an exit, like anything else that
  visit did. The rival count in `rules.cfg` is a number of groups and overrides the config. Arrival
  turns are paired with the map's Coal Vetch points in reading order. A `cost=` written on a locked
  gate must equal its tier's rate.
- **A linked elevator moves empty**, leaving whoever stands on it behind. The doc now describes
  linked elevators, but not who rides them (`elevator.gd`, `linked`).

- **Water** (`dungeon_layout.gd`, `player_controller.gd`, `rival_behavior.gd`). The designers: nobody
  walks into water on purpose; you can fall in off a narrow bridge, off a floor above with no
  railing, or by a step that disarray deflects; the normal fall damage applies and the water adds
  none; you come back up on a tile the level names, one per body of water if it
  likes (`[water]` in `rules.cfg`; Néd, 2027-01-01). Read as: a
  chosen step into water at the same level is blocked like a wall (no fall, no turn); a plank laid
  on the water's own level is a fall of height 0; the emerge tile's mechanisms and the turn
  resolve as after any arrival, and an occupied emerge tile gives way to the nearest free one.
  **Rivals follow the same rules and emerge on the same tile** (confirmed by the designers on
  2026-12-03): they never go into water on purpose, a deflected step is a bump, and one that falls
  in off a plank comes back up like the player, never onto an occupied tile. With no emerge tile
  declared the faller stays where they were and a warning is pushed (the validator reports
  `WATER_NO_EMERGE`). The surface is drawn 4 cm under floor level so a plank never shares a plane
  with it. Nothing speaks of what a rival falling in does to its DEN beyond the normal fall.
- **Dungeon files** (`scripts/dungeon/`). Read as designers' conventions, from the frozen lake
  and their answers: one map per storey, storeys linked by sharing coordinates; a staircase is
  drawn on both storeys it joins, in the same cell, and the viewer's wide bar is the way up (the
  lower storey's tile climbs, the upper's descends; a flight drawn over several cells is a ramp of
  floor ending in one stairs tile); an exit or the entrance is left across a border (`exit_edge`)
  and the dungeon's entrance counts as an exit, as in the doc; a brown block is cosmetic, the floor
  of the underground; a transparent cell is no ground. Every unreachable region is an error unless
  a tag (`unreachable_ok`) or a waiver in `rules.cfg` says otherwise; the tags `safe`,
  `no_teleport` and `unreachable_ok` are the only ones that mean something, the rest are kept.
  A `no_teleport` zone is respected by every random teleport (`TileSearch.forbid_teleport_to`),
  rivals included, but not by a teleport gate's fixed arrival tile, which the validator refuses.

**Every action on the map takes a turn**, like a step (`ExplorationAction.perform`): Meditate, an
object, an exploration ability, and the contextual ones (Dig, Recycle, Examine, a locked gate, a
refresh crystal, a cracked wall, a bribe). Our reading of what is not an action:

- what comes to nothing: refused by poison, too dear, no group to watch;
- menus and screens, and leaving by an exit;
- answering a chest or a dieverting: the step onto it was the turn;
- **Static Camouflage** takes its turn when the watch ends, since nothing moves during it;
- **an object used from the Objects screen** closes the screen, and the turn passes on the map.

**On a narrow bridge** the player can do nothing but keep their balance: the action menu is empty,
the views (Objects, encyclopaedia, team, dungeon map) do not open, and the pause keeps only Resume,
Settings and Leave, under a line saying that the player is balancing. Its words are mixed up
above PSY 20 or when disarrayed, where balancing is harder too.
**Being tried out**: resuming gives no moment of respite, which is wanted; whether it plays well is
to be seen. The bridge sets the turns there.

**An object that would do nothing is not used up**: a rune stone with both characters at full DEN,
a tea drop without poison. In an encounter, a rune stone cannot be used on a character at full DEN,
but can still be given to a rival; the same goes for a tea drop on a character without poison.

"In the Dark", built from the one-line description in the doc:

- **The mini-map** shows only the tiles in sight and the lit ones: nothing is remembered once
  out of sight, since the full map would give away what the darkness hides.
- **"Sight limited to one tile"** is the player's tile and its four neighbours on the same
  floor (`dark_sight_range`, 1, Manhattan). A lit tile is seen from anywhere.
- **"Heard"** is a rival within 4 tiles (`dark_hearing_range`, a placeholder; a floor of
  difference counts as 2 tiles) that is not seen. The cue is a message, "You hear something
  moving to the north", posted when a rival becomes audible and not repeated while it stays so.
  The compass is the dungeon's (north is -z), not the player's facing.
- **"Revealing them for 2 moves"**: Meditate shows every rival on the map, wherever it is,
  for the next 2 moves (a turn, as everywhere: a step or a quarter turn), not counting the turn
  Meditate itself takes. Meditating again
  restarts the count. A refused Meditate (poison above 40) reveals nothing.
- **A hidden rival still plays**, chases and starts encounters; walking into one unseen is an
  encounter like any other.
- **A lit area** (settled) stays lit for the rest of the visit, in a dark dungeon of either kind, and on
  later visits.
- **The dark in 3D** is the same rule as the mini-map's, tile by tile (`tile_visible`). A wall
  is a tile like another: beside the player it is drawn, but the side walls of the tile ahead,
  two tiles off, are not. The floor laid on a wall block belongs to the storey above, the block
  to the one below; a ceiling is the storey above, and so black. A gateway or guardrail is seen
  from either side of its edge. Seen things look as they do in a lit dungeon.
- **What is unseen is black, not absent**: it still hides what is behind it, so a lit area shows
  from afar only along an open line, and an unlit wall, pillar or closed gateway masks it. The
  same goes for a rival Meditate reveals: it is drawn where it stands, behind walls if any are
  in the way.
- **Serene Waves' marks** (`dungeon_sight.gd`) are known positions, one per group of the entry
  floor, the Coal Vetch's agents left out. A mark moves only while the player has the group in view:
  same floor, clear line, in the quarter they face, not hidden by the dark; or on meeting it. The
  map shows a mark only where it shows the tile, so the dark hides it. Marks last one visit: the
  next one marks the groups afresh, where they were left. Its Meditate reveals the traps within 4
  steps on the same floor (`serene_waves_trap_range`, a placeholder for the doc's X).
- **The dark falling mid-visit** (PSY passing 40, an encounter's doing) applies as soon as the
  dungeon is back on screen, rivals included, without waiting for a turn; likewise when it lifts.
- **Afflictions in encounters** (`encounter_afflictions.gd`, `disarrayed` and `tick`;
  `affliction_poison_round_interval`). The doc says an active disarray carries into the encounter,
  "each player action counting as a movement" with a 35 % or 100 % chance of being "a different
  one than chosen". Read as: every action a character takes (a pass and a teammate's refusal
  excepted) uses up one move of the disarray, shared by the duo as it is on the map; a deflected
  action is swapped for an action of another KIND, drawn at random among those possible then:
  Use Ability, Talk, Examine, Meditate and Use Object for a player character (a random usable
  ability, never one that takes its user away, and a random legal target; an object the players
  own, never one that leaves the encounter, on the character or its teammate), Use Ability and
  Meditate for a rival. Never Flee or Steal, nor an action a restriction forbids. With nothing else possible the
  action stands and the move is spent. The log says who stumbled. A rival carrying a disarray of
  its own, which the doc does not mention, is handled the same way.
  Poison takes its DEN once per round, after the last turn, from everyone who holds it, the
  whole duo on the player side as on the map, and a round uses up one turn of it (one tick every
  `affliction_poison_round_interval` rounds, a placeholder of 1). It can dissolve a side and end
  the encounter at once. An encounter that ends within its first round never ticks.
  The afflictions enter as the object the map holds (`EncounterIndividual.affliction`), the
  player's read off the `player` node and a group's handed to each member through
  `RivalBehavior.encounter_states`, so what the encounter uses up is used up on the map and
  nothing needs carrying back. Poison that runs out mid-encounter lifts the PSY rung 4 refusal.

The exploration HUD's ability stack and notices (`exploration_ability_stack.gd`,
`encyclopaedia_notices.gd`), where the doc's layout was not available to read:

- **The stack** replaces the one-entry-per-ability lines of the action menu with one "Abilities"
  entry, absent once every known ability is spent (the doc's rule) and back after a refresh. While
  one is left, every known ability is listed, a spent one greyed rather than hidden (the doc's rule
  for unusable encounter actions, extended). An ability is usable if unspent this visit and no Static
  Camouflage watch runs. A spent ability's submenu opens with USE greyed and the cursor on CANCEL;
  forcing USE posts the reason. USE closes the whole stack, CANCEL goes back to it. Keys: the
  action menu's (Tab, Shift+Tab, Space/Enter), Backspace or Escape to go back. Poison does not
  forbid abilities, only Meditate and objects (PSY rung 4).
- **The notices** are one banner line per event, queued so that several in one frame show one
  after another, and never cutting a dungeon message short. Fragments formed (every 3 IFP) stand
  for "a page progressing" instead of every IFP; an ability revealed is announced by name; a
  main page assembled says its Forlorn page opens (that is when it does); a Forlorn page assembled
  is announced.

The encyclopaedia, built on 2026-10-22 from the "Encyclopaedia" page, which leaves these open:

- **Examine yield** (`examine_bonus_step`, `balance.tres`). One point of info bonus is +10 % of
  an Examine's IFP, borrowed from Reconnaissance Glide. Points add up (4 points are +40 %, not
  1.1 to the fourth), then multiply with the talent factor. A factor above 1 rounds the IFP up,
  one below 1 rounds down (otherwise +10 % on 6 to 9 IFP would give nothing). Placeholder
  amounts: Halo Effect 2 points per criterion met, Catatonia 2 per step, Priming 2. Priming's
  bonus lasts until its user's next turn and an Examine does not spend it; Catatonia's covers
  exactly the user's next turn. Only a player character's Examine of a rival earns IFP, so Halo
  Effect on a teammate, or used by a rival, earns none. Active Listening's Talk, which counts as
  an Examine, does not use the bonus. Each source of bonus keeps its own expiry.
- **Examine Weakness** (`examine_weakness.gd`, `GameSession.IFP_TABLE`). The doc says only "a
  little info" on the other individual. Read as one info fragment, 3 IFP at every PSY tier
  (`WEAKNESS_INFO`), announced through `ifp_earned` and so under the usual page rules (99 % cap,
  a true and a parasitic fragment, Forlorn page once the main one is complete). It goes to a rival
  only and only when the bearer is a player character, so a teammate as the other individual, or
  a rival bearing the talent, earns nothing. Examine's info bonuses do not scale it, it does not
  count as an Examine, and the weakness is not exposed on the encyclopaedia side. Each ability
  that strikes an exposed weakness gives it once per such target, chosen or found by the ability
  itself, going by the weaknesses exposed before it took effect. What an ability does later (a
  reaction, a drain on a later turn) gives none.
- **Abilities and the starting duo.** The data lists a species' encyclopaedia and Forlorn
  abilities among its origin abilities too, so a player character's list is the native ones
  minus the gated ones, plus those revealed; rivals keep all of them. A starting character's 15
  arranged fragments also credit 45 IFP (30 and 90 for a same-species duo), with no parasitic
  fragment left behind. Saves from before the model load: fragments are formed from the IFP and
  none counts as arranged.
- **Pages.** Forlorn IFP go to the Forlorn page only once the main page is at 100, and pay the
  ordinary row into the main page before. A page at 99 % takes nothing, and the attempt does not
  use up the 15-IFP decor allowance. A destroyed fragment costs 3 IFP and lowers the arranged
  count but never an ability tier; a complete page cannot lose fragments.
- **The assembly desk** (`puzzle_destroy_chance` 0.25, the doc's X; `puzzle_stain_rate` 0.02 a
  second; `puzzle_stain_max` 0.85, below 1 so the edges stay visible). Fragments are squares of
  at least 4 tiles; a group turns about the top-left corner of its bounding box. Edges are 6-bit
  profiles that fit when XOR-complementary. A snap needs the gap between facing sides below 2
  tiles and the offset along the side below 2; it brings the group flush and aligned; one snap
  at most per request, a correct candidate winning over a closer incorrect one. An incorrect
  snap is classed PARASITIC, then MISMATCH (not page neighbours in that direction, or rotated
  differently), then HOLE (off the desk, over a third fragment, or enclosing empty tiles); it
  puts back whatever the player moved. A group is a set of bonds, so destroying a member leaves
  the others standing, and completion counts correct fragments bonded to at least one other,
  destroyed ones included in the total.
- **The assembly screen.** The manipulation area is 48 x 28 tiles (the whole page, 3 x 11 fragments,
  fits lying on its side, 44 x 12); the new fragment area is a panel on the right whose fragments
  shrink to fit. A fragment taken from it enters the desk on the free tile nearest the middle, at
  least 2 tiles from any other (so nothing snaps on arrival), and that is its first move. The stain
  grows only while a move or turn is being made (a key held, or the glide running), not while a
  fragment is merely held. Parasites are drawn like true fragments, from another picture of the
  same style, so only the picture betrays them. Only a HOLE is announced; a mismatch just damages,
  and a destroyed fragment is announced. A new desk starts with the page's arranged fragments
  (the starting duo's 15 or 30) already bonded, lying on their side. A saved layout is dropped
  for a fresh desk when it holds more fragments than the model counts, or fewer arranged; new IFP
  add fragments to the new area (lowest free page cell first, parasites numbered after the old).
  Selecting is separate from moving: Accept picks up (the grid shows), arrows move, Accept or
  Cancel puts down; Backspace sends a lone fragment back. A refused move shakes the fragment.
  Fragments in the new area are in a fixed shuffled order, in two columns either side of the
  desk; a fragment keeps its slot while others leave, one arriving takes the lowest free slot,
  and the area keeps its size, holes and all, until the page is opened again: only then do the
  gaps close up, and an area opened empty is hidden (Néd's request). The cursor and the selection take a group as one. The
  desk's edges can be crossed, a group going over whole to the opposite edge (Néd's request). Key repeat: 0.28 s then every 0.1 s.
  The Forlorn tab opens the desk on the Forlorn page.
- **The screens.** Pages are ordered by species identifier in a grid (6 x 6 for 36 species);
  the doc gives no order.

One is waiting on play rather than on the doc: **how long a level-wide pursuit lasts**
(`rival_behavior.gd`, `level_pursuit_turns`) has never been tried in game, and goes into the
doc's "Rivals" page only once it has been.

## To ask the designers

Conventions the importer reads off the viewer's images, or guesses, that deserve to be written in
its legend or its export so nobody has to infer them (gathered while converting the frozen lake):

- Stairs: direction (the wide bar is up, said by the designers on 2026-12-03, not yet in the
  legend), and an icon on **both** storeys for each flight (P28 and Q28 on floor 1 had none on
  floor 0).
- Start tile: the view cone gives the way the player faces, the green line under *ENTRY* the way
  out; neither is in the export. Exits likewise: the green line is a border, not a tile.
- Annotation boxes: an extent. *No teleport here* was a label with a pin; the zone it names
  (AB24 to AB28 and AA28) had to be told.
- A cell's note in plain words where a rule hangs on it (the hatched event area, the spawn rules
  at entry), rather than a box whose position means nothing.
- Water: where the player comes back up (F25 on the lake, still to be drawn on the map).
- Locked gates: the cost and tier; the importer leaves them out.
- The underground floors, finished, with the way back up.

## Interface, to tidy up

Seen testing in a window (2026-12-03); none blocks a mechanic.

- **The ability stack's layout** is a reading of its own, to be compared with Notion; the final
  look is art. (`exploration_ability_stack_view.gd`)
- **The encyclopaedia's way in** (the I key, the map menu's entry, the encounter's corner button)
  is functional only: its place in the real menus is still to be designed.

- **Testing in a window** with an automation tool: launch with `-- --no-mouse-capture` (see
  CLAUDE.md). Still awkward: the encounter's menus and the scenario picker are driven by clicks at
  coordinates, with no accessibility tree to aim at.

## Copy, to go over before a release

**Every text the player reads** needs a pass by the two designers before anything is published:
many were written by Claude while building the mechanics, and should not ship sounding like it.
That means both `.po` files (messages, menus, refusals, log lines, descriptions), in each language
for itself rather than as a translation of the other. Not started.

One rule already: **"narrow bridge" is our word, not the player's**. The same mechanism may look
like a bridge, a beam or a log, from one dungeon to the next or within one, so no text shown to the
player names it.

## Cosmetic

In a dead end, the dieverting's airborne die clips into the opposite wall. Revisit with the
real visuals. (`dieverting.gd`)
