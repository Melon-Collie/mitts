#!/bin/bash
# Renders sheets of heads (every option of every feature, the marks, the presets,
# random looks, the hair and beards, the skin tones, the face gear, the helmets) into
# .preview/face/. Wraps tools/face_capture.gd; see that file for the knobs.
#
#   .claude/hooks/render-face.sh                        # every sheet, helmeted
#   .claude/hooks/render-face.sh features,marks         # named sheets
#   FACE_PREVIEW_BARE=1 .claude/hooks/render-face.sh    # the helmets off
#
# Godot's own --headless is a DUMMY renderer: it draws nothing and captures
# come back blank. Without a GPU this runs under xvfb-run on the Compatibility
# renderer and Mesa's software rasterizer, same as render-arena.sh.
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi

GODOT="${GODOT_BIN:-}"
if [ -z "$GODOT" ]; then
  GODOT="$(command -v godot || true)"
fi
if [ -z "$GODOT" ]; then
  echo "[render-face] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  echo "[render-face] (web sessions: run .claude/hooks/wait-for-godot.sh first)" >&2
  exit 1
fi

# A stale global class cache leaves every class_name the tool touches "not
# declared" — the same guard as run-gut.sh.
CACHE="$POSIX_DIR/.godot/global_script_class_cache.cfg"
if [ ! -f "$CACHE" ] \
    || [ -n "$(find "$POSIX_DIR/Scripts" -name '*.gd' -newer "$CACHE" -print -quit 2>/dev/null)" ]; then
  echo "[render-face] class cache stale — reimporting..." >&2
  "$GODOT" --headless --path "$PROJECT_DIR" --import --quit >/dev/null 2>&1 || true
fi

export FACE_PREVIEW_OUT="${FACE_PREVIEW_OUT:-$POSIX_DIR/.preview/face}"
if [ $# -gt 0 ]; then
  export FACE_PREVIEW_SHEETS="$1"
  shift
fi

RUNNER=()
if [ -z "${DISPLAY:-}" ] && command -v xvfb-run >/dev/null 2>&1; then
  RUNNER=(xvfb-run -a)
  export LIBGL_ALWAYS_SOFTWARE=1
fi

exec "${RUNNER[@]}" "$GODOT" --path "$PROJECT_DIR" \
  --rendering-driver opengl3 --rendering-method gl_compatibility \
  --audio-driver Dummy -s res://tools/face_capture.gd "$@"
