#!/bin/bash
# Rushes given up off faceoffs: an all-bot match, a draw at each of the nine dots
# in turn with both centres' bots taking it, and every carried blue-line entry in
# the eight seconds after the drop classed by the defenders goal-side of it, split
# by where the draw was for the side that rushed. Wraps tools/faceoff_rush.gd.
#
#   .claude/hooks/measure-faceoff-rushes.sh            # 5v5, 4 draws a dot
#   .claude/hooks/measure-faceoff-rushes.sh 3 8        # team size, draws a dot
#   FACEOFF_BOXED=3 .claude/hooks/measure-faceoff-rushes.sh 5   # team 1's LD in the
#                                                  # box (seats, comma-separated)
#   FACEOFF_FIRST_DOT=4 ...  # start at another dot: runs side by side then differ
#   RUSH_TRACE=1 ...   # a line a draw and an entry, and the seconds before a breakaway or odd-man rush
#   RUSH_OUT=/tmp/rush ...   # where the log goes
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[measure-faceoff-rushes] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${RUSH_OUT:-$POSIX_DIR/.preview/rush_hunt}"
mkdir -p "$OUT"
SIZE="${1:-5}"
ARGS=(--team-size="$SIZE" --trials="${2:-4}")
if [ -n "${FACEOFF_BOXED:-}" ]; then
  ARGS+=(--boxed="$FACEOFF_BOXED")
fi
if [ -n "${FACEOFF_FIRST_DOT:-}" ]; then
  ARGS+=(--first-dot="$FACEOFF_FIRST_DOT")
fi
if [ -n "${RUSH_TRACE:-}" ]; then
  ARGS+=(--trace)
fi
LOG="$OUT/faceoff_${SIZE}v${SIZE}_boxed_${FACEOFF_BOXED:-none}.log"

USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
XDG_DATA_HOME="$USER_DATA" APPDATA="$USER_DATA" "$GODOT" --headless --path "$PROJECT_DIR" \
  --audio-driver Dummy --fixed-fps 90 -s res://tools/faceoff_rush.gd -- "${ARGS[@]}" \
  > "$LOG" 2>&1 || true
grep -h "DRAWS SUMMARY" "$LOG" || echo "(no summary: see $LOG)"
