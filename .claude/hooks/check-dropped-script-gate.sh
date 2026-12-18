#!/bin/bash
# Proves a test script that does not compile turns a GUT run red. GUT drops such
# a file with a warning and runs the rest; tests/dropped_script_hook.gd (the
# post_run_script in .gutconfig.json) is what fails the run, and this runs GUT
# over a deliberately broken script to see that it still does.
#
#   .claude/hooks/check-dropped-script-gate.sh
#
# Exit 0 when the broken run failed and named the file, 1 when it passed or did
# not name it, 2 when it could not run.
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi

GODOT="${GODOT_BIN:-}"
if [ -z "$GODOT" ]; then
  GODOT="$(command -v godot || true)"
fi
if [ -z "$GODOT" ]; then
  echo "[dropped-script-gate] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 2
fi

FIXTURE_NAME="_dropped_script_fixture"
FIXTURE="$POSIX_DIR/tests/$FIXTURE_NAME"
rm -rf "$FIXTURE"
mkdir "$FIXTURE"
trap 'rm -rf "$FIXTURE"' EXIT

printf 'extends GutTest\n\n\nfunc test_runs() -> void:\n\tassert_true(true)\n' \
  > "$FIXTURE/test_loads.gd"
printf 'extends GutTest\n\n\nfunc test_never_runs() -> void:\n\tvar count: int = "not a number"\n\tassert_eq(count, 0)\n' \
  > "$FIXTURE/test_does_not_compile.gd"

LOG="$(mktemp)"
status=0
"$GODOT" --headless --path "$PROJECT_DIR" -s res://addons/gut/gut_cmdln.gd \
  "-gdir=res://tests/$FIXTURE_NAME" -gexit > "$LOG" 2>&1 || status=$?

named=0
grep -q "did not load.*$FIXTURE_NAME/test_does_not_compile.gd" "$LOG" && named=1
if [ "$status" -ne 0 ] && [ "$named" -eq 1 ]; then
  rm -f "$LOG"
  echo "[dropped-script-gate] ok: a script that does not compile fails the run."
  exit 0
fi

tail -30 "$LOG" >&2
rm -f "$LOG"
echo "[dropped-script-gate] a script that does not compile left the run at exit $status (file named: $named)." >&2
exit 1
