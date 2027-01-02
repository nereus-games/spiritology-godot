# Architecture

Three pillars — exploration, encounters, the encyclopaedia — over four autoloads and a
directory of data. This is the shape of the thing and the reasoning behind the parts that
are not obvious; [data-model.md](data-model.md) covers the data, [roadmap.md](roadmap.md)
covers what is missing.

```mermaid
flowchart TD
    Boot[boot.tscn] --> Expl[Exploration<br/>a dungeon scene + DungeonManager]
    Expl -->|walks into a rival| Enc[Encounter<br/>additive overlay]
    Enc -->|ended| Expl
    Expl --- Mech[Dungeon mechanisms<br/>traps · chests · gates · bridges]
    Enc --- Loop[EncounterManager<br/>the round loop]
    Loop --- Agents[EncounterAgent<br/>auto or player]
    Loop --- Ctx[EncounterContext<br/>where the damage rules live]
    Ctx --- Abil[111 ability scripts]
    Data[(data/*.tres)] -.loaded at boot.-> GameData
    GameData -.-> Expl
    GameData -.-> Enc
```

## Data is loaded whole, assets are not

`GameData` loads **every** `.tres` at boot — species, abilities, talents, objects, dungeons.
It is a few hundred small text files, the cost is invisible once, and it buys freedom from
micro-freezes mid-dungeon.

Heavy assets are the opposite. Sprites are stored as String **paths**, never as exported
`Texture2D`, because an exported texture would be pulled into memory along with the `.tres`
that mentions it. They are preloaded per dungeon instead, from the species a given
`DungeonConfig` says can appear there.

The four autoloads: **`GameData`** (the static registry), **`GameSession`** (everything a
playthrough accumulates and that must be saved), **`SaveSystem`** (JSON),
**`TransitionManager`** (fades, scene changes, and opening encounters).

## An encounter is an overlay, not a scene change

`TransitionManager.open_encounter` instantiates `encounter.tscn` **additively** on top of
the running exploration scene, which is paused (`process_mode = DISABLED`) and stays loaded
and visible behind the 2D UI. No unload, no reload, no state to rebuild, and the dungeon
remains behind the encounter.

One consequence worth knowing: the exploration HUD lives on its own `CanvasLayer`, which
pausing does not hide, so it would sit on top of the encounter UI. `TransitionManager`
hides those layers explicitly and restores only the ones that were actually visible.

Between contact on the map and that overlay comes the **approach** (`encounter_approach.gd`): the
view snaps round to the tile the rival comes from, the rival is drawn rushing onto the duo's tile,
and its silhouette floods the screen with black (`TransitionManager.flood`); the encounter opens
beneath, and the black lifts. It is drawn only: in the model the group keeps its own tile, where
the aftermath of the encounter expects it, and no turn passes.

## The encounter loop, and the seam through it

`EncounterManager` runs an encounter per ROUND: everyone acts once, per-turn state is wiped
at the start, pending reordering is applied at the end.

It does not **decide** anything. Each turn it asks the individual's `EncounterAgent`:

- `AutoAgent` answers immediately, so an encounter resolves in one go without suspending.
- `UiAgent` emits `choice_requested` and awaits, so the loop suspends until a person answers.

Because the manager always does `await agent.decide(...)`, the loop is written once and
never branches on who is playing. That is what makes the whole encounter system testable
headless — `scripts/dev/encounter_check.gd` runs 108 abilities and full encounters with no
window at all, which is only possible because nothing in the loop assumes a UI.

The same seam is why `EncounterManager` deliberately knows nothing of `GameSession`.
Reaching for an autoload would tie it to a running game; instead it announces what happened
(`ifp_earned`, `object_consumed`) and the encounter UI relays it.

**Turn order is drawn at random and is load-bearing.** An individual's position — first,
in-between, last — decides which of its species' three weaknesses is currently exposed. So
reordering the turn is an attack, not a flourish, and an order fixed at "players then
rivals" would have frozen every weakness in the game.

## Effects: one script per ability, one place for the rules

Each of the 111 abilities has its own script in `scripts/encounter/effects/abilities/`,
carrying its mechanic from the design doc in the docstring. `EffectCatalog` resolves an
ability to its script by id.

An ability with no mechanic written yet falls back on **generic effects derived from its
tags** — twelve small `AbilityEffect` bricks applied in a fixed order. That is a scaffold,
never the real mechanic, and the tags are a categorisation rather than logic. Scripts still
carrying `# @unimplemented` on their first line are in that state.

Effects never touch combat state directly. Everything goes through **`EncounterContext`**,
which is where the damage modifiers, the mitigation and immunity rules, the redirection and
the logging live — written once there rather than 111 times over. It is one class in three
files, each extending the one before: `encounter_context_base.gd` (what an effect is given,
and the questions it may ask — sides, damage tiers, weaknesses), `encounter_context_status.gd`
(weaknesses, immunities and locks it may set), then `encounter_context.gd` (damage, reactions,
everything else).

Talents are the other half, and they work differently: an ability runs at one point, a
talent REACTS to events scattered through the loop. Hence `TalentScript`'s set of hooks —
encounter start and end, a resolved Talk, a single-use ability spent, the menu being built —
of which each talent overrides only what concerns it.

Some abilities react too, within a window. An ability such as Victimism ("any rival that Talks
before the end of the turn takes damage") calls `ctx.watch_reactions()` from its `execute`, and
for as long as it asked it is handed every `EncounterEvent` — an action resolved, with the
damage it dealt, or an individual damaged — through its `react(ctx, event)`. The window is a
timed effect like the others, so it ends on the same rule. The manager sends the first kind
after each turn, `EncounterContext.deal_damage` the second; what a reaction does is announced
through `EncounterManager.reaction_noted`, and a reaction's own damage does not set off further
reactions.

**Whom an ability is aimed at is declared by its script**, not guessed from its tags:
`AbilityScript.targeting()` says whether the player picks nobody (the ability finds its own
targets, like Sneak Attack's last rival in the order), a rival, a member of the team, a teammate
only, anyone else, or anyone; `target_count()` asks for several picks (Thermal Beam's three, made
one at a time, Back undoing one), and `can_target()` rules some of them out for a while
(Self-Denial) or for good (Halo Effect, Docking). When the picks are not all alike, or only the
player makes them, `picks()` lists them one by one (Gaslighting, Dark Gambit); the automatic agents
name one target at most and the ability finds the others. `EncounterManager.candidate_targets` reads it for the menu and
for the automatic agents alike, and `targeting_check.gd` fails on an implemented script that does
not declare it. Only the scaffold of an unimplemented ability still guesses from the tags.

**What else the sheet leaves to the user is listed by `AbilityScript.choices()`** — a weakness, a
place in next turn's order, what to ask of a rival — with the helpers of `ability_choices.gd`. The
menu asks for it after the targets and puts it in `EncounterAction.choice`; with none (a rival, an
agent, a check) the ability takes one itself. "Randomly preselected" options come from a seed of
their own for each ability, user and round, so opening a list again neither redraws them nor moves
the encounter's dice. `player_choices_check.gd` presses all of them.

**A Variable ability's energy is its user's current weakness**, read when it is played
(`EncounterManager.ability_energy`); a Random one takes the round's energy, drawn once for
everyone. A user with no weakness plays a random energy of its own, drawn for each individual and
again every round, on dice apart from the encounter's.

More pieces let the other abilities say what the doc says:

- **A history.** `EncounterManager.history` (`encounter_history.gd`, handed to every context as
  `ctx.history`) records each resolved round-turn — who, what, whom, the damage, the weakness
  exposed — each real DEN loss, and each recovery or object given to someone else. "Usable only
  if…" abilities override `AbilityScript.is_usable(ctx)`; `EncounterManager.can_play` applies
  it, so the menu greys them out and `AutoAgent` leaves them alone.
- **Who sees what.** `EncounterManager.sight` (`encounter_sight.gd`, handed to every context as
  `ctx.sight`) answers, for one side or the other, whether it sees the turn order and someone's DEN,
  ETH or weakness. `ctx.hide_weakness` and `ctx.hide_den` hide the target's from the user's rivals;
  `ctx.request_ui` starts one of the three abilities that trouble sight or the screen, until the
  encounter ends or someone Meditates. The screen reads it for the players, `rival_tactics.gd` for
  the rivals.
- **Recurring effects.** `AbilityScript.recur(ctx)` runs at the start of each of its bearer's
  turns, and `on_meditated(ctx)` lets the bearer shake it off by Meditating (Self-Denial).
- **How long an effect lasts.** Every timed effect on an `EncounterIndividual` counts either rounds
  (`THIS_TURN`, `THIS_TURN_AND_NEXT`, ended by `Recurring.end_round` once everyone has played) or the
  turns of the individual it is anchored to (`UNTIL_NEXT_TURN`). Weaknesses default to the first, the
  rest to the second, anchored to the user. An effect that only starts next turn calls
  `OneOffs.at_next_turn` and is written in `AbilityScript.next_turn(ctx, kept)`, run as the next
  round begins (Business Card).
- **Weights on rival choices.** `EncounterIndividual.action_weights` raises the chance that a
  rival Talks or Meditates, on the usual timers; `AutoAgent` draws for it from the encounter's
  rng, before the rival's usual choice.
- **Rival decisions.** `AutoAgent` has a rival Talk on its variety's chance, otherwise draws
  among its scored options (`agents/rival_tactics.gd`, figures in `balance.tres`). Every draw
  comes from the encounter's rng, so a seed still replays an encounter exactly. Player
  characters played headless keep the first usable offensive ability on the first target.
- **Moods** (`scripts/moods/mood.gd`). Each rival has a mood on two axes, listening and drive, and
  the adjective they make ("hostile", "curious"...) is what decisions read. It lives on
  `rival_member.gd` on the map and the encounter changes that same object, so it outlasts the
  encounter; the look of the duo is a separate layer of it (`Mood.see`). What happens in an
  encounter is a named event (`EncounterIndividual.feel`), whose effect on each axis is a line of
  `mood_events` in `balance.tres`, once per round at most. The individual feels its own loss of DEN,
  `EncounterContext` what an ability does, `encounter_moods.gd` the rest. The mood multiplies a
  rival's chance of opening a dialogue, and weights its other choices (`RivalTactics.mood_weight`).
  Players never see it; the debug view writes it under each rival's cell.
- **Dialogues** (`encounter_dialogues.gd`, data in `data/dialogues/`). Talk is a coroutine: the
  dialogue is held within the turn of whoever opened it, and a player character answers. The format
  is determined (`formats`: the mood's, the one that meets the species' need first, a trial first
  for an appearance the rival shuns); only the content is drawn, on `_dialogue_rng`. A provocation is
  a tone, not a format (`DialogueData.provocative`): for an appearance the rival shuns, `choose` takes
  a provocative dialogue of any format before that trial, and it never takes one otherwise. The manager
  knows neither the data nor the screen: `dialogue_provider` gives the dialogues written for a
  species and `dialogue_runner` shows one step (`dialogue_step.gd`) and returns the answer, as
  `qte_runner` does. Without either, or with nothing written that fits, `choose` says null and the
  Talk is settled on the Talker chance, with the same draw as before. A step never says how an answer
  will be taken. `look_of` is the one place that says what a player character looks like.
- **Next-turn modifiers.** A free ability, a Talk that yields as much as an Examine, damage that
  steps up a tier, a Talk that yields less, a Meditate that is stronger (Catatonia). `ifp_earned` carries a fifth argument,
  `yield_factor`, which `GameSession.award_ifp` applies with `scale_amount`: up when the factor is
  above 1, down below.
- **The yield of an Examine.** `EncounterManager.examine_factor` is the factor on an Examine's IFP:
  the examiner's info bonus points (`EncounterIndividual.examine_bonus_points`, timed like the
  other modifiers, each source on its own timer; Priming, Catatonia), plus the points an ability puts on one Examine (Halo
  Effect, through `ctx.examines`, carried out by the manager when the effect is over), turned into
  a factor by `examine_yield.gd` and multiplied by its talents' `modify_examine_info`.
- **A QTE behind Slick Merchant's Run Away.** `qte.gd` holds the pure rules (a marker sweeping a
  bar, a zone, a press and a time limit, figures in `balance.tres`); `_resolve_flee` asks
  `EncounterManager.qte_runner` for a verdict when the bearer's talent says `flee_needs_qte` and
  the bearer is a player character. The runner is a bridge, like `object_provider`: the encounter
  screen sets one that shows `encounter_qte_overlay.gd`, and where it is invalid, as in every
  check, the QTE is skipped and passed.
- **The Coal Vetch in an encounter.** A rival individual (`is_coal_vetch_agent`), called in by
  repeated Examines of one rival, a first Use Ability or Steal's risk (`called_in`), or met on
  the map and there from the start. The calls have their own dice (`_vetch_rng`), so an encounter
  replays the same whether an agent could come or not. While one is there
  (`EncounterManager.coal_vetch_present`), Steal can fail and no other comes.
- **What an individual may do** (`action_rules.gd`). Restrictions ("can only use Meditate"), bans
  ("can no longer use Examine") and lost actions are rules on the individual
  (`EncounterIndividual.action_rules`), timed like its other effects, or for the encounter, or
  until it Meditates. `EncounterManager.can_play`, `action_allowed` and `kind_allowed` read them,
  so the menu greys what they forbid (with the "…" on top when nothing is left), `AutoAgent` and
  disarray never pick it, and `_take_turn` refuses a forbidden action submitted anyway: the turn
  is lost. A lost action is drawn as the individual's next turn begins, among the kinds it could
  play, and banned for that turn. A forced Talk is played at the start of the turn without asking
  the agent, aimed at whoever forced it, and outranks the rules.
- **The examined rival's reaction.** After a player character's Examine, the rival may be set to
  react (`BaseActions.examine_reaction`). It does so on its next turn, in place of the action its
  agent would choose (`BaseActions.reaction_action`, asked first by `_take_turn`): a Talk to the
  examiner or an ability on it. Never at once, which would give it two turns in a row. It has
  its own dice (`_reaction_rng`), so an encounter where nobody Examines replays as before.

Some rules are static helpers in `effects/` (`action_weights.gd`, `damage_rules.gd`,
`next_turn_modifiers.gd`, `one_off_rules.gd`) rather than methods of the context, from when the context had no room left
for them. Meditate, Talk and Examine are resolved in `encounter_base_actions.gd`, beside
`encounter_objects.gd` and `encounter_afflictions.gd`: static functions on the manager handed
in, which keep the manager itself to the loop.

## Exploration: a logical grid, and mechanisms that register themselves

The dungeon is a **logical grid** and it is the source of truth — floor tiles, walls, holes,
occupants, edges. Nothing is decided by raycasting. `DungeonManager` holds it, in three parts:

- the **layout** (`dungeon_layout.gd`, `dungeon_manager.layout`) is what level design lays down
  and the game does not change: floor, holes, pits, the walls (declared, or implied by the grid),
  the entrance and the exits. A real dungeon fills it from its map files through
  `dungeon_loader.gd`, and the validator checks the same files first
  ([dungeon-tooling.md](dungeon-tooling.md)); what level design placed by hand over it in the
  Godot editor is that dungeon's `level.tscn`, laid on by `dungeon_dressing.gd`;
- the **tile searches** (`tile_search.gd`, `dungeon_manager.tile_search`) answer "a free tile
  near here", "what can be reached on foot", "a random tile to teleport to", and "make room
  here" (`push_group_aside`, which moves rivals through the manager's own `release`/`reserve`);
- the manager itself keeps what happens on the layout: who occupies which tile, the mechanisms
  registered on tiles and edges, and the turn.

The two collaborators and `safe_areas` follow one pattern — a `RefCounted` that is handed the
manager, held as a member — rather than a growing list of methods on the manager, which
`gdlintrc`'s ceiling on public methods holds in check.

A mechanism is a `Node3D` sitting on one tile that registers itself with the manager, the
same way rivals do. The base is `mechanisms/dungeon_mechanism.gd`, and the hooks are
`blocks_walk()`, `on_enter(who)`, `on_turn(turn)`, `on_tile_actions(who)`,
`on_adjacent_actions(who, facing)`, and for a second visit `save_state()`, `restore_state()` and
`reset_between_visits()` (see *Dungeon state between visits*, below). Thirteen mechanisms exist on
that base: traps, gates, chests, crumbly ground, litter, refresh crystals, the dieverting
die, cracked walls, examinable decor, narrow bridges, stairs, lifts, guardrails. Gates come
in four kinds, the fourth being the teleport gate, and lifts can be linked so that stepping
onto one moves the others. A narrow bridge runs along its `axis` and is crossed that way only:
`is_edge_blocked` closes its sides, for the player, the rivals and every search alike.

**Safe areas** are not a mechanism but a declaration: level design marks tiles in
`dungeon_manager.safe_areas` (`safe_areas.gd`), rivals never enter them, and
`safe_areas.violations()` reports a hazard (`is_hazard()`), an unrailed ledge or a spawn point
left inside one. With linked lifts and teleport gates they are the design doc's three
safeguards for an area reached by lift.

Two details that are easy to get wrong:

- Doors and guardrails sit on the **edge between two tiles**, not on a tile. They block
  crossing without costing a tile or filling the space behind them.
- A wall block can be the floor of the storey above it, so no slab is drawn on top of one.
  A map file declares its walls and holes, and the validator reports an empty cell it leaves to be
  guessed (`WALL_NOT_DRAWN`). A scenario built in code leaves its outline to `derive_wall_tiles`.

**Water** is a layout declaration too (`mark_water`, `set_emerge_tile`, and
`set_emerge_tile_of` for a body of water with a way out of its own). Nobody walks into it on
purpose: a chosen step into water at the same level is blocked like a wall, with no fall and no
turn. Falling in is the only way — off a ledge or a narrow bridge, or by a step deflected into
it under disarray — and a fall ends in water like on a floor: normal fall damage for the height
(a plank laid at the water's own level is height 0), none for the water, and then the faller comes
back up on that water's emerge tile (`DungeonManager.emerge_destination`, the nearest free tile when it is
occupied), where that tile's mechanisms and the turn resolve. For the rivals, which the design
doc does not cover, the conservative reading holds: they never step or jump into water on purpose
(a deflected step into it is a bump, `_open_drop_edge` skips an edge over water, and
`push_group_aside` never pushes a group into it); one that falls in anyway — off a plank by its own
balance test, or two rivals meeting on one — comes back up the same way, under the same
occupancy rule.

**The Coal Vetch in a dungeon** is `coal_vetch.gd`, held by the exploration scene when the
dungeon lists arrivals (`DungeonConfig.coal_vetch_arrivals`, each a tile and a turn). On a turn
it brings an agent (`coal_vetch_agent.gd`, a `RivalBehavior` that decides differently) in; the
agent registers as a rival, so it occupies a tile and takes its turn, but `DungeonManager.rivals()`
leaves it out (`agents()` has them). Meeting it opens an encounter like any group: its one member is
drawn on arrival by `encounter_coal_vetch.gd`'s `make_agent`, and its state says it is an agent.
Its path is `TileSearch.shortest_path`, across floors by staircase. The corruptible agent is a
mechanism (`mechanisms/corruptible_agent.gd`) that asks the director to `pay`.

Drawing is separate: `DungeonRenderer` turns the grid into meshes and reads the dungeon only
through its public API, so anything the drawing needs, the model has to name.

**What a rival group does** is decided by its conduct (`rival_conduct.gd`, held by
`rival_behavior.gd`): an activity until it notices the duo (wandering, sedentary, patrol, lookout,
sleeper), a reaction once it has (pursuit, disregard, approach, flight, guard, shadowing). Level
design sets both, on the dungeon or on a placed group. The conduct only says which way to step and
whether contact would open an encounter; the rival does the walking, so bridges, gates, stairs and
disarray stay in one place. The group's mood, the average of its members', is read each turn, and
overrides a reaction it does not go with (`scripts/moods/reactions.gd`, the doc's table). The
dungeon validator and `data_integrity_check` refuse such a pair on a placed group. The Coal Vetch's
agents on the map extend the rival and ignore all of this.

## The seam between the two

**A silhouette on the map is a GROUP, not an individual.** `RivalBehavior` carries its
`members` (`rival_member.gd`), each with its own variety, DEN and ETH; on the map the group
moves and decides as one. A rival placed with only `species_id` and `max_den` is a group of
one, which is what hand-built scenarios rely on.

**Going in**, exploration hands the encounter every member with its current state, so damage
taken on the map — a fall, poison — is still there. **Coming back**, the encounter hands exploration
a report, one entry per member (`EncounterManager.rival_report`), and the group takes it:
dissolved members are gone, the others keep the DEN and ETH they came out with. A member can be
its species' **Forlorn** variant (`RivalMember.forlorn`, rolled by `RivalSpawner`): the flag rides
in the member's state, becomes `EncounterIndividual.is_forlorn` (larger DEN and ETH, and the
species' Forlorn ability, which an ordinary rival lacks), and is what `ifp_earned` announces.

**The encounter reaches the dungeon through narrow handles, never a reference to it.**
`EncounterManager.map_reveal` is a callable handed in the way `object_provider` is, set by
`TransitionManager.open_encounter`; Trick to Reveal calls it after an effective dialogue, and
exploration answers by revealing the closest hidden chest or trap. The other direction is
Static Camouflage: `DungeonManager.scouting` (`scouting.gd`) shows 2 to 4 of the map's groups
one at a time and swaps the exploration menu for "take this group on" / "keep waiting"; a group
holding a Forlorn member is likelier to be among those shown, and is shown as such. Some of the
groups shown may be **unknown** ones (`Scouting.UnseenGroup`): a makeup and nothing else, holding
a species the encyclopaedia knows nothing of, likelier next to litter. Only taking one on puts it
on the map, through `RivalSpawner`, as an ordinary group.

What the player can see lives in `DungeonManager.sight` (`dungeon_sight.gd`), a model with no
drawing of its own: darkness (the config flag, or PSY above 40), lit areas, which rivals are
seen or heard, and Meditate's two-move reveal (Meditate is a turn of its own, not counted). `advance_turn` ends by asking it to hide or show
the rivals (`refresh_sight`) and post the cue for a newly audible one. The drawing is
`dungeon_darkness.gd`, a node the renderer attaches: while the dungeon is dark it asks
`tile_visible` for every mesh under the dungeon each frame and paints the unseen ones black, with
a material overlay that leaves the mechanisms' own materials alone. A new visual needs nothing
as long as it is a child of the dungeon or of a mechanism.

An encounter no longer ends only when a side is dissolved. An individual can **leave**:
`EncounterManager.withdraw` takes it out of its side and of the turn order, so no targeting
rule, talent or ability has to know about departures. Whatever the way out — Run Away, a
smoke bomb, Ghosting, Opening up Closing — one individual leaves, and its side carries on
without it. `pacify` is the way out of a rival a dialogue satisfied (`Dialogues.settle`), or
that is given afterwards what it asked for; the debug view's F2 calls it too. The
outcomes follow: `victory` (every rival dissolved, the only one the FDE counter rewards),
`defeat`, `fled`, `pacified`, `rivals_fled`, `timeout`.

When the duo has fled, it lands 3 to 5 walkable steps away, never on a trap or a rival, and the rivals still in the
encounter stay on their tile. (A "50 % chance the rival disappears" was dropped: it looked
exactly like the whole group being devitalised.) A group still on the map after any encounter rests a few turns, or it would open the
next one straight away. The figures are in `data/balance.tres`.

Decisions taken where the design doc is silent, to revisit when it speaks:

- damage on the map reaches **every** member in full, and whether to jump after the player is
  weighed on the **weakest** member;
- a **pacified** rival leaves its group on the map;
- the rest after an encounter, and its length.

**Groups appear by the dungeon's rules**, in `DungeonConfig`: S spawn points, P groups on first
entry, N more every T turns, each composed at random X % of the time and picked from special
compositions otherwise, plus fixed groups on their own tiles. `rival_spawner.gd` applies them.
Only the first visit has the initial spawns; waves resume on every visit.

## Leaving, the world map, and coming back

**Exits.** Standing on an exit, the action menu offers to leave (`UI_ACTION_LEAVE`), and
`DungeonManager.request_exit` hands it to `exploration.gd`. The entrance is an exit and unlocks
nothing; the dungeon's `side_exits` unlock their own lists, and every other exit is a main one,
unlocking `DungeonConfig.unlocks` (`GameSession.unlocked_dungeons`, saved). A devitalised duo
leaves the same way, unlocking nothing. Leaving goes to the world map, or to the scenario picker
for a test scenario, which keeps and unlocks nothing.

**The world map** (`scripts/ui/world_map.gd`) is the doc's "mostly a menu": the dungeons with
`on_world_map` (test scenarios' first, then the real ones), locked ones greyed, bonus ones hidden
until unlocked, and under each open dungeon the opened paths out of it. A dungeon is built by the
test scenario whose `ScenarioData.dungeon` it is, with the session kept
(`dev_scenarios.gd`, `build`), or else from its map files (below); `GameSession.current_dungeon`
says which. `dungeon_catalog.gd` lists them. The game never preloads anything from `scripts/dev/`
or `scenes/dev/`: `dev_scenarios.gd` loads the scenarios by path, where they exist, and
`dev_boundary_check` keeps it so.

**Title screen and pause.** Boot leads to `scenes/ui/title_screen.tscn`: Continue loads the
autosave, Load opens the slots, New game starts one with the picker's duo, and a dev entry reaches the
scenario picker. The
`pause` key (Escape) or a MENU button opens `pause_menu.gd` through `TransitionManager.open_pause`,
over the map or the encounter, which stop beneath it as they do under the encyclopaedia.

**The save slots.** `SaveSystem` writes one file per slot: three in the `shared` group, three in the
`separate` one, and the autosave, written on every exit from a dungeon. `GameSession.save_group` says
which group the game being played belongs to, or "" while it is in neither. The games of the shared
group read and write one encyclopaedia, in a file of its own (`shared_encyclopaedia_path`), a copy of
which stays in each slot. `save_slots_screen.gd` shows the seven, to load from the title screen or to
save from the world map, and lines the autosave up with its game's group. `save_slots_check` covers it.

**The screens over the game.** The encyclopaedia, Objects, Settings, the team view and the
dungeon map open full screen through one door, `TransitionManager.open_screen`: one at a time,
over what is on screen, which pauses beneath until the screen emits `closed`. The four plain ones
inherit `scripts/ui/menu_screen.gd` (background, title, body, hint, cancel to close). A screen
chosen from a pause entry goes back to the pause on closing, the cursor on that entry; the
encyclopaedia, reached from anywhere, goes back to the game.
- `objects_screen.gd`, from the pause while exploring: the inventory, Use on what exploration can
  use. It goes through `ExplorationObjects.try_use`, the action menu's own way, which holds the
  PSY-40 poison refusal.
- `settings_screen.gd`, from the title screen and the pause: language, master volume, mouse look
  factor, fullscreen. The values live in `game_settings.gd` (static), in `user://settings.cfg`
  apart from the save, read and applied by the boot scene; the mouse look reads its factor on
  every motion.
- `team_screen.gd` (pause entry, physical T) and `dungeon_map_screen.gd` (pause entry, physical C)
  while exploring. The map is the mini-map's own drawing (`exploration_minimap.gd`, `fit_to_frame`),
  so it follows the same visibility rules. Both are `poison_gated`: above PSY 40 a poisoned player
  gets the warning instead, through `GameSession.psy_forbids_while_poisoned`, like the
  encyclopaedia.

`screenshot.tscn` takes `menu:<pause|objects|settings|team|map>` as its view to capture one.

**Dungeon state between visits** (`dungeon_state.gd`), into `GameSession.dungeon_states`, as JSON.
`capture` on leaving, `restore` over the freshly built dungeon on the next visit, before anything
is drawn. Kept: rival groups where they stood, members and all (one left on the entrance moves
next to it); opened chests, chests dropped during the visit, sprung and revealed traps (a
rearming trap rearms but stays seen, per the doc's UI page), gates paid or meditated open,
recycled litter, a consumed dieverting, lit tiles; and examinable decor, minus the examined
pieces, each replaced by one of its type on a free `decor_spot`. A mechanism is found again by its
script, tile and edge. Everything else is built afresh: elevators, cycling gates, crystals and
dug ground rearm, as `reset_between_visits` already said. The state also counts the visits (`visits`), keeps the traps
drawn at entry (`drawn_traps`) and whether the traps, the decor and the initial rival spawns have
happened yet, and the Coal Vetch's bribe count (`vetch_bribes`): its price goes on rising, while its
arrivals start over each visit, "staying too long" being counted from the start of the visit.

**Entering a dungeon from its map files.** A world-map dungeon with no test scenario is built by
`DungeonLoader.build(id, dm, true)`, keeping the session, and the world map lists it once its
`DungeonConfig` has `on_world_map` (the frozen lake is the first). The plan stays on the manager
(`DungeonManager.plan`), and three things read it as the scene starts:

- `dungeon_entry.gd`, the `[spawn_at_entry]` and `[conditions]` of `rules.cfg`: traps drawn on the
  first visit, examinable decor from the visit the conditions allow, on free reachable floor (never
  the entrance, an exit, a safe area, a placement, a staircase's ends, water's way out); and whether
  rivals may spawn, read live each turn (`rivals_require_item`). The initial spawns happen at the
  first entry where rivals are allowed (`visit.populated`), waves whenever they are.
- `dungeon_events.gd`, the `event_area` zones and the `[event.<id>]` sections: an event happens
  once per game, on the Nth step after the step that first entered its area (a step changes tile;
  turning on the spot does not count), gives its key item and shows its message on the HUD banner.
  One that would give an item already held does not happen.
- the dungeon's `DungeonConfig`, completed from the map by the loader (see data-model.md).

`DungeonManager.visit` carries the visit number and what has been drawn so far;
`DungeonState.visit_record` makes it from the saved state.

## The encyclopaedia screens

A grid of icons, one per species, and a read-only page behind each (`scripts/ui/encyclopaedia_*`,
scene `scenes/ui/encyclopaedia.tscn`). The split follows the rest of the project: the rules live
in a script with no node, `encyclopaedia_grid_logic.gd` — wrapping off one side of the grid,
the selector never resting on an undiscovered species (it goes to the closest one, ties toward
down then right), the start position, and the icon state for a page's IFP — and
`encyclopaedia_grid_check` drives it headless. The views only draw.

The page view reads one thing, `encyclopaedia_page_source.gd`, never `SpeciesData` or
`GameSession` directly. That is the seam for the fragment model: `unlocked_abilities()` (none
today, deliberately not derived from IFP) and `completion_percent()` (the IFP today) are what it
replaces, and `icon_state()` is where "full colour needs the correct assembly" will land.
`encyclopaedia_recent.gd`, started from the boot scene, remembers the last species to gain
information, where the selector starts. Until the title and pause screens exist the screen is
reached from the dev scenario picker, which also offers a deterministic sample of progress
(`scripts/dev/encyclopaedia_sample.gd`). `encyclopaedia_shot.tscn` writes a PNG of the grid or a
page.

## The encyclopaedia's assembly desk

`scripts/encyclopaedia/puzzle_*.gd` is the logic of "Page Assembly / Fragment Manipulation" and
nothing else: no view, no signal, no `GameSession`. A view calls the desk and reads what comes
back.

- `puzzle_desk.gd` — the desk. Two areas: the new fragment area (inert) and the manipulation
  area, a grid of `desk_size` tiles. Fragments are squares of `fragment_size` tiles (at least
  4). Requests: `place(id, tile)`, `move(id, direction)` (one tile, orthogonal), `rotate_fragment(id,
  clockwise)`, `return_to_new_area(id)`, `tick_handling(id, seconds)`. Queries: `fragment(id)`,
  `group_of(id)`, `completion()`, `complete`.
- `puzzle_results.gd` — `MoveResult` (accepted, or why `blocked`; its `snaps`) and `SnapResult`
  (`reason` OK / PARASITIC / MISMATCH / HOLE, the two fragments, what was removed, damaged or
  destroyed, `pushed_back`, `completed`). A view shows a notice on HOLE, as the doc suggests.
- `puzzle_edges.gd` — the side-shape model: a side is a 6-bit profile, and two sides fit when one
  is the negative of the other. `generate(cols, rows, rng)` draws a page's sides, seedable.
- `puzzle_fragment.gd` — a fragment's state.

**Fragment ids are opaque.** Anything usable as a Dictionary key (an int, a `StringName`) will
do; the desk never inspects one. What the desk needs from the page model, per fragment:

1. an `id`;
2. whether it is correct, and if so its `page_cell` (`Vector2i`, in fragments, where it belongs
   on the page); a parasite has none;
3. its four sides as drawn on the page, a `PackedInt32Array` ordered north, east, south, west,
   with neighbouring cells given complementary sides (`Edges.generate` does this; a stored page
   would keep the result, or its seed).

They are handed over with `add_correct(id, page_cell, edges)` and `add_parasite(id, edges)`,
which put the fragment in the new fragment area. In return the desk reports, by id, what became
of each one: removed (parasite), damaged, destroyed (the IFP is to be obtained again, and
`add_correct` with the same id brings it back undamaged), and `completion()`. The per-species
page state persists `damaged`, `stain` and the position of each fragment if it wants them kept;
the desk holds nothing across sessions. The placeholders (`puzzle_destroy_chance`,
`puzzle_stain_rate`, `puzzle_stain_max`) are in `data/balance.tres`.

Rules the doc leaves open, and which are ours: a snap is looked for among the moved group's
fragments against all others, needs the gap between facing sides below 2 tiles and the offset
along the side below 2 tiles, and brings the group flush and aligned; a request sets off at most
one snap; "pushed back" restores the position (and rotation, and area) from before the request;
a HOLE is a target that is out of the desk, over a third fragment, or enclosing an empty cell.
With `wrap_edges` (the assembly screen sets it), a move that would leave the desk sends the
whole group across to the opposite edge, flush against it, in one go; refused if something lies
there, or if the group is as wide as the desk. Turns still stop at the edges.

## The assembly screen

`scenes/ui/encyclopaedia_assembly.tscn` is the view over the desk and over `GameSession`'s model. It
is a scene of its own, not tied to the encyclopaedia screen: set `species_id` (and `forlorn`),
instance it over anything, and it emits `closed`. The encyclopaedia screen opens it with Accept on a
page that has fragments. Same split as everywhere:

- `encyclopaedia_assembly_logic.gd` — the decisions, headless: opening a page (the saved layout, or
  a fresh desk, reconciled with the model's counts), selection and the grid, where a fragment from
  the new fragment area enters the desk, the cursor (hopping by direction, cycling), the report to
  the session (`report_to`: destroyed, vanished parasites, arranged count, completion, in that
  order), the layout saved in `puzzle_state`, tiles to pixels, the new area's slot layout.
  `encyclopaedia_assembly_check` drives it, the real `GameSession` included.
- `encyclopaedia_assembly_screen.gd` — layout, input (with key repeat), tweens, notices. The new
  fragment area is two columns, one on each side of the desk, fragments taking a side each in
  turn, each keeping its slot while others leave (`new_area_slots`). The area keeps its size until
  the page is next opened, holes and all: opening it is what closes the gaps, and an area opened
  empty is not drawn, the desk taking the whole width. The cursor stops once per group, and picking up any
  of its pieces picks up the group. The desk's edges can be crossed (`wrap_edges`): a move off one
  brings the whole group in by the opposite edge, flush, and its drawing jumps rather than glides
  across. A held arrow stops repeating once a request is refused or pushed back, so a piece is
  knocked back once per contact, by `KICK_TILES`; a shake always ends on the fragment's `rest`
  position, never where a previous animation was caught (`assembly_recoil_check`).
- `encyclopaedia_assembly_fragment.gd` and `encyclopaedia_assembly_art.gd` — a fragment's drawing:
  the outline from the side profiles, stain, cracks. The pictures are TEST art in
  `assets/encyclopaedia/`, drawn by `tools/generate_test_art.py`: each page is a strip of an
  abstract picture (its parasites another strip), and a quiet lattice lies behind the desk. Both
  stand in for the species' own illustrations; without the files the procedural picture of old
  comes back.
- `scenes/dev/encyclopaedia_assembly_shot.tscn` — PNGs of the initial, manipulating, damaged and
  completed states, seeded.

Fragment ids: the 33 true ones are 0 to 32 (page cell = `id % 3, id / 3`), parasites are numbered
from 100 and never reused. Sides come from a seed kept in the state. Sounds are a hook only
(`sound_requested`). Controls are input actions: the built-in `ui_*` for moving and picking up, and
`assembly_rotate_left`, `assembly_rotate_right`, `assembly_stash` in `project.godot`.

`puzzle_state` holds `version`, `seed`, `opens`, `next_parasite`, `complete`, each fragment's
`id`, `area`, `x`, `y`, `rot`, `damaged`, `stain`, and the bonds. `GameSession.puzzle_state()` and
`set_puzzle_state()` are its accessors. The desk gained `bond_pairs`, `restore_fragment`,
`restore_bond` and `know_correct` for this; its rules did not change.

## The encyclopaedia: a model with no screen

`scripts/encyclopaedia/encyclopaedia_model.gd` holds the state, preloaded by `GameSession`
(`GameSession.encyclopaedia`) so that it can be unit-tested with no autoload. Per species there
are two pages, the main one and the Forlorn one, each with its own percentage:

- **IFP and fragments.** Every 3 IFP form one true fragment and one parasitic one; a page holds
  33 true fragments, so IFP stop at 99. The last percent comes only from `mark_page_assembled`,
  which the puzzle calls and which refuses unless 99 % and all 33 fragments are reported arranged.
- **Abilities.** The puzzle reports how many true fragments are correctly arranged
  (`set_arranged_fragments`); 15 reveals the first ability, 30 the second, and 15 on the Forlorn
  page reveals `forlorn_ability`. A revealed ability is stored as a tier and never taken back,
  even when fragments are later destroyed.
- **Who sees what.** `data/` lists a species' gated abilities among its origin abilities too, so
  a player character's list is `GameSession.usable_abilities(species)`: native abilities minus
  the gated ones, plus those revealed. A rival keeps all of its own. Both the encounter
  individual and the exploration catalogue read it.
- **The starting duo** is granted by the setters of `main_character` and `teammate`: 15
  arranged fragments (so 45 IFP) of each character's own species, 30 for two of one species.
- **Forlorn IFP** go to the Forlorn page once the species' main page is complete, and to the main
  page as an ordinary rival's before that (`award_ifp`).

The model does not know geometry: the puzzle owns where fragments lie and may park its layout in
a page's `puzzle_state`, which is saved untouched. `encyclopaedia_model_check` covers the lot.

## How the project tests itself

There is no test framework. Each check is a Godot scene under `scenes/dev/` whose script
asserts, prints `OK`/`FAIL` per assertion, and exits non-zero on any failure.

They are run as the **main scene**, never through `--script`: in that mode autoloads are not
registered, so scenes load *without their scripts, silently*. `tools/run_checks.sh` runs
them all, and treats three things as failure — a non-zero exit, a `push_error` on the output
even with exit 0, and a timeout, which is what a check whose script fails to compile looks
like from outside.

The encounter checks lean on one property in particular: the same seed produces the same
result, round count and encounter log. That single assertion is what makes it safe to refactor
the loop at all.
