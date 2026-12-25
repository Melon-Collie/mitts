#!/bin/bash
# Draws the four generated goalie fields (shot, rebound, screen, tip) as one
# page to open in a browser. Wraps tools/field_map_export.gd; the page is
# tools/field_map.html.
#
#   .claude/hooks/render-fields.sh          # the fields as they are
#   .claude/hooks/render-fields.sh main     # and against a git revision's
#
# Headless and about ten seconds: nothing is measured here. Into
# ./.preview/fields/index.html.
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else echo "$1"; fi; }

GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[render-fields] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  echo "[render-fields] (web sessions: run .claude/hooks/wait-for-godot.sh first)" >&2
  exit 1
fi

# A stale global class cache leaves every class_name the tool touches "not
# declared" — the same guard as run-gut.sh.
CACHE="$POSIX_DIR/.godot/global_script_class_cache.cfg"
if [ ! -f "$CACHE" ] \
    || [ -n "$(find "$POSIX_DIR/Scripts" "$POSIX_DIR/tools" -name '*.gd' -newer "$CACHE" -print -quit 2>/dev/null)" ]; then
  echo "[render-fields] class cache stale — reimporting..." >&2
  "$GODOT" --headless --path "$(native "$POSIX_DIR")" --import --quit >/dev/null 2>&1 || true
fi

OUT="$POSIX_DIR/.preview/fields"
mkdir -p "$OUT"
export FIELD_MAP_BEFORE=""
if [ $# -gt 0 ]; then
  mkdir -p "$OUT/before"
  for field in shot rebound screen tip; do
    git -C "$POSIX_DIR" show "$1:Scripts/domain/ai/generated/${field}_field_data.gd" > "$OUT/before/${field}_field_data.gd"
  done
  FIELD_MAP_BEFORE="$(native "$OUT/before")"
fi
FIELD_MAP_OUT="$(native "$OUT/index.html")"
export FIELD_MAP_OUT
"$GODOT" --headless --path "$(native "$POSIX_DIR")" -s res://tools/field_map_export.gd 2>&1 | grep -E "^\[field-map\]|SCRIPT ERROR|cannot write"
echo "[render-fields] $OUT/index.html"
