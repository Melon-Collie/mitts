#!/bin/bash
# What the bots do with a loose puck, by how high it is hopping: caught, bobbled,
# struck, turned aside or off their feet, and who had it next. Wraps
# tools/live_puck_hunt.gd and adds the matches up with tools/live_puck_report.py.
# Headless; the matches run side by side.
#
#   .claude/hooks/measure-live-pucks.sh            # two matches at 3v3 and two at 5v5, 240 s of live play each
#   .claude/hooks/measure-live-pucks.sh "3 5" 60   # team size of each match, seconds each
#   LIVE_PUCK_TRACE=1 .claude/hooks/measure-live-pucks.sh   # a line for every touch
#   LIVE_PUCK_OUT=/tmp/lp .claude/hooks/measure-live-pucks.sh   # where the logs go
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[measure-live-pucks] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${LIVE_PUCK_OUT:-$POSIX_DIR/.preview/live_pucks}"
mkdir -p "$OUT"
rm -f "$OUT"/match_*.log
SIZES="${1:-3 3 5 5}"
SECONDS_LIVE="${2:-240}"
TRACE=()
if [ -n "${LIVE_PUCK_TRACE:-}" ]; then
  TRACE=(--trace)
fi

USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
i=0
for size in $SIZES; do
  i=$((i + 1))
  mkdir -p "$USER_DATA/$i"
  XDG_DATA_HOME="$USER_DATA/$i" APPDATA="$USER_DATA/$i" "$GODOT" --headless --path "$PROJECT_DIR" \
    --audio-driver Dummy --fixed-fps 90 -s res://tools/live_puck_hunt.gd -- \
    --team-size="$size" --seconds="$SECONDS_LIVE" "${TRACE[@]}" > "$OUT/match_$i.log" 2>&1 &
done
wait
python3 "$POSIX_DIR/tools/live_puck_report.py" "$OUT"/match_*.log
