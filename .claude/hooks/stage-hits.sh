#!/bin/bash
# Staged hits on a puck carrier: the local skater, on a script, throws a timed
# check into a bot carrying the puck from every side at two paces, then goes
# for the puck. Wraps tools/hit_stage.gd; prints each trial (what the hit did,
# where the puck came loose, who had it next and when) and a summary. Headless;
# runs the sim as fast as the CPU allows.
#
#   .claude/hooks/stage-hits.sh             # the man who was hit lies there
#   .claude/hooks/stage-hits.sh --fight     # he goes back for the puck
#   .claude/hooks/stage-hits.sh --only="from 90"
#   HIT_STAGE_TRACE=1 .claude/hooks/stage-hits.sh --only="from 90"   # the race, 18 times a second
#   STAGE_OUT=/tmp/stage .claude/hooks/stage-hits.sh   # where the log goes
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[stage-hits] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
OUT="${STAGE_OUT:-$POSIX_DIR/.preview/hit_stage}"
mkdir -p "$OUT"
NAME="hits"
for a in "$@"; do
  [ "$a" = "--fight" ] && NAME="hits_fight"
done
USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
XDG_DATA_HOME="$USER_DATA" APPDATA="$USER_DATA" "$GODOT" --headless --path "$PROJECT_DIR" \
  --audio-driver Dummy --fixed-fps 90 -s res://tools/hit_stage.gd -- "$@" \
  > "$OUT/$NAME.log" 2>&1 || true
grep -h "\[hit-stage\]" "$OUT/$NAME.log" || echo "(nothing staged: see $OUT/$NAME.log)"
