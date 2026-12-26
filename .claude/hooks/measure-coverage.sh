#!/bin/bash
# What the defence leaves open in its own zone, in all-bot matches: men open in
# the slot, men behind everybody, defenders with nobody while a man is
# nobody's, where each role stands on his man, and free cuts across the net.
# Wraps tools/coverage_hunt.gd and adds the matches up with
# tools/coverage_report.py. Headless; a live minute takes over a minute.
#
#   .claude/hooks/measure-coverage.sh           # four matches at once, 240 s of live play each
#   .claude/hooks/measure-coverage.sh 2 60      # matches, seconds each
#   COVERAGE_TRACE=1 .claude/hooks/measure-coverage.sh   # a line for every man left open
#   COVERAGE_OUT=/tmp/cov .claude/hooks/measure-coverage.sh   # where the logs go
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[measure-coverage] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${COVERAGE_OUT:-$POSIX_DIR/.preview/coverage}"
mkdir -p "$OUT"
rm -f "$OUT"/match_*.log
MATCHES="${1:-4}"
SECONDS_LIVE="${2:-240}"
TRACE=()
if [ -n "${COVERAGE_TRACE:-}" ]; then
  TRACE=(--trace)
fi

USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
for i in $(seq 1 "$MATCHES"); do
  mkdir -p "$USER_DATA/$i"
  XDG_DATA_HOME="$USER_DATA/$i" APPDATA="$USER_DATA/$i" "$GODOT" --headless --path "$PROJECT_DIR" \
    --audio-driver Dummy --fixed-fps 90 -s res://tools/coverage_hunt.gd -- \
    --seconds="$SECONDS_LIVE" "${TRACE[@]}" > "$OUT/match_$i.log" 2>&1 &
done
wait
python3 "$POSIX_DIR/tools/coverage_report.py" "$OUT"/match_*.log
