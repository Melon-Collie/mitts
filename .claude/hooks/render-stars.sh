#!/bin/bash
# Renders the match's star graphics with a made-up roster and no match behind
# them: the opening lineups (lineup3, lineup5) and the three stars (stars,
# stars_one), and every pose at once (poses), on the renderer the game ships. tools/star_moments_runner.gd.
#
#   .claude/hooks/render-stars.sh               # every shot, into ./.preview/stars
#   .claude/hooks/render-stars.sh lineup5       # named shots only
#   STARS_SIZE=1280x720 ...                     # default 1920x1080
#
# Without a display this needs Mesa's software Vulkan (mesa-vulkan-drivers).
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[render-stars] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi

ARGS=(--out="${STARS_OUT:-$POSIX_DIR/.preview/stars}")
if [ $# -gt 0 ]; then
  ARGS+=(--only="$1")
  shift
fi

# First-run Video defaults, never the machine's own.
USER_DATA="$(mktemp -d)"
trap 'rm -rf "$USER_DATA"' EXIT
export XDG_DATA_HOME="$USER_DATA" APPDATA="$USER_DATA"

RUNNER=()
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null 2>&1; then
  RUNNER=(xvfb-run -a -s "-screen 0 1920x1080x24")
  LVP=/usr/share/vulkan/icd.d/lvp_icd.json
  if [ ! -f "$LVP" ]; then
    echo "[render-stars] no display and no lavapipe ($LVP): install mesa-vulkan-drivers." >&2
    exit 1
  fi
  export VK_ICD_FILENAMES="$LVP"
fi

"${RUNNER[@]}" "$GODOT" --path "$PROJECT_DIR" \
  --rendering-driver vulkan --rendering-method forward_plus \
  --audio-driver Dummy --windowed --resolution "${STARS_SIZE:-1920x1080}" \
  -s res://tools/star_moments.gd -- "${ARGS[@]}" "$@"
