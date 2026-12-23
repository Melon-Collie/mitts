#!/bin/bash
# Cuts stand-ins out of a cheer recording for the crowd's reactions nobody has
# recorded yet: the roar. A real recording replaces its
# stand-in by taking its file name; further takes are <reaction>_02.wav on.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=Sounds/crowd/sources/cheer_1.wav
OUT=Sounds/crowd

cut() {  # name, filter chain
  ffmpeg -hide_banner -loglevel error -y -i "$SRC" -af "$2" -ar 48000 -ac 1 "$OUT/$1_01.wav"
  python3 tools/normalize_sfx.py --apply "$OUT/$1_01.wav" | tail -1
}

cut roar     "atrim=0.15:2.4,asetpts=PTS-STARTPTS,afade=t=in:d=0.05,afade=t=out:st=0.9:d=1.35"
