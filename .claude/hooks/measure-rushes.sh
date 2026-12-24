#!/bin/bash
# Rush chances in an all-bot match: every carried blue-line entry classed by
# the defenders goal-side of it (breakaway, odd, even, covered), the nearest
# defender's gap and pace, how it ended, and a summary a minute. Wraps
# tools/rush_hunt.gd. Headless; runs the sim as fast as the CPU allows.
#
#   .claude/hooks/measure-rushes.sh             # 3v3, 600 s of live play
#   .claude/hooks/measure-rushes.sh 5 300       # team size, seconds
#   RUSH_TRACE=1 .claude/hooks/measure-rushes.sh   # a line an entry, and every
#                                                  # skater before each breakaway
#   RUSH_OUT=/tmp/rush .claude/hooks/measure-rushes.sh   # where the log goes
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[measure-rushes] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${RUSH_OUT:-$POSIX_DIR/.preview/rush_hunt}"
mkdir -p "$OUT"
SIZE="${1:-3}"
SECONDS_LIVE="${2:-600}"
TRACE=()
if [ -n "${RUSH_TRACE:-}" ]; then
  TRACE=(--trace)
fi
LOG="$OUT/rush_${SIZE}v${SIZE}.log"

USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
XDG_DATA_HOME="$USER_DATA" APPDATA="$USER_DATA" "$GODOT" --headless --path "$PROJECT_DIR" \
  --audio-driver Dummy --fixed-fps 90 -s res://tools/rush_hunt.gd -- \
  --team-size="$SIZE" --seconds="$SECONDS_LIVE" "${TRACE[@]}" > "$LOG" 2>&1 || true
grep -h "SUMMARY" "$LOG" || echo "(no summary: see $LOG)"
