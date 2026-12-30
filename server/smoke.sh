#!/bin/bash
# Plays one short match of bots in a server image and passes when the server
# finished it and exited by itself.
#
#   server/smoke.sh <image tag>
set -uo pipefail

TAG="${1:?usage: server/smoke.sh <image tag>}"
MATCH='{"team_size": 3, "num_periods": 1, "period_duration": 20, "ot_enabled": false, "fill_bots": true}'
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT

# Off the network, because a release build files its telemetry.
timeout 240 docker run --rm --network none --cpus 1 --memory 2g \
  -e MITTS_MATCH_CONFIG="$MATCH" "$TAG" > "$LOG" 2>&1
CODE=$?
grep -E '^\[server\]|ERROR' "$LOG" | sort | uniq -c
if [ "$CODE" -ne 0 ] || grep -q '^SCRIPT ERROR' "$LOG"; then
  echo "[smoke] failed with exit code $CODE" >&2
  tail -40 "$LOG" >&2
  exit 1
fi
