#!/usr/bin/env bash
#
# What CI checks, run locally and side by side, with one line per step: the command to run
# before pushing. A failing step prints the end of its log under its line.
#
#   ./tools/check_all.sh          # check
#   ./tools/check_all.sh --fix    # reformat the GDScript files first (gdformat), then check
#   GODOT=/path/to/Godot ./tools/check_all.sh
#
# Steps: the headless checks, the dungeon validator, gdformat --check, gdlint, reuse lint, and
# one CI does not have — every script's .uid is in git (a .uid left out once gave another
# clone a different identifier for the same script).
#
# CI also runs tools/parse_check.sh, which parses each file in a Godot of its own: the
# strictest sweep, but a quarter of a minute of every core. Here script_load_check, among the
# headless checks, loads every script in one process instead, in two seconds; the per-file
# sweep stays CI's (run it by hand if a compile error seems to slip through).
#
# A headless --import runs first (three seconds): it writes the .uid of a new script and
# refreshes the global class cache, so a class_name added since the last import does not
# fail every Godot step with "Identifier not declared".
#
# gdtoolkit and reuse are installed on first use into a virtualenv shared by every checkout
# (under ~/.cache/spiritology-tools), at the versions .github/workflows/ci.yml pins: so a
# file CI would reject for its format is rejected here, before the push. Without python3, or
# offline on a first run, those steps are skipped and say so; they do not pass silently.
#
set -uo pipefail

# shellcheck source=tools/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

FIX=0
while [[ $# -gt 0 ]]; do
	case "$1" in
		--fix) FIX=1 ;;
		*) echo "Unknown option: $1" >&2; exit 2 ;;
	esac
	shift
done

require_godot
cd "$PROJECT_DIR" || exit 2
started=$SECONDS

log_dir="$(mktemp -d)"
trap 'rm -rf "$log_dir"' EXIT

# --- Python tools, pinned by CI ----------------------------------------------------------

CI_FILE=".github/workflows/ci.yml"
GDTOOLKIT="$(grep -o 'gdtoolkit==[0-9.]*' "$CI_FILE" | head -1)"
REUSE="$(grep -o 'reuse\[charset-normalizer\]==[0-9.]*' "$CI_FILE" | head -1)"

## Prints the virtualenv's bin directory, creating it if needed; prints nothing on failure.
python_tools() {
	[[ -n "$GDTOOLKIT" && -n "$REUSE" ]] || return 1
	command -v python3 >/dev/null || return 1
	local venv
	venv="${XDG_CACHE_HOME:-$HOME/.cache}/spiritology-tools/$(echo "$GDTOOLKIT-$REUSE" | tr -c 'A-Za-z0-9.=\n-' '_')"
	if [[ ! -x "$venv/bin/gdformat" || ! -x "$venv/bin/reuse" ]]; then
		echo "First run: installing $GDTOOLKIT and $REUSE into $venv…" >&2
		rm -rf "$venv"
		python3 -m venv "$venv" >&2 \
			&& PIP_DISABLE_PIP_VERSION_CHECK=1 "$venv/bin/pip" install --quiet "$GDTOOLKIT" "$REUSE" >&2 \
			|| { rm -rf "$venv"; return 1; }
	fi
	echo "$venv/bin"
}
PY_BIN="$(python_tools)"

## Every GDScript file git knows of or would add: tracked, and new ones not ignored.
gd_files() {
	git ls-files --cached --others --exclude-standard '*.gd' | sort -u | while IFS= read -r f; do
		[[ -f "$f" ]] && echo "$f"
	done
}

if [[ $FIX -eq 1 ]]; then
	if [[ -n "$PY_BIN" ]]; then
		# gdformat has once turned a multi-line lambda in a call chain into code that does not
		# compile (CLAUDE.md): script_load_check, below, runs after it and would say so.
		gd_files | xargs "$PY_BIN/gdformat" 2>&1 | grep -v 'left unchanged'
	else
		echo "--fix: gdformat is not available (python3 missing, or the install failed)." >&2
	fi
fi

if ! "$GODOT" --headless --path "$PROJECT_DIR" --import >"$log_dir/import.log" 2>&1 \
	|| [[ ! -f .godot/global_script_class_cache.cfg ]]; then
	echo "The headless import failed; every Godot step would fail after it:" >&2
	tail -20 "$log_dir/import.log" >&2
	exit 2
fi

# --- The steps ---------------------------------------------------------------------------

## Each step writes its output to <name>.log and returns its verdict: 0 pass, 1 fail, 3 skip.

# The headless checks are the longest path (one of them takes ten seconds alone): every other
# step runs at a lower priority, so that it fills the idle cores instead of taking them from
# the checks.
step_checks() { ./tools/run_checks.sh -q; }
step_dungeons() { ./tools/validate_dungeons.sh; }

step_gdformat() {
	[[ -n "$PY_BIN" ]] || { echo "gdtoolkit unavailable"; return 3; }
	# Split across the cores: on one, gdformat takes about ten seconds over the whole project.
	gd_files | nice -n 10 xargs -P "$JOBS" -n 30 "$PY_BIN/gdformat" --check 2>&1 | grep -v 'would be left unchanged'
	[[ ${PIPESTATUS[1]} -eq 0 ]]
}

step_gdlint() {
	[[ -n "$PY_BIN" ]] || { echo "gdtoolkit unavailable"; return 3; }
	gd_files | nice -n 10 xargs -P "$JOBS" -n 30 "$PY_BIN/gdlint" 2>&1 | grep -v '^Success: no problems found'
	[[ ${PIPESTATUS[1]} -eq 0 ]]
}

step_reuse() {
	[[ -n "$PY_BIN" ]] || { echo "reuse unavailable"; return 3; }
	nice -n 10 "$PY_BIN/reuse" lint
}

step_uid() {
	local missing
	# Scripts whose "<script>.uid" git does not track: one comparison, not a git call per file.
	missing="$(comm -23 <(gd_files | sed 's/$/.uid/') <(git ls-files '*.uid' | sort))"
	[[ -z "$missing" ]] && return 0
	while IFS= read -r f; do
		if [[ -f "$f" ]]; then
			echo "$f exists but is not in git: git add it with its script."
		else
			echo "${f%.uid} has no .uid: the import should have written it; git add it with its script."
		fi
	done <<<"$missing"
	return 1
}

STEPS=(checks dungeons gdformat gdlint reuse uid)

## Runs one step, leaving "<code> <seconds>" in <name>.result.
run_step() {
	local name="$1" start=$SECONDS code
	"step_$name" >"$log_dir/$name.log" 2>&1
	code=$?
	echo "$code $((SECONDS - start))" >"$log_dir/$name.result"
}

for name in "${STEPS[@]}"; do
	run_step "$name" &
done
wait

failed=()
skipped=()
for name in "${STEPS[@]}"; do
	read -r code elapsed <"$log_dir/$name.result"
	case $code in
		0) printf '%-10s OK    %3ds\n' "$name" "$elapsed" ;;
		3)
			printf '%-10s SKIP        — %s\n' "$name" "$(head -1 "$log_dir/$name.log")"
			skipped+=("$name")
			;;
		*)
			printf '%-10s FAIL  %3ds\n' "$name" "$elapsed"
			sed -e 's/^/      | /' "$log_dir/$name.log" | tail -25
			failed+=("$name")
			;;
	esac
done

echo
total=$((SECONDS - started))
if [[ ${#failed[@]} -gt 0 ]]; then
	echo "Failing: ${failed[*]} (${total}s)."
	exit 1
fi
if [[ ${#skipped[@]} -gt 0 ]]; then
	echo "No failure, but not everything ran: ${skipped[*]} skipped (${total}s)."
	exit 3
fi
echo "Everything passes (${total}s); CI adds only the per-file parse sweep."
