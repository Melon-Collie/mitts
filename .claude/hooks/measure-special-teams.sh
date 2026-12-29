#!/bin/bash
# What a power play is worth: an all-bot 5v5 under NHL rules, once with team 1
# held a man short all match and once at even strength, side by side. Wraps
# tools/special_teams.gd; prints each run's SUMMARY (team 0 first: goals, shots
# on goal and xG a minute, the puck's share in each end, and how each of its
# possessions in the attacking zone ended). Headless; the sim runs at about half
# real time, both runs at once.
#
#   .claude/hooks/measure-special-teams.sh             # 600 live seconds each
#   .claude/hooks/measure-special-teams.sh 240         # live seconds each
#   .claude/hooks/measure-special-teams.sh 240 --difficulty=1 --no-shape
#   STAGE_OUT=/tmp/st .claude/hooks/measure-special-teams.sh   # where the logs go
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[measure-special-teams] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${STAGE_OUT:-$POSIX_DIR/.preview/special_teams}"
mkdir -p "$OUT"
SECONDS_EACH="${1:-600}"
shift || true

pids=()
for mode in pp even; do
  (
    USER_DATA="$(mktemp -d)"
    trap 'rm -rf "$USER_DATA"' EXIT
    XDG_DATA_HOME="$USER_DATA" APPDATA="$USER_DATA" "$GODOT" --headless --path "$PROJECT_DIR" \
      --audio-driver Dummy --fixed-fps 90 -s res://tools/special_teams.gd -- \
      --mode="$mode" --seconds="$SECONDS_EACH" "$@" > "$OUT/$mode.log" 2>&1 || true
  ) &
  pids+=($!)
done
wait "${pids[@]}"
for mode in pp even; do
  echo "== $mode"
  grep -h "SUMMARY" "$OUT/$mode.log" || echo "(no summary: see $OUT/$mode.log)"
done
