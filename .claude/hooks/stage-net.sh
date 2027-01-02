#!/bin/bash
# A host and a client, each a headless process, joined over loopback and played
# through a real match with the client's skater on a script. Wraps
# tools/net_pair.gd; prints each side's `[net-pair]` lines. Real time, not
# --fixed-fps: the clock sync reads the wall clock. Logs to .preview/net_pair/.
#
#   .claude/hooks/stage-net.sh                  # skate: 4 s, each side's distance
#   .claude/hooks/stage-net.sh catch 4          # a staged touch at latency preset 4
#       catch | hard-catch | tip | hot          the puck slid across his still blade
#       hop                                     flipped in to land just short of his blade
#       hit-hop                                 the same with his blade swung at it
#       feet | feet-hard                        slid into his feet: a kick to his blade, a shot
#       dangle-catch | dangle-hard              his cursor swinging across its line
#       skate-catch | skate-hard | skate-tip    fed across his line as he skates laps
#       hit | hit-still                         left click held without the puck
#       poke | poke-dangle | poke-skate | poke-pass
#                                               sweeping the puck off the host's skater:
#                                               stood still, dangling it, skating it by,
#                                               passing it off as the blade closes
#       block                                   the puck slid into his kneeling block
#       lift                                    hooking under the carrier's shaft: the
#                                               stick lift's strip and its claim
#       check                                   skating laps through him, hit button down
#       track                                   the host's skater skates set patterns;
#                                               how far the client draws him from there
#                                               (sweep-fade.sh sweeps the prediction's
#                                               intent fade over it)
#       self                                    the client skates those patterns: its
#                                               own body against the host's copy of it
#       watch                                   a match among bots, the client standing:
#                                               how late it draws their catches and
#                                               releases, how far its puck and their
#                                               sticks are from the host's. Play a minute
#                                               or more (NET_SECONDS), and nothing else
#                                               on the machine: load reads as latency
#       pause                                   self, and the host pauses the match and
#                                               resumes it: the client's clock and its
#                                               own skater before and after
#       join-pause                              the host starts alone and pauses; the
#                                               client joins the pause and skates on
#                                               the resume
#       break                                   a short period with NET_TRIALS saves and
#                                               hits in it, and the break after: its length, each
#                                               clip of the reel and the next period, as
#                                               each side has them
#       drop-in                                 the client joins a match full of bots,
#                                               takes a seat at the next whistle and
#                                               leaves; who each side has in which seat
#       drop-back                               the same, and he drops with stats to his
#                                               name and gets his seat back; the stat
#                                               callouts each side shows for it
#       party                                   the client joins the host's free play and
#                                               they go to a lobby, its match and back
#                                               together; where each side is at every stop
#       party-cup | party-season                the same into a tournament or a season:
#                                               its game, free play, and continuing it
#       party-handover                          three together: the leader's game crashes in
#                                               a match, the next one leads the rest in his
#                                               free play and leaves in his turn
#       party-visit                             one joins a stranger's game on his machine,
#                                               his friend follows, the leader takes both
#                                               home, they go again and the stranger ends it
#       party-invite                            a leader brings his party to a friend's
#       server                                  a party to a dedicated server, a third
#                                               process, and home again; one of them
#                                               drops out and gets his seat back
#       server-ask                              the same trip, the server asked for as a
#                                               player's game asks: the real backend
#                                               function, a stand-in for Edgegap, the
#                                               image in Docker (server/README.md)
#       server-cup | server-season              the same chain with this checkout's server
#                                               for the image: Start in a tournament's or
#                                               a season's lobby, its game to the end, and
#                                               both back in the lobby with the result
#       server-season-leave                     the leader leaves it for free play instead
#       server-open                             a leader alone at a server's open match,
#                                               a stranger who joins it from its listing,
#                                               and the leader going home without him
#       server-remove                           the same, the leader putting him out
#       server-visit                            the same, a party of two joining it and
#                                               going home together (a fourth process)
#       server-invite                           a match that is not open: a friend is
#                                               refused without its invite, joins with
#                                               it and goes home when the leader does
#       shot | slap                             handed the puck, he shoots it wide of the
#                                               far net; the goalie's drawing with it
#       onetimer | onetimer-late                a feed slid through his circle, the swing
#                                               let go a downswing ahead of it or as it
#                                               gets there
#   .claude/hooks/stage-net.sh all "0 4 6"      every scenario at each
#                                               preset, to .preview/net_pair_all.md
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
# A stale global class cache leaves every class_name the tool touches "not
# declared", and a side whose scripts did not parse runs on with nothing to do
# and never exits — the same guard as run-gut.sh.
CACHE="$POSIX_DIR/.godot/global_script_class_cache.cfg"
if [ ! -f "$CACHE" ] \
    || [ -n "$(find "$POSIX_DIR/Scripts" "$POSIX_DIR/tools" -name '*.gd' -newer "$CACHE" -print -quit 2>/dev/null)" ]; then
  echo "[stage-net] class cache stale — reimporting..." >&2
  "$GODOT" --headless --path "$PROJECT_DIR" --import --quit >/dev/null 2>&1 || true
fi
SCENARIO="${1:-skate}"
LATENCY="${2:-0}"
PORT="${NET_PORT:-24565}"

if [ "$SCENARIO" = "all" ]; then
  ALL_OUT="$(dirname "$0")/../../.preview/net_pair_all.md"
  mkdir -p "$(dirname "$ALL_OUT")"
  : > "$ALL_OUT"
  for preset in ${2:-0 4}; do
    for touch in catch hard-catch hop hit-hop feet feet-hard tip hot dangle-catch dangle-hard skate-catch skate-hard skate-tip hit hit-still block poke poke-dangle poke-skate poke-pass lift check; do
      "$0" "$touch" "$preset" | grep -v "^\[" >> "$ALL_OUT" || true
    done
  done
  grep -E "^###|^agreed|^client:" "$ALL_OUT"
  exit 0
fi
SECONDS_LIVE="${NET_SECONDS:-4}"
OUT="$POSIX_DIR/.preview/net_pair"
mkdir -p "$OUT"
rm -f "$OUT"/*.jsonl "$OUT"/*.log
# The stand-in for Steam's lobbies (tools/file_lobby.gd).
rm -rf "$OUT/lobbies"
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

# The server scenario's third process, launched as a container launches it.
SERVER_PID=""
SERVER_CONFIG=""
case "$SCENARIO" in
  server)
    SERVER_CONFIG='{"team_size": 3, "num_periods": 1, "period_duration": 15, "ot_enabled": false,
      "fill_bots": true, "leader": "76561197960265729", "seats": [{"team": 0, "slot": 0, "steam_id": "76561197960265729"},
      {"team": 0, "slot": 2, "steam_id": "76561197960265730"}]}' ;;
  server-open | server-remove | server-visit)
    SERVER_CONFIG='{"team_size": 3, "num_periods": 3, "period_duration": 15, "ot_enabled": false,
      "fill_bots": true, "open": true, "goes_on": true, "leader": "76561197960265729",
      "seats": [{"team": 0, "slot": 0, "steam_id": "76561197960265729"}]}' ;;
  server-invite)
    SERVER_CONFIG='{"team_size": 3, "num_periods": 3, "period_duration": 15, "ot_enabled": false,
      "fill_bots": true, "invite_code": "friend", "leader": "76561197960265729",
      "seats": [{"team": 0, "slot": 0, "steam_id": "76561197960265729"}]}' ;;
esac
if [ -n "$SERVER_CONFIG" ]; then
  SERVER_DATA="$(mktemp -d)"
  (
    XDG_DATA_HOME="$SERVER_DATA" APPDATA="$SERVER_DATA" MITTS_PORT="$((PORT + 1))" \
      MITTS_MATCH_CONFIG="$SERVER_CONFIG" \
      "$GODOT" --headless --path "$PROJECT_DIR" --audio-driver Dummy -- --server > "$OUT/server.log" 2>&1 \
      && code=0 || code=$?
    echo "[server] exit code $code" >> "$OUT/server.log"
    rm -rf "$SERVER_DATA"
  ) &
  SERVER_PID=$!
fi
# The chain a player's request goes through, with the server in its container.
FAKE_PID=""
FAKE_IMAGE=""
case "$SCENARIO" in
  server-ask) FAKE_IMAGE="${SERVER_IMAGE:-mitts-server:test}" ;;
  server-cup | server-season | server-season-leave) FAKE_IMAGE="local" ;;
esac
if [ -n "$FAKE_IMAGE" ]; then
  export MITTS_SERVER_VERSION="0.1.1"
  GODOT="$GODOT" node --experimental-strip-types "$POSIX_DIR/server/fake_edgegap.mjs" "$((PORT + 1))" \
    "$FAKE_IMAGE" "$OUT/server.log" > "$OUT/edgegap.log" 2>&1 &
  FAKE_PID=$!
fi

side host &
HOST_PID=$!
for _ in $(seq 1 120); do
  grep -q "\[net-pair\] listening\|Parse Error" "$OUT/host.log" 2>/dev/null && break
  sleep 0.5
done
if ! grep -q "\[net-pair\] listening" "$OUT/host.log"; then
  echo "[stage-net] the host never came up; its first errors:" >&2
  grep -m 5 "SCRIPT ERROR" "$OUT/host.log" >&2 || true
  pkill -P "$HOST_PID" 2>/dev/null || true
  [ -n "$SERVER_PID" ] && pkill -P "$SERVER_PID" 2>/dev/null || true
  [ -n "$FAKE_PID" ] && kill "$FAKE_PID" 2>/dev/null || true
  exit 1
fi
side client &
CLIENT_PID=$!
FRIEND_PID=""
THREE="server-visit party-handover party-visit party-invite"
if [[ " $THREE " == *" $SCENARIO "* ]]; then
  for _ in $(seq 1 120); do
    grep -q "\[net-pair\] listening" "$OUT/client.log" 2>/dev/null && break
    sleep 0.5
  done
  side friend &
  FRIEND_PID=$!
fi
wait "$HOST_PID" "$CLIENT_PID" $FRIEND_PID $SERVER_PID
if [ -n "$FAKE_PID" ]; then
  # Killing the container is the last thing it is asked for.
  sleep 3
  kill "$FAKE_PID" 2>/dev/null
  cat "$OUT/edgegap.log"
fi
if [ -n "$SERVER_PID" ]; then
  grep "^\[server\]" "$OUT/server.log"
fi
grep -h "\[net-pair\]" "$OUT/host.log" "$OUT/client.log" ${FRIEND_PID:+"$OUT/friend.log"} || true
if [ -f "$OUT/host.jsonl" ] && [ -f "$OUT/client.jsonl" ]; then
  REPORT=net_pair_report.py
  [ "$SCENARIO" = watch ] && REPORT=net_watch_report.py
  python3 "$POSIX_DIR/tools/$REPORT" "$OUT/host.jsonl" "$OUT/client.jsonl"
fi
echo "[stage-net] logs in $OUT"
