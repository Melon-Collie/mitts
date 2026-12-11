#!/bin/bash
# A host and a client, each a headless process, joined over loopback and played
# through a real match with the client's skater on a script. Wraps
# tools/net_pair.gd; prints each side's `[net-pair]` lines. Real time, not
# --fixed-fps: the clock sync reads the wall clock. Logs to .preview/net_pair/.
#
#   .claude/hooks/stage-net.sh            # 4 s of live play
#   NET_SECONDS=8 NET_PORT=24570 .claude/hooks/stage-net.sh
set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"
POSIX_DIR="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
  PROJECT_DIR="$(cygpath -w "$PROJECT_DIR")"
fi
GODOT="${GODOT_BIN:-$(command -v godot || true)}"
if [ -z "$GODOT" ]; then
  echo "[stage-net] Godot not found. Set GODOT_BIN, or add 'godot' to PATH." >&2
  exit 1
fi
PORT="${NET_PORT:-24565}"
SECONDS_LIVE="${NET_SECONDS:-4}"
OUT="$POSIX_DIR/.preview/net_pair"
mkdir -p "$OUT"

side() {
  local role="$1" data
  data="$(mktemp -d)"
  XDG_DATA_HOME="$data" APPDATA="$data" "$GODOT" --headless --path "$PROJECT_DIR" \
    --audio-driver Dummy -s res://tools/net_pair.gd -- \
    --role="$role" --port="$PORT" --seconds="$SECONDS_LIVE" > "$OUT/$role.log" 2>&1 || true
  rm -rf "$data"
}

side host &
HOST_PID=$!
for _ in $(seq 1 120); do
  grep -q "\[net-pair\] listening" "$OUT/host.log" 2>/dev/null && break
  sleep 0.5
done
side client &
CLIENT_PID=$!
wait "$HOST_PID" "$CLIENT_PID"
grep -h "\[net-pair\]" "$OUT/host.log" "$OUT/client.log" || true
echo "[stage-net] logs in $OUT"
