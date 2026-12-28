#!/bin/bash
# How good each club is: every club against every other in all-bot matches, both
# ways round, and whether the spread is more than luck. Wraps tools/club_rate.gd
# and adds the matches up with tools/club_rate_report.py. Headless; hours for a
# full run, so a match already in the out directory is not played again: stop it
# whenever and run it again to carry on.
#
#   .claude/hooks/rate-clubs.sh               # 5v5, two passes (each pair home and away), 360 s of live play a match
#   .claude/hooks/rate-clubs.sh 3 4 360       # size, passes, seconds a match
#   RATE_JOBS=2 .claude/hooks/rate-clubs.sh   # matches at once (default: the cores)
#   RATE_DIFFICULTY=2 RATE_RULES=2 ...        # Hard bots and goalies, NHL rules (default Normal and Arcade, a season's own)
#   RATE_OUT=/tmp/rate ...                    # where the results go; one directory a setting
#   python3 tools/club_rate_report.py .preview/club_rate/5v5/*.log   # what a run has so far
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[rate-clubs] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
SIZE="${1:-5}"
PASSES="${2:-2}"
SECONDS_LIVE="${3:-360}"
OUT="${RATE_OUT:-$POSIX_DIR/.preview/club_rate/${SIZE}v${SIZE}}"
JOBS="${RATE_JOBS:-$(nproc 2>/dev/null || echo 4)}"
CLUBS="$(python3 -c "import json,sys; print(len(json.load(open(sys.argv[1], encoding='utf-8'))['teams']))" \
  "$POSIX_DIR/data/team_colors.json")"
mkdir -p "$OUT"
export PROJECT_DIR GODOT SIZE SECONDS_LIVE OUT
export DIFFICULTY="${RATE_DIFFICULTY:-1}" RULES="${RATE_RULES:-1}"

play() {
  local data log="$OUT/pass$1_home$2_away$3.log"
  if grep -q "RESULT" "$log" 2>/dev/null; then
    return 0
  fi
  data="$(mktemp -d)"
  # 30 frames a second: play is on the tick, and three ticks a frame leaves out
  # most of what is only drawn.
  XDG_DATA_HOME="$data" APPDATA="$data" "$GODOT" --headless --path "$PROJECT_DIR" \
    --audio-driver Dummy --fixed-fps 30 -s res://tools/club_rate.gd -- \
    --home="$2" --away="$3" --team-size="$SIZE" --seconds="$SECONDS_LIVE" \
    --difficulty="$DIFFICULTY" --rules="$RULES" > "$log" 2>&1 || true
  rm -rf "$data"
}
export -f play

for ((p = 0; p < PASSES; p++)); do
  for ((i = 0; i < CLUBS; i++)); do
    for ((j = i + 1; j < CLUBS; j++)); do
      if (((i + j + p) % 2 == 0)); then echo "$p $i $j"; else echo "$p $j $i"; fi
    done
  done
done | xargs -P "$JOBS" -n 3 bash -c 'play "$@"' _
python3 "$POSIX_DIR/tools/club_rate_report.py" "$OUT"/*.log
