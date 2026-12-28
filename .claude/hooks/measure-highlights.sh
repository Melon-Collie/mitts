#!/bin/bash
# How many saves and hits a period of all-bot play has that HighlightRules calls
# highlights, and how many are left once a play counts once. Wraps
# tools/highlight_hunt.gd. Headless; a live minute takes about a minute. One
# period is a handful of events, so run it longer before moving a bar.
#
#   .claude/hooks/measure-highlights.sh           # two matches at 3v3 and two at 5v5, 240 s of live play each
#   .claude/hooks/measure-highlights.sh "3" 240   # team size of each match, seconds each
#   HIGHLIGHT_OUT=/tmp/hl .claude/hooks/measure-highlights.sh   # where the logs go
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[measure-highlights] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${HIGHLIGHT_OUT:-$POSIX_DIR/.preview/highlights}"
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
    --audio-driver Dummy --fixed-fps 90 -s res://tools/highlight_hunt.gd -- \
    --team-size="$size" --seconds="$SECONDS_LIVE" > "$OUT/match_$i.log" 2>&1 &
done
wait
grep -h "SUMMARY" "$OUT"/match_*.log || echo "(no summary: see $OUT)"
