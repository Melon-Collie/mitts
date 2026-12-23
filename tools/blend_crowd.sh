#!/bin/bash
# Builds the crowd's cheer, ooh, boo and roar takes from the recordings in
# Sounds/crowd/sources/ (which Godot does not import). The recordings are of
# different crowds in different rooms, so no take is one of them alone.
#
# Each cheer is all five recordings at once, a different one leading and the
# rest under it at their own levels and delays: one building, five ways.
# Each ooh is the crowd's shocked reaction with the gasp laid on its front,
# always under the crowd. Each boo is the booing with the groan's
# disappointment under it, so it starts as a let-down and turns on the call.
# Each roar is the front of a cheer take with the shocked reaction in it: a
# burst at a hit that is over almost as it starts.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=Sounds/crowd/sources
OUT=Sounds/crowd
CHEER_S=6.5
ROAR_S=2.3

# take, then a "source:dB:delay_ms" for each layer, the lead first
cheer() {
  local take=$1; shift
  local inputs=() graph="" mix="" n=0
  for layer in "$@"; do
    IFS=: read -r src db delay <<< "$layer"
    inputs+=(-i "$SRC/cheer_$src.wav")
    graph+="[$n:a]volume=${db}dB,adelay=${delay}:all=1[l$n];"
    mix+="[l$n]"
    n=$((n + 1))
  done
  ffmpeg -hide_banner -loglevel error -y "${inputs[@]}" -filter_complex \
    "${graph}${mix}amix=inputs=$n:duration=longest:normalize=0,atrim=0:$CHEER_S,afade=t=out:st=4:d=2.5" \
    -ar 48000 -ac 1 "$OUT/cheer_0$take.wav"
}

# take, the gasp's level against the crowd (dB), its delay (ms)
ooh() {
  ffmpeg -hide_banner -loglevel error -y -i "$SRC/shock.wav" -i "$SRC/gasp.wav" -filter_complex \
    "[1:a]volume=$2dB,adelay=$3:all=1[g];[0:a][g]amix=inputs=2:duration=first:normalize=0" \
    -ar 48000 -ac 1 "$OUT/ooh_0$1.wav"
}

# take, the groan's level against the booing (dB), the booing's delay (ms)
boo() {
  ffmpeg -hide_banner -loglevel error -y -i "$SRC/boo.wav" -i "$OUT/groan_01.wav" -filter_complex \
    "[0:a]adelay=$3:all=1[b];[1:a]volume=$2dB[g];[b][g]amix=inputs=2:duration=longest:normalize=0" \
    -ar 48000 -ac 1 "$OUT/boo_0$1.wav"
}

# take, the cheer take it is cut from, the shock's level against it (dB)
roar() {
  ffmpeg -hide_banner -loglevel error -y -i "$OUT/cheer_0$2.wav" -i "$SRC/shock.wav" -filter_complex \
    "[1:a]volume=$3dB[s];[0:a][s]amix=inputs=2:duration=first:normalize=0,atrim=0:$ROAR_S,afade=t=out:st=0.9:d=1.4" \
    -ar 48000 -ac 1 "$OUT/roar_0$1.wav"
}

cheer 1  1:0:0  2:-7:90   3:-9:40   4:-6:140  5:-8:60
cheer 2  2:0:0  3:-6:120  4:-8:30   5:-7:100  1:-9:70
cheer 3  3:0:0  4:-7:60   5:-9:110  1:-6:150  2:-9:20
cheer 4  4:0:0  5:-6:80   1:-8:110  2:-6:50   3:-7:160
cheer 5  5:0:0  1:-7:130  2:-9:30   3:-6:90   4:-8:50

ooh 1 -12 0
ooh 2 -9 60
ooh 3 -6 20
ooh 4 -3 90

boo 1 -9 0
boo 2 -6 150
boo 3 -3 300

python3 tools/normalize_sfx.py --apply "$OUT"/cheer_0?.wav "$OUT"/ooh_0?.wav "$OUT"/boo_0?.wav

# Cut from the mastered cheers, so after them.
roar 1 1 -6
roar 2 2 -3
roar 3 3 0
roar 4 4 -4

python3 tools/normalize_sfx.py --apply "$OUT"/roar_0?.wav
