# Dungeon tooling: format, validator, editor

How a dungeon is authored, checked, looked at, edited and played. It follows the order the rest of
the project was prepared in: a net before a refactor, a format before an editor, a validator
before either is trusted. *Status* says what is built; *Still open* what is not.

## Where things started

- A dungeon's **layout** is `dungeon_layout.gd`: floor, holes, pits, walls, entrance, exits.
  It used to be filled tile by tile by code only, one builder per test scenario in
  `scenario_catalog.gd`; a dungeon is now data, loaded by `dungeon_loader.gd`.
- What sits **on** the layout (traps, gates, chests, stairs, lifts, bridges, decor…) is
  instantiated with `mechanism_placer.gd`'s `place(dm, Script, tile, props)`, by the scenarios and
  by the loader alike.
- The **rules** of a dungeon (spawns, species, rarity) are a `DungeonConfig` `.tres`, checked by
  `data_integrity_check` and `geometry_check`; a dungeon's `rules.cfg` carries what the map files
  add.
- The **level-design rules** from the design doc were checked almost nowhere (stairs lead to
  floor and nothing sits above them, a narrow bridge spans a drop and leaves a way back, no
  bottomless hole, safe areas hold no hazard): the validator checks them on every dungeon file.

## How dungeons are authored, and the format

The workflow decides the format. Level design draws **one 2D map per storey**, with notes on
many of the tiles; those maps are handed to Claude, who turns them into a dungeon; the result
is then adjusted by hand in a text editor or in the dev editor's GUI. So the file is mostly
*written by Claude and read by humans*, and what matters is that a person can open it,
understand it, and fix a tile.

Constraints from that: plain text, readable in a diff, no editor needed, no size limit
(a dungeon has none in theory, so nothing may assume one), and one storey per file so that
the maps handed over map one to one onto the files.

**The format** (built: `scripts/dungeon/`) — a folder per dungeon, one `.map` file per
storey, and an optional `rules.cfg` for what concerns the dungeon as a whole:

```
data/dungeons/<slug>/floor_-1.map      # y = -1 … floor_0.map, floor_1.map
data/dungeons/<slug>/rules.cfg         # entry rules, events, Coal Vetch turns, water, waivers
data/dungeons/<slug>.tres              # a DungeonConfig: species, limits, world map
```

```
[floor]
y = 0

[grid]            # x to the right, z downwards; the top-left character is tile (0, 0)
#########
#E..i~..#
#..^.....#
#########

[legend]          # every character beyond  . i ~ # _ : E X  and space
^ = stairs dir=up face=N

[tiles]           # one tile, by cell name (as in the viewer), x,z or x,y,z
D2 note="the rival waits here" tags=unreachable_ok
H2 chest trapped=true asset=res://assets/props/old_chest.glb
E3 gate type=automated edge=N

[zones]           # named areas, shared across storeys by name
hall tags=safe,no_teleport rect=B2:D3
```

`.` floor, `i` ice (floor), `~` water, `#` a wall, `_` or space empty, `:` a hole, `E` the
entrance, `X` an exit. An empty cell beside floor is a ledge when there is floor or water below;
with nothing below, the game makes a wall of it, and the validator asks for a `#` or a `:`
(`WALL_NOT_DRAWN`, a warning). A kind's properties are typed and checked
(`scripts/dungeon/dungeon_kinds.gd` is the table; N is up the page for directions).

Examinable decor **hangs on a wall**: `G14 decor type=gooey_marks wall=S` is listed on the floor
tile in front of the wall and names the side the wall is on; it is examined from that tile, facing
the wall. Listed on the wall tile itself it would stop the wall from being drawn (a tile carrying a
mechanism draws itself), so the validator refuses that (`DECOR_ON_WALL`), and a `wall=` side with
no plain wall behind it (`DECOR_WALL_MISSING`). The decor drawn at entry hangs on walls too.

A gate that opens on its own (`type=automated` or `teleport`) follows the cycle `closed, closed,
open`, one state per turn, unless it has its own: `gate type=automated edge=N
pattern=closed,open,open`. Starting the list elsewhere (`open,closed,closed`) is how two gates are put
out of step. Any other word, or a gate that would never open, is refused (`GATE_BAD_PATTERN`).

Water is never walked into on purpose; falling into it (off a bridge, or from a floor above)
ends on the tile `rules.cfg` names for that body of water: its own in `[water] emerge_from`, or the
default, `[water] emerge = "F25@0"`. A body is the water tiles that touch by a side, under planks
included (`water_bodies.gd`). Stairs are one tile per storey
they touch: the lower storey's tile climbs, the upper storey's descends; a long flight is a
ramp of floor and then one stairs tile.

**Special cases have a place in the format from the start**, and none needs code:

- a **specific visual** is `asset=res://…` on any placement or annotated tile, and the validator
  checks that it exists;
- a **specific rule** is a **tag** on a tile or a zone. `no_teleport` (no teleport may land
  there), `safe` (a safe area) and `unreachable_ok` (not an error if nothing reaches it) mean
  something to the validator today; any other tag is kept for the day a rule needs it;
- the designer's **notes** are kept as `note=` and otherwise ignored;
- a property the table does not know yet is written `custom.<name>=…` and passes unchecked,
  while a plain typo is a warning;
- an **event** is a zone tagged `event_area` naming it, `custom.event=<id>
  custom.event_steps=N`, and a section `[event.<id>]` in `rules.cfg` saying what it does
  (`gives="<key item>"`, `message="<translation key>"`); see *What `rules.cfg` says*, below;
- a **known fault** is written once in `rules.cfg` under `[waive]`, with the reason, as
  `CODE = "why"` or `CODE:F27@0 = "why"` for one place. It is still printed, as a warning, so
  CI passes on a dungeon whose faults are written down; a waiver that matches nothing is itself
  reported, so the line gets removed once the fault is fixed.

Linking storeys is implicit: they share coordinates, and stairs say where they go.

**What `rules.cfg` says** (a ConfigFile; every section optional):

```
[spawn_at_entry]
rivals=10                  ; groups at the first entry (sets DungeonConfig.initial_spawns)
examinable_decor=13        ; decor drawn at random on free tiles (dungeon_entry.gd)
traps=4                    ; traps drawn at random on free tiles
trap_types=["disarray", "teleport"]   ; optional; decor_types likewise; all types by default

[conditions]
decor_on_first_visit=false            ; the decor is drawn from the second visit on
rivals_require_item="encyclopaedia"   ; no rival spawns while the duo lacks this key item

[coal_vetch]
arrival_turns=[80, 120, 160, 200, 240] ; one per special_spawn faction=coal_vetch, reading order

[event.shadako_gives_encyclopaedia]
gives="encyclopaedia"
message="EVENT_SHADAKO_GIVES_ENCYCLOPAEDIA"

[water]
emerge="F25@0"                        ; where one comes back up, by default
emerge_from={"M15@0": "L17@0"}        ; the body holding M15 has its own; any of its tiles names it

[waive]
CODE="why"
```

What is drawn at entry is drawn once per game and kept between visits: traps on the first visit,
decor on the first visit `[conditions]` allows. Free tiles are reachable floor that level design
left bare: never the entrance or an exit, a safe area, a tile with a placement (scenery and spawn
points included), the two ends of a staircase, a lift's path, a teleport's arrival, the tile out of
the water, nor an `unreachable_ok` tile. The same tiles are the decor spots examined decor is
replaced on, unless the `DungeonConfig` names its own.

An event fires once per game, on the Nth step after the step that first entered its area (that
step is step 0; a step changes tile, turning on the spot does not count; the count starts over
with a new visit). One that would give a key item already held does not fire.

**Importing from the mapper.** The designers draw each dungeon in the top-down mapper, which
exports a text description and a PNG per floor. `tools/import_mapper.py <export> <folder>`
turns that into the files above, reading off the images what the export does not state (a
staircase's direction, the edge a gate sits on, the extent of an event area) and listing in the
console whatever it had to guess. It is a bootstrap: a second run overwrites the hand edits.

## Dressing a dungeon in the Godot editor

The **Dungeon Blockout** add-on (`addons/dungeon_blockout/`, on by default) shows a dungeon in 3D in
the editor and lets one dress it there. The **Dungeon 3D** panel is docked on the right:

1. Pick the dungeon, *Open in 3D*. This opens its **level scene**, `data/dungeons/<slug>/level.tscn`
   (made the first time), with the blockout built from the maps underneath.
2. Put models, lights and decorations under the scene's **`Art`** node, and save. They appear in the
   game. Something dragged in from the file system lands on the floor or wall under the mouse.
3. To replace a block, *Pick blocks*, click it, then *Hide* it (a model of one's own goes there) or
   *Turn into an editable copy*, which puts a copy under `Art`. *Show hidden blocks* and *Bring back*
   undo it at any time.
4. *Edit the 2D maps* opens the 2D editor; once it has saved, the 3D view updates by itself. *Play*
   starts the game in the dungeon.

Checkboxes show or hide the blockout, the level art, the mechanisms and their names, the zones, the
stairs and lifts, the **falls** (a line over the edge down to the landing tile, a colour per height)
and each floor. With blockout and level art both on, the blockout turns see-through. *Rebuild and
validate* lists the validator's issues; a click on one goes to its tile. Once everything is dressed,
unchecking *Blockout In Game* on the scene's root leaves the grey blocks out of the game.

**What makes regenerating safe:** the blockout is never saved. It is rebuilt from the maps each time,
and the level scene holds only what a person put in it, plus the list of the blocks replaced
(`wall 3,0,5`: a kind and a tile). So the maps stay the only source for what can be walked on, and
the 2D editor and the 3D view never write to the same file. If a map change moves a wall, the model
that stood for it stays where it was put: moving it is up to whoever placed it.

**How it works.** The game's scripts do not run inside the editor, so the add-on starts a second,
windowless Godot on `scenes/dev/dungeon_blockout.tscn`, where the real loader and renderer build the
dungeon; `blockout_builder.gd` turns it into plain meshes in layers and floors, kept in `.godot/`. It
takes about a second. A new mechanism therefore shows up with nothing to write. In the game,
`dungeon_dressing.gd` lays the level scene over the dungeon after `render_grid`, and the darkness
treats its models like the rest. `dungeon_blockout_check` covers all of it but the plugin's own
wiring, which needs the editor.

**Not built:** painting tiles in the 3D view (the grid is edited in 2D), and replacing the look of a
trap, chest, gate or lift, whose visuals show their state.

## Status

Built, all of it exercised by checks that have been seen to fail:

- the format's **parser**, **plan**, **validator** and **writer** (`scripts/dungeon/`), and the
  **importer** from the mapper (`tools/import_mapper.py`);
- `tools/validate_dungeons.sh`, which CI runs on every pull request and push to main;
- the **loader** (`dungeon_loader.gd`), which builds a plan into a [DungeonManager] the way
  `ScenarioCatalog.build` does for a scenario, and the **Dungeons** tab, which lists every dungeon
  with the validator's verdict, enters one with maps, and opens it in the editor;
- **water** in the engine: a layout of water tiles, no walking into it, falls into it (off a
  ledge, off a plank, by a disarray-deflected step) that come back up on that water's emerge tile
  with the normal fall damage, a blue surface in 3D and on the mini-map, a `water` test scenario;
- **preview tools**, `tools/dungeon_preview.sh dump|png|stats|walk <slug>`: an ASCII map in the
  viewer's coordinates, a PNG per floor (CI uploads them as the `dungeon-previews` artifact),
  statistics, and a walk of the loaded dungeon through the real engine that must agree with the
  validator;
- the **editor** (`scenes/dev/dungeon_editor.tscn`, `scripts/dungeon/editor/`): a top-down view of
  each floor drawn like the viewer, terrain, entrance and exit, placement and zone tools generated
  from the kinds table, an inspector, undo and redo, validation as you edit with a clickable list
  of issues, and Save, which writes the files through the writer. `rules.cfg` is never rewritten
  but for the emerge tiles. Hand-written comments in a `.map` file do not survive a save: keep what
  matters as a `note=`.

Engine changes along the way: declared walls (`DungeonLayout.declare_wall`, a map's `#`), a
no-teleport set (`TileSearch.forbid_teleport_to`), and water.

Built with the entry rules: `[spawn_at_entry]` and `[conditions]` (`dungeon_entry.gd`), the event
areas (`dungeon_events.gd`), the Coal Vetch's arrivals read from the map, and the lake's own
`DungeonConfig` (placeholder species and limits), which puts it on the world map.

Not built: scenery (columns, stone trees, a submarine are not drawn). A dungeon with no
`DungeonConfig` has no rival groups.

## Adding a dungeon, step by step

1. **Get the designers' export** of the map from their viewer: `map.json`, `terrain.json`,
   `features.json`, `level.md` and one PNG per floor, under
   `https://top-down-mapper.vercel.app/maps/<map>/` (the list is `maps/index.json`). A cloud session
   has to be allowed to reach that host in its environment's network settings.
2. **Import it**: `python3 tools/import_mapper.py <url or folder> data/dungeons/<id>` (Python 3, Pillow,
   NumPy). The console lists everything it guessed or could not read.
3. **Edit by hand what the export cannot say**: the zones named by annotation boxes (an extent
   is needed from the designers), `rules.cfg` (`[spawn_at_entry]`, `[conditions]`, `[water] emerge`),
   tags such as `unreachable_ok`, and anything the console flagged. An import is a bootstrap: it
   overwrites the files, so edit after it, once.
4. **Name it** in both `.po` files, `DUNGEON_<ID>_NAME` (the data integrity check demands it).
5. **Check it**: `./tools/validate_dungeons.sh <id>`, then look at it with
   `./tools/dungeon_preview.sh dump|png|stats|walk <id>`. An error is a map to fix, or, for a known
   fault, a line under `[waive]` in `rules.cfg` with its reason.
6. **Adjust it** in the editor (Dungeons tab, *Edit*), or by hand in the `.map` files.
7. **Walk it**: Dungeons tab, *Play*; or a screenshot without the menus:
   `godot --path . res://scenes/dev/screenshot.tscn -- dungeon:<id> out.png "x,y,z@yaw"`.
8. **Give it a `DungeonConfig`** (`data/dungeons/<id>.tres`) once its species and spawn limits are
   known: the loader takes from the map the rival spawn points, the Coal Vetch's points (their turns
   go in `rules.cfg`) and the decor spots. `on_world_map` puts it on the world map.

## How the work was ordered

All of this is built (see *Status*); kept for the reasoning behind the order.

Each step ends with a green `run_checks.sh`, and a check that has been seen to fail.

### 1. Placements as data
Give `_place(...)` a data form: a `Placement` (kind, tile, props) that the builders *and* the
loader both go through. The mechanisms already take their configuration as exported
properties, so this is mostly naming the kinds (`trap`, `gate`, `chest`, `stairs`, `lift`,
`bridge`…). Move one scenario from code to the new form as the proof, and let
`geometry_check` and its siblings confirm nothing changed.

### 2. The validator — the step with the best return, and independent of the format
A `DungeonValidator` (`RefCounted`, no `class_name`) that takes a layout, its placements and
its config and returns a list of issues: a code, a severity (`error` / `warning`), a tile, and
a translation key — it is a dev tool, but the rule on displayed text has no exception.
First rules, all of them already written down above or in `data-model.md`:

- **Geometry:** no bottomless hole; stairs land on floor with nothing above, floor
  (`STAIRS_ABOVE`) or anything else (`STAIRS_ABOVE_TAKEN`); a bridge spans a floor and has a way
  back up, unless the fall would devitalise the whole duo at full DEN (20 storeys, more than the 11
  a fall is looked for today); a cracked wall has floor on both sides (`CRACKED_WALL_THICKNESS`);
  a guardrail edge actually protects a drop.
- **Connectivity:** every tile and every chest is reachable from the entrance, through gates,
  stairs and linked lifts; an exit exists and is reachable; no lift or teleport gate points
  nowhere.
- **Safe areas:** `safe_areas.violations()`, finally called.
- **Spawns:** spawn points, fixed-group tiles and the Coal Vetch's arrival points, the map's and
  the config's, are floor and outside safe areas (`SPAWN_IN_SAFE_AREA`); no arrival point of the
  Coal Vetch is a normal spawn point (`VETCH_ON_SPAWN_POINT`).
- **Lifts and gates** (added with the entry rules): a linked lift moves no platform serving a safe
  area (`LIFT_LINKED_SAFE`, the rule `safe_areas.violations()` applies at run time, through
  `SafeAreas.platform_serves`); a locked gate's currency has a rate at its tier
  (`GATE_COST_NO_RATE`) and a `cost=` written on the map is that rate (`GATE_COST_TIER`; the
  table is `Gateway.LOCKED_COSTS`).
- **Areas reached by lift** (`LIFT_NO_SAFEGUARD`, in `lift_safeguards.gd`): each has another way in,
  a teleport gate leading out, or is a safe area throughout. A second lift is another way in only
  when the two are linked both ways and start at opposite ends.
- **Teleport gates:** a one-sided one stands against a wall (`GATE_NOT_AGAINST_WALL`), a
  `two_sided` one between two floor tiles (`GATE_SIDE_NOT_FLOOR`), and no teleport gate is entered
  from the tile another arrives on (`GATE_ARRIVAL_HAS_GATE`).
- **Entry rules and events:** every event area names an `[event.<id>]` (`EVENT_UNDEFINED`) and
  waits a whole number of steps (`EVENT_BAD_STEPS`); the Coal Vetch's points and turns match
  (`VETCH_TURNS_MISMATCH`, a warning when no turn is given at all); there are free tiles enough
  for what is drawn at entry (`ENTRY_TILES_SHORT`, a warning).
- **Config:** what `data_integrity_check` already knows about a `DungeonConfig`, plus a
  `scene_path` that resolves, if one is set.

It runs **on demand** — `tools/validate_dungeons.sh [slug…]` (non-zero exit on an error) and
a *Validate* button in the editor — and **automatically** as a CI job on every pull request that
touches `data/dungeons/` (and in `run_checks.sh`, for the dungeons already committed). The existing `TODO(dungeon checker)` sites then shrink to
a runtime guardrail pointing at the rule's code (done: `stairs.gd` names `STAIRS_DESTINATION` and
`STAIRS_ABOVE`, `bridge_crossing.gd` the bridge rules, `player_controller.gd` `BOTTOMLESS_HOLE`;
`dungeon_validator_check` keeps them honest). Test scenarios that break a rule on purpose
(the bottomless fall, the bridge over nothing) say so explicitly rather than being exempt.

### 3. The loader
`DungeonLoader.load(slug, dm)`: parse the file, fill `dm.layout`, place the mechanisms, hand
`dm` its `DungeonConfig`. It returns the player's start tile, like `ScenarioCatalog.build`.
Round-trip check: write a layout, load it, dump it, compare.

### 4. Command-line tools
Each one is a thin scene under `scenes/dev/`, like the screenshot scenes:

- `dungeon_dump` — an ASCII rendering of each storey with the placements overlaid, for a
  review in a terminal or a pull request.
- `dungeon_shot` — a top-down PNG of a dungeon from a fixed seed, so two runs compare.
- `dungeon_stats` — tiles per storey, spawn points, chests, reachable fraction.
- A headless **walker** — a bot that walks from the entrance to every exit and chest through
  the real movement code. The validator's connectivity is a model; this is the proof.

### 5. The selection screen
The *Dungeons* tab (built; it is the editor's entry point too, an *Edit* button per dungeon)
lists the dungeons in `data/dungeons/` that no scenario runs
under, with the validator's verdict beside each. Entering one goes through the loader. Until
then the entries are greyed out with the reason.

### 6. The editor
A dev scene on top of what exists, not a second renderer:

- the existing `DungeonRenderer` draws the dungeon; a top-down grid view paints floor, holes,
  pits and exits per storey;
- a palette generated from the placement kinds of step 1, with their properties as a form;
- the validator's issues in a side panel, each one jumping to its tile;
- Save writes the format of option A, byte-stable so a diff shows only what changed.

It is the last step because it is the only one whose design depends on how it feels to use —
and everything before it is useful with a text editor alone.

## Still open

1. **The underground** of the lake is work in progress, and its fault is waived with a note.
2. **The lake's species and rules** are placeholders (`norgzevod_frozen_lake.tres`: the design
   doc's draft list for Haut Norgzévod, our limits; `rules.cfg`: the Coal Vetch's turns, the trap
   types drawn). Level design is to replace them.
3. **Rivals and water.** The designers said nothing about them. Today a rival never steps into
   water on purpose and, made to fall in, comes up on that water's emerge tile like the player.
4. **Design-doc rules beyond the ones implemented.** A second pass should check the
   validator's rules, the property names in `dungeon_kinds.gd`, and the water rules, against
   the doc in Notion.
5. **The event system is minimal:** an event gives a key item and shows a line; there is no
   dialogue, no Shadako on the map, and no other effect yet. A new effect is a key in
   `[event.<id>]` and a line in `DungeonEvents.fire`.

Settled: unreachable tiles are errors unless a tag or a waiver says otherwise; storeys are
linked implicitly; there is no size limit; the editor is a dev tool reached from the test
screen; a fall costs damage but is not lethal, and water adds none.
