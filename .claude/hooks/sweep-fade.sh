#!/bin/bash
# How far a client draws a remote skater from where the host has him, by how
# long the forward prediction holds his intent
# (Constants.FORWARD_PREDICT_INTENT_DECAY_TICKS). Runs stage-net.sh's `track`
# scenario at each value and latency preset and writes one table a pattern to
# .preview/fade_sweep.md. The constant is rewritten in place for each run and
# put back on exit, so run it on a clean Scripts/game/constants.gd.
#
#   .claude/hooks/sweep-fade.sh "0 2 4 6 8 12" "1 2 3 4"    # values, presets
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
FILE="$ROOT/Scripts/game/constants.gd"
NAME="FORWARD_PREDICT_INTENT_DECAY_TICKS"
VALUES="${1:-0 2 4 6 8 12}"
PRESETS="${2:-1 2 3 4}"
OUT="$ROOT/.preview/fade_sweep.md"
RAW="$ROOT/.preview/fade_sweep.raw"

cp "$FILE" "$FILE.sweep-backup"
trap 'mv "$FILE.sweep-backup" "$FILE"' EXIT
mkdir -p "$(dirname "$OUT")"
: > "$RAW"
for value in $VALUES; do
  sed -i -E "s/^(const $NAME: int = )[0-9]+/\1$value/" "$FILE"
  grep -q "^const $NAME: int = $value\$" "$FILE" || { echo "[sweep-fade] $NAME not found" >&2; exit 1; }
  for preset in $PRESETS; do
    "$(dirname "$0")/stage-net.sh" track "$preset" \
      | awk -v v="$value" -v p="$preset" -F'|' \
          '/^\| (laps|cuts|stops|circle) /{gsub(/ /,"",$2); print v, p, $2, $3, $4, $5, $6, $7}
           /^track:/{print v, p, "all", $0}' >> "$RAW"
  done
done
python3 "$ROOT/tools/fade_sweep_table.py" "$RAW" > "$OUT"
cat "$OUT"
