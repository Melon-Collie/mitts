#!/bin/bash
# A host and a client, each a headless process, joined over loopback and played
# through a real match with the client's skater on a script. Wraps
# tools/net_pair.gd; prints each side's `[net-pair]` lines. Real time, not
# --fixed-fps: the clock sync reads the wall clock. Logs to .preview/net_pair/.
#
#   .claude/hooks/stage-net.sh                  # skate: 4 s, each side's distance
#   .claude/hooks/stage-net.sh catch 4          # a staged touch at latency preset 4
#       catch | hard-catch | tip | hot          the puck slid across his still blade
#       presets 0 (off) to 6, NetworkSimManager.PRESETS; 4 is ~100 ms RTT
#   NET_TRIALS=10 NET_SECONDS=8 NET_PORT=24570 .claude/hooks/stage-net.sh
#
# A staged touch writes each side's trace beside the logs and reports the two
# joined (tools/net_pair_report.py).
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
SCENARIO="${1:-skate}"
LATENCY="${2:-0}"
PORT="${NET_PORT:-24565}"
SECONDS_LIVE="${NET_SECONDS:-4}"
OUT="$POSIX_DIR/.preview/net_pair"
mkdir -p "$OUT"
rm -f "$OUT"/*.jsonl "$OUT"/*.log
NATIVE_OUT="$OUT"
if command -v cygpath >/dev/null 2>&1; then
  NATIVE_OUT="$(cygpath -w "$OUT")"
fi

side() {
  local role="$1" data
  data="$(mktemp -d)"
  XDG_DATA_HOME="$data" APPDATA="$data" "$GODOT" --headless --path "$PROJECT_DIR" \
    --audio-driver Dummy -s res://tools/net_pair.gd -- \
    --role="$role" --port="$PORT" --seconds="$SECONDS_LIVE" --scenario="$SCENARIO" \
    --latency="$LATENCY" --trials="${NET_TRIALS:-6}" --out="$NATIVE_OUT" \
    > "$OUT/$role.log" 2>&1 || true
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
if [ -f "$OUT/host.jsonl" ] && [ -f "$OUT/client.jsonl" ]; then
  python3 "$POSIX_DIR/tools/net_pair_report.py" "$OUT/host.jsonl" "$OUT/client.jsonl"
fi
echo "[stage-net] logs in $OUT"
