#!/usr/bin/env bash
# Gunprint gate runner.
#
#   ./tools/run_gates.sh fast movement
#   ./tools/run_gates.sh fast data
#   ./tools/run_gates.sh fast scenes
#   ./tools/run_gates.sh fast docs
#   ./tools/run_gates.sh smoke --through=movement_tech
#   ./tools/run_gates.sh full
#
# `fast` is for iteration. `full` is the handoff/release proof and should be run
# once at the end of a task, not after every edit. Logs stay outside the project.

set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-$ROOT/tools/godot/Godot_v4.7.2-stable_win64_console.exe}"
LOG_DIR="${GATE_LOG_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/gunprint-gates.XXXXXX")}"
mkdir -p "$LOG_DIR" || exit 1

FAILURES=0
RESULTS=()

# Release-proof counts. These are intentionally explicit: a zero exit status
# alone must not let a shortened suite count as a passing full gate.
EXPECTED_SMOKE=410
EXPECTED_PLAYTHROUGH=78
EXPECTED_RESOURCES=457
EXPECTED_SCENES=77
EXPECTED_DOCS=357
EXPECTED_MOVEMENT=120
EXPECTED_BLUEPRINTS=1

usage() {
	echo "usage: $0 fast {movement|data|scenes|docs}"
	echo "       $0 smoke --through=<suite>"
	echo "       $0 full"
	exit 2
}

run_gate() {
	local label="$1"
	shift
	local expected=""
	if [ "${1:-}" = "--expect" ]; then
		expected="$2"
		shift 2
	fi
	local log="$LOG_DIR/${label// /_}.log"
	local start="$SECONDS"
	echo "== $label =="
	"$@" >"$log" 2>&1
	local rc=$?
	local elapsed=$((SECONDS - start))
	local count
	count=$(grep -E '=== [0-9]+ checks, [0-9]+ failures|checks=[0-9]+ errors=[0-9]+' "$log" | tail -1 | tr -d '\r')
	local count_mismatch=0
	if [ -n "$expected" ]; then
		if ! printf '%s\n' "$count" | grep -Eq "(^|[^0-9])${expected}([^0-9]|$)"; then
			count_mismatch=1
		fi
	fi
	local script_error=0
	if [ "$label" = "resources" ] && grep -Eq 'SCRIPT ERROR|Parse Error' "$log"; then
		script_error=1
	fi
	if [ "$rc" -eq 0 ] && [ "$count_mismatch" -eq 0 ] && [ "$script_error" -eq 0 ]; then
		echo "  PASS  ${elapsed}s  ${count:-no count}  $log"
		RESULTS+=("PASS  ${label}  ${elapsed}s  ${count:-no count}")
	else
		if [ "$rc" -ne 0 ]; then
			echo "  FAIL  ${elapsed}s  exit $rc  ${count:-no count}  $log"
		elif [ "$script_error" -ne 0 ]; then
			echo "  FAIL  ${elapsed}s  script error  ${count:-no count}  $log"
		else
			echo "  FAIL  ${elapsed}s  expected $expected, got ${count:-no count}  $log"
		fi
		tail -20 "$log" | sed 's/^/    /'
		RESULTS+=("FAIL  ${label}  ${elapsed}s  ${count:-no count}")
		FAILURES=$((FAILURES + 1))
	fi
}

check_doc_counts() {
	local guide="$ROOT/docs/05-play-guide.md"
	if [ ! -f "$guide" ]; then
		echo "  FAIL  missing $guide" >&2
		return 1
	fi
	for count in "$EXPECTED_RESOURCES" "$EXPECTED_SCENES" "$EXPECTED_PLAYTHROUGH"; do
		if ! grep -Fq -- "${count} checks" "$guide"; then
			echo "  FAIL  docs/05 does not list ${count} checks" >&2
			return 1
		fi
	done
	# Smoke and resources share 410, so accept only the smoke command's own line
	# as proof of the smoke count.
	if ! grep -Eq "smoke_test\.tscn.*${EXPECTED_SMOKE} checks" "$guide"; then
		echo "  FAIL  docs/05 smoke command does not list ${EXPECTED_SMOKE} checks" >&2
		return 1
	fi
	if ! grep -Fq -- "${EXPECTED_DOCS} doc checks" "$guide"; then
		echo "  FAIL  docs/05 does not list ${EXPECTED_DOCS} doc checks" >&2
		return 1
	fi
	if ! grep -Fq -- 'current counts live in' "$ROOT/docs/03-tech-architecture.md" \
		|| ! grep -Fq -- 'docs/05-play-guide.md' "$ROOT/docs/03-tech-architecture.md"; then
		echo "  FAIL  docs/03 does not point to docs/05 for current counts" >&2
		return 1
	fi
	if ! grep -Fq -- 'full gate at handoff' "$ROOT/docs/07-production-plan.md"; then
		echo "  FAIL  docs/07 does not state the handoff gate policy" >&2
		return 1
	fi
	return 0
}


run_docs() {
	local verifier="${DOC_VERIFIER:-}"
	if [ -z "$verifier" ] && [ -f "$ROOT/tools/verify_docs.py" ]; then
		verifier="$ROOT/tools/verify_docs.py"
	fi
	if [ -z "$verifier" ] || [ ! -f "$verifier" ]; then
		echo "== docs =="
		echo "  FAIL  doc verifier not found; set DOC_VERIFIER" >&2
		RESULTS+=("FAIL  docs  verifier missing")
		FAILURES=$((FAILURES + 1))
		return
	fi
	if ! check_doc_counts; then
		echo "== docs =="
		RESULTS+=("FAIL  docs  source counts out of date")
		FAILURES=$((FAILURES + 1))
		return
	fi
	local runs_dir="${RUNS_DIR:-/tmp/final2}"
	if [ ! -d "$runs_dir" ] || [ ! -f "$runs_dir/A_render.log" ] || [ ! -d "$runs_dir/A/58" ]; then
		echo "== docs =="
		echo "  FAIL  retained run evidence missing at $runs_dir; set RUNS_DIR" >&2
		RESULTS+=("FAIL  docs  run evidence missing")
		FAILURES=$((FAILURES + 1))
		return
	fi
	run_gate "docs" --expect "$EXPECTED_DOCS" env RUNS_DIR="$runs_dir" python "$verifier"
}

run_smoke_prefix() {
	local through="$1"
	local expected="${2:-}"
	if [ -n "$expected" ]; then
		run_gate "smoke $through" --expect "$expected" \
			"$GODOT" --headless --path . res://tools/smoke_test.tscn -- "--through=$through"
	else
		run_gate "smoke $through" \
			"$GODOT" --headless --path . res://tools/smoke_test.tscn -- "--through=$through"
	fi
}

full_gate() {
	run_gate "smoke" --expect "$EXPECTED_SMOKE" \
		"$GODOT" --headless --path . res://tools/smoke_test.tscn
	run_gate "playthrough" --expect "$EXPECTED_PLAYTHROUGH" \
		"$GODOT" --headless --path . res://tools/playthrough_test.tscn
	run_gate "resources" --expect "$EXPECTED_RESOURCES" \
		"$GODOT" --headless --path . -s res://tools/validate_resources.gd
	run_gate "scenes" --expect "$EXPECTED_SCENES" \
		"$GODOT" --headless --path . -s res://tools/validate_scenes.gd
	run_gate "blueprints" --expect "$EXPECTED_BLUEPRINTS" \
		"$GODOT" --headless --path . --script res://tools/blueprint_check.gd
	run_docs
}

case "${1:-}" in
	fast)
		case "${2:-}" in
			movement) run_smoke_prefix movement_tech "$EXPECTED_MOVEMENT" ;;
			data) run_gate "resources" --expect "$EXPECTED_RESOURCES" "$GODOT" --headless --path . -s res://tools/validate_resources.gd
				run_gate "blueprints" --expect "$EXPECTED_BLUEPRINTS" "$GODOT" --headless --path . --script res://tools/blueprint_check.gd ;;
			scenes) run_gate "scenes" --expect "$EXPECTED_SCENES" "$GODOT" --headless --path . -s res://tools/validate_scenes.gd ;;
			docs) run_docs ;;
			*) usage ;;
		esac
		;;
	smoke)
		shift
		run_gate "smoke" \
			"$GODOT" --headless --path . res://tools/smoke_test.tscn -- "$@"
		;;
	full)
		full_gate
		;;
	*) usage ;;
esac

echo
echo "== summary =="
for result in "${RESULTS[@]}"; do
	echo "  $result"
done
echo "  logs: $LOG_DIR"
if [ "$FAILURES" -ne 0 ]; then
	echo "GATES FAILED ($FAILURES)" >&2
	exit 1
fi
echo "ALL GATES PASSED"
