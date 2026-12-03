#!/usr/bin/env bash
#
# Parses EVERY GDScript file in the project and reports the real errors.
#
#   ./tools/parse_check.sh
#   GODOT=/path/to/Godot ./tools/parse_check.sh
#
# Completes tools/run_checks.sh, which RUNS code: a script no test scene ever loads can be
# broken with nothing saying so. Neither `--quit-after` (which only compiles the boot path)
# nor `--import` parses those files — only `--check-only`, file by file, covers them.
#
# FALSE POSITIVES FILTERED OUT: under `--check-only` the autoloads are not registered, so
# any script that references one reports "Identifier not found: <Autoload>" while being
# perfectly valid. The names filtered are read from project.godot rather than hardcoded, so
# that an autoload added tomorrow does not fail CI for no reason. "Failed to compile
# depended scripts" is filtered for the same reason: it is the false positive cascading
# into a dependent. A REAL error in a dependency is still reported when the sweep reaches
# the offending file itself.
#
set -uo pipefail

# shellcheck source=tools/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

require_godot
# With no class cache, --check-only reports "Could not find type" across the whole
# project: that would be 200 false failures instead of a sweep.
ensure_class_cache

# The autoload names, read from project.godot's [autoload] section.
autoloads=()
while IFS= read -r name; do
	[[ -n "$name" ]] && autoloads+=("$name")
done < <(awk '/^\[autoload\]/{f=1; next} /^\[/{f=0} f && /=/{sub(/=.*/, ""); gsub(/[ \t]/, ""); if ($0 != "") print}' "$PROJECT_DIR/project.godot")

ignore_re='Failed to compile depended scripts'
for name in "${autoloads[@]}"; do
	ignore_re="$ignore_re|Identifier not found: $name"
done

echo "Godot     : $GODOT"
echo "Project   : $PROJECT_DIR"
echo "Autoloads : ${autoloads[*]:-none} (identifiers ignored under --check-only)"
echo "Jobs      : $JOBS"
echo

log_dir="$(mktemp -d)"
trap 'rm -rf "$log_dir"' EXIT

## Parses one file and writes its real errors, if any, to $2; an empty file means it parsed.
parse_one() {
	local file="$1" result="$2" output code errors
	output="$("$GODOT" --headless --path "$PROJECT_DIR" --check-only --script "res://$file" 2>&1)"
	code=$?
	errors="$(grep -E 'Parse Error|Compile Error' <<<"$output" | grep -vE "$ignore_re")"
	# The return code alone cannot be trusted (the autoload false positives make it non-zero),
	# but a signal can: a Godot that crashed parsed nothing, whatever it printed.
	if [[ $code -ge 128 ]]; then
		errors="Godot died with signal $((code - 128))"$'\n'"$(tail -5 <<<"$output")"
	fi
	printf '%s' "$errors" >"$result"
}

files=()
while IFS= read -r file; do
	files+=("$file")
done < <(cd "$PROJECT_DIR" && find . -name '*.gd' -not -path './.godot/*' -not -path './.claude/*' | sed 's|^\./||' | sort)

for i in "${!files[@]}"; do
	wait_for_slot
	parse_one "${files[$i]}" "$log_dir/$i" &
done
wait

# Reported in file order, whatever order the parses finished in.
failed=()
total=${#files[@]}
for i in "${!files[@]}"; do
	if [[ -s "$log_dir/$i" ]]; then
		failed+=("${files[$i]}")
		echo "FAIL ${files[$i]}"
		sed -e 's/^/      | /' "$log_dir/$i"
		echo
	fi
done

echo
if [[ ${#failed[@]} -eq 0 ]]; then
	echo "$total scripts parsed, no error."
	exit 0
fi
echo "Scripts in error (${#failed[@]}/$total): ${failed[*]}"
exit 1
