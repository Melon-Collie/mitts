#!/bin/bash
# Exports the game for Linux and builds the dedicated server's image from it.
#
#   server/build.sh mitts-server:test
#   docker run --rm -p 24600:24600/udp -e MITTS_MATCH_CONFIG="$(cat match.json)" mitts-server:test
#
# Needs Docker, Godot (GODOT_BIN, or `godot` on PATH) with the Linux release
# export template, and the release kernels built (native/README.md): Godot fails
# the export without them.
set -euo pipefail

TAG="${1:?usage: server/build.sh <image tag>}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
[ -n "$GODOT" ] || { echo "[server] Godot not found. Set GODOT_BIN." >&2; exit 1; }

EXPORT_DIR="$REPO_DIR/server/build"
rm -rf "$EXPORT_DIR"
mkdir -p "$EXPORT_DIR"
"$GODOT" --headless --path "$REPO_DIR" --export-release "Linux/X11" "$EXPORT_DIR/mitts.x86_64"

# Godot reports a failed export with exit code 0.
for needed in mitts.x86_64 mitts.pck libmitts_native.linux.template_release.x86_64.so; do
  [ -f "$EXPORT_DIR/$needed" ] || { echo "[server] the export has no $needed" >&2; exit 1; }
done
cp "$REPO_DIR/LICENSES.txt" "$EXPORT_DIR/"
docker build -t "$TAG" "$REPO_DIR/server"
