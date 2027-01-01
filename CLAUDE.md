# Working on Spiritology

Short and operational. Background is in [docs/architecture.md](docs/architecture.md),
[docs/data-model.md](docs/data-model.md) and
[docs/design/game-design.md](docs/design/game-design.md).

The design document itself lives in Notion, outside this repository, and that is where the
two of us actually write it. Read it there, through the Notion connector (it sits under
*Projects / Project Database / Spiritology*), for detail the repository does not carry. There
is no local export any more: if Notion is out of reach, ask rather than guess.

## Commands

Requires **Godot 4.7**, and the binary is not on the PATH on the author's machine:
`/Applications/Godot.app/Contents/MacOS/Godot`. Set `GODOT` if yours is elsewhere.

```bash
godot --path .                 # runs the game — the title screen; test scenarios from there
./tools/check_all.sh           # before pushing: what CI checks, side by side (~20 s)
./tools/check_all.sh --fix     # the same, after reformatting the GDScript files (gdformat)
./tools/run_checks.sh          # the headless regression checks alone, one per core (~15 s)
./tools/parse_check.sh         # parses every file in a Godot of its own: CI's strictest sweep
./tools/validate_dungeons.sh   # level-design rules on data/dungeons/<slug>/
./tools/dungeon_preview.sh dump|png|stats|walk <slug>   # look at a dungeon without playing it
godot --path . res://scenes/dev/dungeon_play.tscn -- <slug>   # enter a dungeon without the menus
```

`check_all.sh` is the one to run before a push. It runs the checks, the dungeon validator,
`gdformat`, `gdlint`, `reuse lint` and a check that every script's `.uid` is in git, with one
line each and the log of what fails. gdtoolkit and reuse install themselves on first use,
at the versions CI pins. Only the per-file parse sweep is left to CI: `script_load_check`
covers the same ground in one process.

`run_checks.sh` takes filters, `./tools/run_checks.sh encounter data`, and `-q` to print only
what fails. It starts the slowest checks first, by the durations of the last run. Both it
and `parse_check.sh` run one Godot per core; `JOBS=1` runs them one at a time.

Two things headless checks cannot judge have screenshot scenes. They open a window briefly
and write a PNG — no editor involved:

```bash
godot --path . res://scenes/dev/encounter_shot.tscn -- shot.png
godot --path . res://scenes/dev/screenshot.tscn -- chests shot.png
```

The encounter screen is reachable in game only by walking into a rival, so that first one
is the only quick way to look at it. It uses a fixed seed, so two runs of the same code
give the same image and an A/B comparison means something.

To drive the game in a window with an automation tool (computer use), launch it with
`godot --path . -- --no-mouse-capture`: the cursor stays free, so the tool's clicks and moves
no longer swing the camera (mouse look is off; turn with the keys). Debug builds only. A key
pressed and released at once is enough to step or turn. The bindings are physical, so send the
QWERTY *positions* — `w` `a` `s` `d` to step, `q` `e` to turn, or the arrows — whatever the
keyboard layout.

**Prefer the command line to the editor.** Everything above runs without opening Godot.

## Rules that are not preferences

**Data is edited by hand, and `data_integrity_check` is what keeps it honest.** There was a
generator once; there is not any more. `data/` is the source of truth. It holds no code, so
editing species, abilities, balance or scenario text needs no programming — see
[docs/data-model.md](docs/data-model.md).

**No displayed text in the source.** Everything the player reads goes through a translation
key, present in **both** `translations/en.po` and `translations/fr.po`. There is no
exception left, the dev scenario picker included. A line that reaches a player goes through
`TranslationServer.translate` — `EncounterContext._tr`, `EncounterManager._tr`,
`TalentScript._tr` and `ExplorationContext._note` all exist so that no effect ever writes a
sentence out.

**Everything written is in English** — comments, docstrings, commit messages, console
output of the dev tools, the `.po` files' own comments, CI job names, `REUSE.toml`,
`gdlintrc`. French appears in exactly one place: the `msgstr` values of
`translations/fr.po`. The project is bilingual in what it *ships*, not in what it *says
about itself*.

**Species names are common nouns.** Lowercase, never translated, and they keep their
accents in prose — *mastél*, *érzélak*. Their identifiers are ASCII: `mastel`.
[method GameEnums.key_token] is the one place that bridges the two.

**The vocabulary is load-bearing.** It comes from the design doc, and the code follows it:

- **"encounter", not "battle"** — fighting is one way through an encounter among several.
- **"individual", not "fighter"** — hence `EncounterIndividual`. Say "player character",
  "rival", "character" or "spirimonster" wherever the design doc would.
- **"tile", not "cell"**, for a square of dungeon floor (FR *case*). A "cell" is a cell of
  the turn-order strip in the encounter UI, and nothing else.
- **"IFP"** wherever info points are counted as a unit; "info points" only where the term
  itself is being introduced.
- In French, **"round" and "turn" are both *tour***, never *ronde*; and a spirimonster
  species is a ***variété***, never an *espèce*.

**Licence follows the directory.** `assets/`, `data/`, `translations/` are content
(LAL-1.3); everything else is code (GPL-3.0-or-later). If it is executed it is code; if it
is read, played, displayed or balanced it is content. `reuse lint` runs in CI.

**Never import third-party copyleft material** — no GPL code from another project, no
CC-BY-SA asset, no copyleft font. It would be harmless for the public repository and fatal
for the proprietary binaries Nereus distributes, and nothing would warn you. See `NOTICE`.

## Engine traps, each of which has cost time

**A new `class_name` breaks command-line launches.** The global class cache lives in
`.godot/`, and only the editor regenerates it — so a `class_name` added to a new script is
absent from it and fails with "Identifier not declared", even though the script parses
fine. The rule in force:

- **Data resources** (`resources/*.gd`) declare a `class_name`, and they are the only ones.
- **Everything else** does not. Reference another script with `const X := preload("res://…")`,
  and inherit from one with `extends "res://…"`.
- **Constants are inherited**, and a script may not declare one its parent has. A script that
  others extend (`ability_script.gd`, `encounter_agent.gd`, `dungeon_mechanism.gd`…) therefore
  names its preloads `_X`; a child, or an inner class of a check, declares its own `X` freely.

`tools/run_checks.sh` rebuilds the cache with `--import` when `.godot/` is missing, so a
fresh clone works; an existing clone whose cache predates a change of `class_name`s will not
until it reimports (`godot --headless --path . --import`). `check_all.sh` reimports every
time, which also writes the `.uid` of a new script.

**`--check-only` reports autoloads as undefined.** They are not registered in that mode.
`parse_check.sh` filters exactly those, reading the names from `project.godot` rather than
hardcoding them.

**Do not use `--script` to run anything.** Autoloads are not registered, so scenes load
*without their scripts, silently*. Test harnesses are run as the MAIN SCENE instead:
`godot --headless --path . res://scenes/dev/<x>.tscn`.

**`add_child` fails in `_ready`** with "parent busy setting up children". Do
`await get_tree().process_frame` first. Every dev harness starts that way.

**`gdformat` mangles a multi-line lambda inside a call chain** and can produce code that no
longer compiles. It has happened once. Write an explicit loop instead of
`.filter(func(x): …).size()` spread over several lines.

**`EncounterIndividual` holds references to other individuals** (`last_damager`,
`redirect_to`). Two that have hit each other form a RefCounted cycle, which Godot does not
collect.
`release_cross_references()` breaks them, and `_finish()` calls it — do not remove that.

## Adding things

**A check** goes in `scripts/dev/<name>_check.gd` with a scene beside it; `run_checks.sh`
picks up anything matching `scenes/dev/*_check.tscn`. It extends
`"res://scripts/dev/check_harness.gd"`, records with `_check(cond, label)` and ends with
`_finish()`, which prints the verdict and quits with the code the runner reads.

**Before refactoring anything, check it has a net.** That is the order the whole
preparation followed, and it caught a formatter breaking a file within seconds. If the code
you are about to change is not covered, cover it first.

**A test that has never failed is not a test.** Break the thing on purpose, watch the check
go red, put it back.
