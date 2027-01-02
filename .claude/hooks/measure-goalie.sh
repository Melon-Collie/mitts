#!/bin/bash
# The goalie's save percentage in all-bot play, every shot faced and how he met
# it: by the play that made the chance, the range, what he was doing, and why
# each goal beat him. Wraps tools/goalie_hunt.gd and goalie_hunt_report.py.
# Headless; a match gives a dozen or two shots, so read a change over a hundred
# or more (the report prints the standard error).
#
#   .claude/hooks/measure-goalie.sh           # two matches at 3v3 and two at 5v5, 240 s of live play each
#   .claude/hooks/measure-goalie.sh "3" 240   # team size of each match, seconds each
#   GOALIE_TIER=2 BOT_TIER=2 ...              # 0 easy, 1 normal, 2 hard (goalie 1, bots 2 by default)
#   GOALIE_OUT=/tmp/g ...                     # where the logs go
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[measure-goalie] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${GOALIE_OUT:-$POSIX_DIR/.preview/goalie}"
mkdir -p "$OUT"
rm -f "$OUT"/match_*.log
SIZES="${1:-3 3 5 5}"
SECONDS_LIVE="${2:-240}"

USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
i=0
for size in $SIZES; do
  i=$((i + 1))
  mkdir -p "$USER_DATA/$i"
  XDG_DATA_HOME="$USER_DATA/$i" APPDATA="$USER_DATA/$i" "$GODOT" --headless --path "$PROJECT_DIR" \
    --audio-driver Dummy --fixed-fps 90 -s res://tools/goalie_hunt.gd -- \
    --team-size="$size" --seconds="$SECONDS_LIVE" \
    --goalie="${GOALIE_TIER:-1}" --difficulty="${BOT_TIER:-2}" > "$OUT/match_$i.log" 2>&1 &
done
wait
python3 "$POSIX_DIR/tools/goalie_hunt_report.py" "$OUT"/match_*.log
