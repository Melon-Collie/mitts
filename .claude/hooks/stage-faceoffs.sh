#!/bin/bash
# Staged faceoffs: in an all-bot match, a draw whistled at each end-zone dot in
# turn, won clean one way, and what every bot does in the five seconds after the
# drop. Wraps tools/faceoff_stage.gd; prints who took the draw and how long each
# bot stood after it, and with FACEOFF_TRACE=1 every bot's slot, agent state,
# position, speed and role target ten times a second. Headless, software-only.
#
#   .claude/hooks/stage-faceoffs.sh                    # 5v5, the defending centre takes it
#   .claude/hooks/stage-faceoffs.sh 3 attack-center    # team size, then the draw:
#       attack-center | defend-center   that side's centre takes it clean, all bots live
#       attack | defend                 drawn back to that side's defenseman, its bots standing
#       attack-wall | defend-wall       drawn to its man on the boards, its bots standing
#       natural                         both centres' bots take the draw
#   FACEOFF_TRIALS=4 FACEOFF_TRACE=1 .claude/hooks/stage-faceoffs.sh
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[stage-faceoffs] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
SIZE="${1:-5}"
WIN="${2:-defend-center}"
OUT="$POSIX_DIR/.preview/faceoff_stage"
mkdir -p "$OUT"
LOG="$OUT/stage_${SIZE}v${SIZE}_$WIN.log"
ARGS=(--team-size="$SIZE" --win="$WIN" --trials="${FACEOFF_TRIALS:-2}")
if [ -n "${FACEOFF_TRACE:-}" ]; then
  ARGS+=(--trace)
fi
USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
XDG_DATA_HOME="$USER_DATA" APPDATA="$USER_DATA" "$GODOT" --headless --path "$PROJECT_DIR" \
  --audio-driver Dummy --fixed-fps 90 -s res://tools/faceoff_stage.gd -- "${ARGS[@]}" \
  > "$LOG" 2>&1 || true
grep -h "\[faceoff\]" "$LOG" || echo "(no output: see $LOG)"
