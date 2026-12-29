#!/bin/bash
# Renders how live play looks, on the renderer the game ships: the real arena and
# its lights, skaters in both kits, a keeper and a worn sheet, held still, so a
# before and an after differ only by the change. Shots are in
# tools/look_capture_runner.gd; each prints the ice's and the bowl's brightness.
#
#   .claude/hooks/render-look.sh                # every shot, into ./.preview/look
#   .claude/hooks/render-look.sh play,close     # named shots only
#   LOOK_OUT=/tmp/before .claude/hooks/render-look.sh
#   .claude/hooks/render-look.sh play "--try=soft:ice.subsurface_fade=0.05;env.tonemap_mode=2"
#   LOOK_SIZE=1920x1080 ...                     # default 1280x720, for speed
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
  echo "[render-look] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi

ARGS=(--out="${LOOK_OUT:-$POSIX_DIR/.preview/look}")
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
    echo "[render-look] no display and no lavapipe ($LVP): install mesa-vulkan-drivers." >&2
    exit 1
  fi
  export VK_ICD_FILENAMES="$LVP"
fi

"${RUNNER[@]}" "$GODOT" --path "$PROJECT_DIR" \
  --rendering-driver vulkan --rendering-method forward_plus \
  --audio-driver Dummy --windowed --resolution "${LOOK_SIZE:-1280x720}" \
  -s res://tools/look_capture.gd -- "${ARGS[@]}" "$@"
