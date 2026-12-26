#!/bin/bash
# Regenerates the shot fields (Scripts/domain/ai/generated/shot_field*_data.gd):
# each goalie tier's open set, which the bots' shot odds are read from
# (docs/shot-currency-plan.md). Run it whenever the goalie changes;
# test_shot_field_is_current.gd fails until you do. Shards a tier's cells over
# SHARDS Godot processes (default: the core count), merges them, and goes on to
# the next of TIERS (GoalieSkillProfile.Difficulty; default Hard, Normal, Easy).
# Hours a tier on four cores, Hard the longest. A stopped run is resumed by
# running this again with the same SHARDS: each shard keeps the cells it already
# measured, unless the goalie's sources changed since. Each shard's log prints
# its count.
set -euo pipefail

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARDS="${SHARDS:-$(nproc 2>/dev/null || echo 4)}"
GEN=(-gdir=res://tests/instruments/ai -gselect=test_generate_shot_field)

# One run first, alone: it refreshes the class cache if it is stale, which the
# parallel shards must not all race to do.
bash "$HOOKS/run-gut.sh" "${GEN[@]}" -gunit_test_name=test_merge_the_shards >/dev/null 2>&1 || true

for tier in ${TIERS:-2 1 0}; do
  export MITTS_FIELD_TIER=$tier
  pids=()
  for ((i = 0; i < SHARDS; i++)); do
    MITTS_FIELD_SHARD=$i MITTS_FIELD_SHARDS=$SHARDS \
      bash "$HOOKS/run-gut.sh" "${GEN[@]}" -gunit_test_name=test_measure_a_shard \
      > "${TMPDIR:-/tmp}/shot_field_${tier}_shard_$i.log" 2>&1 &
    pids+=($!)
  done
  for pid in "${pids[@]}"; do
    wait "$pid"
  done
  MITTS_FIELD_MERGE=1 MITTS_FIELD_SHARDS=$SHARDS \
    bash "$HOOKS/run-gut.sh" "${GEN[@]}" -gunit_test_name=test_merge_the_shards
done
