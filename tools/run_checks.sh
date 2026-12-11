#!/usr/bin/env bash
#
# Runs every headless check in scenes/dev/*_check.tscn and gathers the results. Exits 1
# as soon as a single one fails.
#
#   ./tools/run_checks.sh                # all of them
#   ./tools/run_checks.sh encounter data # the ones whose name contains one of these words
#   ./tools/run_checks.sh -q             # print only the failures and the verdict
#   GODOT=/path/to/Godot ./tools/run_checks.sh
#
# The slowest checks are started first, so that one of them does not start last and leave the
# other cores idle while it finishes. Their durations are remembered between runs in
# .godot/check_durations (not versioned); a check with no recorded duration goes first.
#
# Two traps this launcher exists to cover:
#
#  - A check whose SCRIPT does not compile reports nothing: Godot loads the scene without
#    its script, nobody calls quit(), and the process runs forever. Hence the per-check
#    timeout — without it a CI run hangs until its own limit.
#  - Godot returns 0 while reporting script errors or leaked instances on its output. The
#    return code alone would therefore let those regressions through: we read the output
#    as well.
#
set -uo pipefail

# shellcheck source=tools/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

TIMEOUT="${TIMEOUT:-300}"

# Patterns that give away a failure despite a zero return code.
# `^ERROR:` covers the game's own push_error calls: Godot prints them and carries on, so a
# check can print "ALL OK" and return 0 having reported a real fault. Verified that no
# check emits one in normal operation. WARNINGs, on the other hand, stay tolerated: some
# are deliberate diagnostics (a test scenario that exercises a fall).
SILENT_FAILURES='SCRIPT ERROR|^ERROR:|Failed to load script|leaked at exit|still in use at exit'

QUIET=0
while [[ $# -gt 0 && "$1" == -* ]]; do
	case "$1" in
		-q | --quiet) QUIET=1 ;;
		*) echo "Unknown option: $1" >&2; exit 2 ;;
	esac
	shift
done

require_godot

# Runs a command, killing it past $TIMEOUT seconds (macOS has no timeout(1)).
# Returns 124 on expiry, as timeout(1) would; any other death by signal (a crash) keeps its
# own code, 128 + the signal.
run_with_timeout() {
	local out_file="$1"; shift
	"$@" >"$out_file" 2>&1 &
	local pid=$!
	# The watcher's output goes nowhere: its `sleep` would otherwise hold this script's stdout
	# open for the whole timeout, and anything piped after the script would wait for it.
	( sleep "$TIMEOUT"; kill -9 "$pid" 2>/dev/null ) >/dev/null 2>&1 &
	local watcher=$!
	# `wait` is silenced: when the watcher kills the process, the shell would announce
	# "Killed: 9" right in the middle of the result line.
	{ wait "$pid"; } 2>/dev/null; local code=$?
	local timed_out=1
	kill -0 "$watcher" 2>/dev/null && timed_out=0
	{ pkill -P "$watcher"; kill "$watcher"; wait "$watcher"; } 2>/dev/null
	[[ $timed_out -eq 1 ]] && return 124
	return $code
}

ensure_class_cache

scenes=()
for scene in "$PROJECT_DIR"/scenes/dev/*_check.tscn; do
	[[ -e "$scene" ]] || continue
	name="$(basename "$scene" .tscn)"
	if [[ $# -gt 0 ]]; then
		for filter in "$@"; do
			[[ "$name" == *"$filter"* ]] && scenes+=("$scene") && break
		done
	else
		scenes+=("$scene")
	fi
done

if [[ ${#scenes[@]} -eq 0 ]]; then
	echo "No check to run." >&2
	exit 2
fi

log_dir="$(mktemp -d)"
trap 'rm -rf "$log_dir"' EXIT

DURATIONS="$PROJECT_DIR/.godot/check_durations"

if [[ $QUIET -eq 0 ]]; then
	printf '%s\n' "Godot   : $GODOT"
	printf '%s\n' "Project : $PROJECT_DIR"
	printf '%s\n\n' "Checks  : ${#scenes[@]} ($JOBS at a time)"
fi

## Runs one check, leaving its output in <name>.log and "<code> <seconds>" in <name>.result.
run_one() {
	local name="$1" start=$SECONDS code
	run_with_timeout "$log_dir/$name.log" \
		"$GODOT" --headless --path "$PROJECT_DIR" "res://scenes/dev/$name.tscn"
	code=$?
	echo "$code $((SECONDS - start))" >"$log_dir/$name.result"
}

# Slowest first, by the durations of the last run ("<name> <seconds>" per line); unknown
# checks get a duration no real one reaches, so they start before everything else.
for scene in "${scenes[@]}"; do basename "$scene" .tscn; done >"$log_dir/names"
if [[ -s "$DURATIONS" ]]; then
	awk 'NR == FNR { d[$1] = $2; next } { print (($1 in d) ? d[$1] : 99999), $1 }' \
		"$DURATIONS" "$log_dir/names" | sort -k1,1nr | cut -d' ' -f2 >"$log_dir/order"
else
	cp "$log_dir/names" "$log_dir/order"
fi
launch_order=()
while IFS= read -r name; do
	launch_order+=("$name")
done <"$log_dir/order"

# The checks share nothing but the read-only project (each writes under its own user://
# directory, if at all), so they run side by side; the report below keeps their order.
for name in "${launch_order[@]}"; do
	wait_for_slot
	run_one "$name" &
done
wait

# Remember this run's durations, keeping those of the checks a filter left out.
if [[ -d "$PROJECT_DIR/.godot" ]]; then
	for scene in "${scenes[@]}"; do
		name="$(basename "$scene" .tscn)"
		read -r _ elapsed <"$log_dir/$name.result"
		echo "$name $elapsed"
	done >"$log_dir/durations"
	: >"$log_dir/kept"
	if [[ -s "$DURATIONS" ]]; then
		awk 'NR == FNR { seen[$1] = 1; next } !($1 in seen)' "$log_dir/durations" "$DURATIONS" \
			>"$log_dir/kept"
	fi
	sort "$log_dir/durations" "$log_dir/kept" >"$DURATIONS"
fi

failed=()
for scene in "${scenes[@]}"; do
	name="$(basename "$scene" .tscn)"
	out="$log_dir/$name.log"
	read -r code elapsed <"$log_dir/$name.result"

	reason=""
	if [[ $code -eq 124 ]]; then
		reason="timed out after ${TIMEOUT}s (script not compiling? infinite loop?)"
	elif [[ $code -ge 128 ]]; then
		reason="crashed (signal $((code - 128)))"
	elif [[ $code -ne 0 ]]; then
		reason="return code $code"
	elif grep -qE "$SILENT_FAILURES" "$out"; then
		reason="an error reported on the output despite a 0 return code"
	fi

	if [[ -z "$reason" ]]; then
		[[ $QUIET -eq 1 ]] || printf '%-26s OK    %3ds\n' "$name" "$elapsed"
	else
		printf '%-26s FAIL  %3ds  — %s\n' "$name" "$elapsed" "$reason"
		failed+=("$name")
		sed -e 's/^/      | /' "$out" | tail -20
	fi
done

[[ $QUIET -eq 1 ]] || echo
if [[ ${#failed[@]} -eq 0 ]]; then
	echo "All checks pass (${#scenes[@]})."
	exit 0
fi
echo "Checks failing (${#failed[@]}/${#scenes[@]}): ${failed[*]}"
exit 1
