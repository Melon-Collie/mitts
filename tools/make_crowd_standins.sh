#!/bin/bash
# Cuts stand-ins for the crowd's reactions out of the one cheer recording, for
# the reactions nobody has recorded yet. A real recording replaces its
# stand-in by taking its file name; further takes are <reaction>_02.wav on.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=Sounds/crowd/cheer_01.wav
OUT=Sounds/crowd

cut() {  # name, filter chain
  ffmpeg -hide_banner -loglevel error -y -i "$SRC" -af "$2" -ar 48000 -ac 1 "$OUT/$1_01.wav"
  python3 tools/normalize_sfx.py --apply "$OUT/$1_01.wav" | tail -1
}

# Pitch is dropped by resampling, which also stretches the clip.
cut groan    "asetrate=48000*0.68,aresample=48000,lowpass=f=1400,afade=t=in:d=0.25,atrim=0:3.2,afade=t=out:st=1.6:d=1.6"
cut ooh      "asetrate=48000*0.82,aresample=48000,bandpass=f=700:w=900,afade=t=in:d=0.08,atrim=0:1.6,afade=t=out:st=0.5:d=1.1"
cut roar     "atrim=0.15:2.4,asetpts=PTS-STARTPTS,afade=t=in:d=0.05,afade=t=out:st=0.9:d=1.35"
cut boo      "asetrate=48000*0.55,aresample=48000,lowpass=f=900,afade=t=in:d=0.5,atrim=0:4.5,afade=t=out:st=2.5:d=2.0"
cut applause "highpass=f=1800,afade=t=in:d=0.3,atrim=0:3.5,afade=t=out:st=1.5:d=2.0"
