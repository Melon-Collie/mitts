#!/usr/bin/env python3
"""Synthesizes the arena organ's riffs into Sounds/organ/ and masters them.

    python3 tools/synth_organ.py                 # every riff
    python3 tools/synth_organ.py goal stab_02    # riffs whose name starts so
    python3 tools/synth_organ.py --list

The score is SCORE below: one entry per file, named <cue>_<take> after the cue
that plays it (OrganCueRules.Cue) and numbered from 1. A goal song's number is
its team's place in data/team_colors.json.

Needs numpy, and ffmpeg on PATH. Each riff is rendered as a tonewheel organ
through a rotary speaker into an arena's reverb, mastered to the sound
effects' reference loudness (tools/normalize_sfx.py) and encoded to Ogg
Vorbis. A new file needs importing once (godot --headless --import) for its
.import beside it.

A voice is a string of tokens, each `notes:beats`: a pitch (C4, F#5, Bb3),
several joined by + for a chord, or r for a rest.
"""
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import normalize_sfx  # noqa: E402

RATE = 44100
OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sounds", "organ")

# Drawbar footages as multiples of the played pitch: 16', 5 1/3', 8', 4',
# 2 2/3', 2', 1 3/5', 1 1/3', 1'.
_FOOTAGE = (0.5, 1.5, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 8.0)
_UPPER = (6, 5, 8, 7, 4, 5, 2, 3, 4)   # the bright, full ballpark registration
_PEDAL = (8, 0, 8, 3, 0, 0, 0, 0, 0)
# A tonewheel organ has no wheel above about 6 kHz; a higher partial folds
# down an octave.
_TOP_WHEEL_HZ = 5900.0
_ATTACK_S = 0.004
_RELEASE_S = 0.03
# How much of its written length a note sounds for; the rest is the gap that
# lets a repeated note be heard as two.
_DETACH = 0.9
_REVERB_S = 1.7
_TAIL_S = 1.3

_SEMITONE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
_TRIAD = {"": (0, 4, 7), "m": (0, 3, 7), "7": (0, 4, 7, 10), "m7": (0, 3, 7, 10)}


def midi(name):
    letter, rest = name[0], name[1:]
    shift = 0
    while rest[0] in "#b":
        shift += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    return 12 * (int(rest) + 1) + _SEMITONE[letter] + shift


def parse(voice):
    """[(start_beat, beats, [midi...])] and the voice's length in beats."""
    events, at = [], 0.0
    for token in voice.split():
        notes, beats = token.rsplit(":", 1)
        beats = float(beats)
        if notes != "r":
            events.append((at, beats, [midi(n) for n in notes.split("+")]))
        at += beats
    return events, at


def chord_notes(symbol, low=57):
    """A chord symbol (C, Dm, G7, Bb) voiced close, its lowest note at or just
    above `low`."""
    root = symbol[0]
    rest = symbol[1:]
    shift = 0
    while rest[:1] in ("#", "b") and rest[:1]:
        shift += 1 if rest[0] == "#" else -1
        rest = rest[1:]
    pc = (_SEMITONE[root] + shift) % 12
    notes = sorted(low + ((pc + step - low) % 12) for step in _TRIAD[rest])
    return notes, 36 + pc


def comp(chords, style):
    """An accompaniment for [(symbol, beats)]: (upper-manual events, pedal
    events). `pad` holds each chord; `march` answers a pedal note on the beat
    with the chord off it; `oompah` takes a beat for each, the pedal
    alternating root and fifth."""
    upper, pedal, at = [], [], 0.0
    for symbol, beats in chords:
        notes, root = chord_notes(symbol)
        if style == "pad":
            upper.append((at, beats, notes))
            pedal.append((at, beats, [root]))
        elif style == "march":
            for i in range(int(round(beats))):
                pedal.append((at + i, 0.5, [root if i % 2 == 0 else root + 7]))
                upper.append((at + i + 0.5, 0.5, notes))
        elif style == "oompah":
            for i in range(int(round(beats))):
                if i % 2 == 0:
                    pedal.append((at + i, 1.0, [root if i % 4 == 0 else root + 7]))
                else:
                    upper.append((at + i, 1.0, notes))
        at += beats
    return upper, pedal


def _tone(freq, n, drawbars, rng):
    t = np.arange(n) / RATE
    out = np.zeros(n)
    for footage, level in zip(_FOOTAGE, drawbars):
        if level == 0:
            continue
        f = freq * footage
        while f > _TOP_WHEEL_HZ:
            f /= 2.0
        out += (level / 8.0) * np.sin(2 * np.pi * f * t + rng.uniform(0, 2 * np.pi))
    return out


def _render_voice(events, beat_s, total_n, drawbars, gain, rng, percussion=False):
    out = np.zeros(total_n)
    for start, beats, notes in events:
        held_s = max(beats * beat_s * _DETACH, 0.05)
        n = int((held_s + _RELEASE_S) * RATE)
        env = np.ones(n)
        attack = int(_ATTACK_S * RATE)
        release = int(_RELEASE_S * RATE)
        env[:attack] = np.linspace(0.0, 1.0, attack)
        env[-release:] = np.linspace(1.0, 0.0, release)
        i0 = int(start * beat_s * RATE)
        for note in notes:
            freq = 440.0 * 2 ** ((note - 69) / 12)
            sound = _tone(freq, n, drawbars, rng) * env
            if percussion:
                # The second-harmonic ping a tonewheel organ puts on a key's
                # attack, which is what makes a fast line speak.
                t = np.arange(n) / RATE
                sound += 0.5 * np.sin(2 * np.pi * freq * 2 * t) * np.exp(-t / 0.09)
            # Key click.
            click = min(n, int(0.003 * RATE))
            sound[:click] += rng.uniform(-0.12, 0.12, click) * np.linspace(1, 0, click)
            end = min(total_n, i0 + n)
            out[i0:end] += gain * sound[: end - i0] / max(len(notes), 1) ** 0.5
    return out


def _rotary(mono):
    """The rotary speaker: its horn's pitch wobble and swell, each ear a
    quarter turn from the other."""
    n = len(mono)
    t = np.arange(n) / RATE
    idx = np.arange(n, dtype=float)
    sides = []
    for phase in (0.0, np.pi / 2):
        wobble = np.sin(2 * np.pi * 6.6 * t + phase)
        delayed = np.interp(idx - (0.0006 + 0.00025 * wobble) * RATE, idx, mono, left=0.0)
        sides.append(delayed * (1.0 + 0.09 * np.sin(2 * np.pi * 6.6 * t + phase + 1.0)))
    return np.stack(sides)


def _arena(stereo, rng):
    """A big room: two slaps off the far boards, then a long dark tail."""
    n = stereo.shape[1]
    ir_n = int(_REVERB_S * RATE)
    t = np.arange(ir_n) / RATE
    out = np.zeros_like(stereo)
    for ch in range(2):
        noise = rng.standard_normal(ir_n) * 10 ** (-3.0 * t / _REVERB_S)
        spectrum = np.fft.rfft(noise)
        freqs = np.fft.rfftfreq(ir_n, 1.0 / RATE)
        spectrum *= 1.0 / (1.0 + (freqs / 2800.0) ** 2) * (freqs > 120.0)
        ir = np.fft.irfft(spectrum, ir_n)
        ir /= np.sqrt(np.sum(ir ** 2))
        size = 1 << int(np.ceil(np.log2(n + ir_n)))
        wet = np.fft.irfft(np.fft.rfft(stereo[ch], size) * np.fft.rfft(ir, size), size)[:n]
        predelay = int(0.035 * RATE)
        wet = np.concatenate([np.zeros(predelay), wet])[:n]
        slap = np.zeros(n)
        for delay_s, level in ((0.09 + 0.013 * ch, 0.22), (0.17 - 0.011 * ch, 0.13)):
            d = int(delay_s * RATE)
            slap[d:] += level * stereo[ch][: n - d]
        out[ch] = stereo[ch] + slap + 0.55 * wet
    return out


def render(riff, seed):
    rng = np.random.default_rng(seed)
    beat_s = 60.0 / riff["bpm"]
    lead, beats = parse(riff["lead"])
    upper, pedal = [], []
    if "chords" in riff:
        upper, pedal = comp(riff["chords"], riff.get("style", "pad"))
        beats = max(beats, sum(b for _, b in riff["chords"]))
    if "bass" in riff:
        bass, bass_beats = parse(riff["bass"])
        pedal += bass
        beats = max(beats, bass_beats)
    total_n = int((beats * beat_s + _TAIL_S) * RATE)
    mono = _render_voice(lead, beat_s, total_n, _UPPER, 1.0, rng, percussion=True)
    mono += _render_voice(upper, beat_s, total_n, _UPPER, 0.5, rng)
    mono += _render_voice(pedal, beat_s, total_n, _PEDAL, 0.9, rng)
    mono = np.tanh(1.4 * mono / np.max(np.abs(mono))) / np.tanh(1.4)
    stereo = _arena(_rotary(mono), rng)
    fade = int(0.25 * RATE)
    stereo[:, -fade:] *= np.linspace(1.0, 0.0, fade)
    return stereo / np.max(np.abs(stereo)) * 0.7


def write(name, stereo):
    os.makedirs(OUT_DIR, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, name + ".wav")
        with wave.open(wav, "wb") as f:
            f.setnchannels(2)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes((stereo.T * 32767).astype("<i2").tobytes())
        normalize_sfx.master(wav)
        ogg = os.path.join(OUT_DIR, "organ_%s.ogg" % name)
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", wav,
                        "-c:a", "libvorbis", "-q:a", "5", "-map_metadata", "-1", ogg], check=True)
    return ogg


# The climbing chords every building plays to wind its crowd up.
def _climb(roots, last, octave=4):
    steps = []
    for root in roots:
        notes, _ = chord_notes(root, 12 * (octave + 1))
        chord = "+".join(_name(n) for n in notes)
        steps.append("%s:.5 %s:.5" % (chord, chord))
    notes, _ = chord_notes(last, 12 * (octave + 1))
    steps.append("+".join(_name(n) for n in notes + [notes[0] + 12]) + ":2")
    return " ".join(steps)


def _name(note):
    return ("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")[note % 12] + str(note // 12 - 1)


_MOUNTAIN_KING = ("B3:.5 C#4:.5 D4:.5 E4:.5 F#4:.5 D4:.5 F#4:1 F4:.5 C#4:.5 F4:1 E4:.5 C4:.5 E4:1 "
                  "B3:.5 C#4:.5 D4:.5 E4:.5 F#4:.5 D4:.5 F#4:.5 B4:.5 A4:.5 F#4:.5 D4:.5 F#4:.5 A4:2 ")
_MOUNTAIN_KING_UP = ("B4:.5 C#5:.5 D5:.5 E5:.5 F#5:.5 D5:.5 F#5:1 F5:.5 C#5:.5 F5:1 E5:.5 C5:.5 E5:1 "
                     "B4:.5 C#5:.5 D5:.5 E5:.5 F#5:.5 D5:.5 F#5:.5 B5:.5 A5:.5 F#5:.5 D5:.5 F#5:.5 A5:2 ")
_MOUNTAIN_KING_BASS = "B2:.5 r:.5 F#2:.5 r:.5 " * 6 + "D3:.5 r:.5 A2:.5 r:.5 D3:1 r:1 "
_CAN_CAN = ("C5:1 C5:1 D5:.5 F5:.5 E5:.5 D5:.5 G5:1 G5:1 G5:.5 A5:.5 E5:.5 F5:.5 "
            "D5:1 D5:1 D5:.5 F5:.5 E5:.5 D5:.5 C5:.5 C6:.5 B5:.5 A5:.5 G5:.5 F5:.5 E5:.5 D5:.5 ")
_CAN_CAN_CHORDS = [("C", 2), ("G7", 2), ("C", 2), ("C", 2), ("G", 2), ("G7", 2), ("C", 2), ("G7", 2)]

SCORE = {
    # ── a bare countdown: two seconds, one figure ────────────────────────────
    "stab_01": dict(bpm=138, lead="G4+C5+E5:1 G4+C5+E5:1 G4+C5+E5:.5 G4+C5+E5:.5 G4+C5+E5+G5:1",
                    bass="C3:1 C3:1 C3:.5 C3:.5 C2:1"),
    "stab_02": dict(bpm=126, lead="G4:.25 C5:.25 E5:.25 G5:.25 C5+E5+G5+C6:2", bass="r:1 C3:2"),
    "stab_03": dict(bpm=144, lead="A4:.5 C5:.5 D5:.5 D#5:.25 E5:.25 G5:.5 A5:1.5", bass="A2:2.5 A2:1.5"),
    "stab_04": dict(bpm=126, lead="F4+A4+C5:.5 G4+B4+D5:.5 C5+E5+G5+C6:2", bass="F2:.5 G2:.5 C3:2"),
    # ── a whistle and a skate-in ─────────────────────────────────────────────
    "stoppage_01": dict(bpm=152, lead="r:.5 B4+D5+F5:.5 r:.5 B4+D5+F5:.5 r:.5 B4+D5+F5:.5 r:.5 B4+D5+F5:.5 "
                                      "G4+B4+D5+G5:2",
                        bass="G2:1 B2:1 D3:1 E3:1 F3:.5 E3:.5 D3:.5 B2:.5 G2:2"),
    "stoppage_02": dict(bpm=132, lead="C5:.5 A4:.5 C5:.5 F5:.5 E5:.5 D5:.5 C5:.5 A#4:.5 A4:.5 C5:.5 F5:.5 A5:.5 F5:2",
                        chords=[("F", 2), ("C7", 2), ("F", 2), ("F", 2)], style="oompah"),
    "stoppage_03": dict(bpm=138, lead="D4:.5 F4:.5 A4:.5 D5:.5 C#5:.5 D5:.5 F5:1 E5:.5 C#5:.5 A4:.5 C#5:.5 D5:2",
                        chords=[("Dm", 4), ("A7", 2), ("Dm", 2)], style="pad"),
    "stoppage_04": dict(bpm=144, lead="C5:.5 C#5:.5 D5:.5 D#5:.5 E5:.5 F5:.5 F#5:.5 G5:.5 E5+G5+C6:2",
                        bass="C3:1 C3:1 G2:1 G2:1 C3:2"),
    "stoppage_05": dict(bpm=160, lead="G4+C5+E5:1 r:1 G4+C5+E5:1 r:1 G4+C5+E5:.5 G4+C5+E5:.5 G4+C5+E5:1 r:1 "
                                      "A4+D5+F#5:1 r:1 A4+D5+F#5:1 r:1 A4+D5+F#5:.5 A4+D5+F#5:.5 A4+D5+F#5:1",
                        bass="C3:1 r:1 C3:1 r:1 C3:.5 C3:.5 C3:1 r:1 D3:1 r:1 D3:1 r:1 D3:.5 D3:.5 D3:1"),
    # "Shave and a Haircut" (1899).
    "stoppage_06": dict(bpm=168, lead="C5:1 G4:.5 G4:.5 A4:1 G4:1 r:1 B4+D5+G5:1 C5+E5+G5+C6:1.5",
                        bass="C3:1 G2:1 F2:1 G2:1 r:1 G2:1 C3:1.5"),
    # Rossini, the William Tell overture's gallop (1829).
    "stoppage_07": dict(bpm=152, lead="G4:.25 G4:.25 G4:.5 G4:.25 G4:.25 G4:.5 G4:.25 G4:.25 C5:.5 D5:.5 E5:.5 "
                                      "C5+E5+G5+C6:2",
                        bass="C3:1 G2:1 C3:1 G2:1 C3:2"),
    "stoppage_08": dict(bpm=144, lead="C6:.5 G5:.5 E5:.5 C5:.5 D5:.5 G5:.5 B5:.5 D6:.5 E5+G5+C6:2",
                        chords=[("C", 2), ("G", 2), ("C", 2)], style="pad"),
    # ── the referee's arm came down ──────────────────────────────────────────
    # Bach, Toccata and Fugue in D minor.
    "penalty_01": dict(bpm=112, lead="A4+A5:.25 G4+G5:.25 A4+A5:1.5 r:.5 G4+G5:.25 F4+F5:.25 E4+E5:.25 D4+D5:.25 "
                                     "C#4+C#5:1 D4+D5:2",
                       bass="r:4.5 D2:2"),
    # Beethoven, the Fifth.
    "penalty_02": dict(bpm=176, lead="r:.5 G3+G4:.5 G3+G4:.5 G3+G4:.5 D#3+D#4:2.5 r:.5 F3+F4:.5 F3+F4:.5 F3+F4:.5 "
                                     "D3+D4:3",
                       bass="r:.5 G2:.5 G2:.5 G2:.5 D#2:2.5 r:.5 F2:.5 F2:.5 F2:.5 D2:3"),
    # Chopin, the funeral march.
    "penalty_03": dict(bpm=112, lead="A#3:1 A#3:.75 A#3:.25 A#3:1 C#4:.75 C4:.25 C4:.75 A#3:.25 A#3:.75 A3:.25 A#3:1.5",
                       bass="A#2+F3:3 A#2+F3:2 F2+C3:1 A#2+F3:1.5"),
    # ── a man up ─────────────────────────────────────────────────────────────
    "power_play_01": dict(bpm=144, lead=_climb(["C", "Db", "D", "Eb", "E"], "F"),
                          bass="C3:1 C#3:1 D3:1 D#3:1 E3:1 F2:2"),
    "power_play_02": dict(bpm=152, lead="G4:1 G4:1 G4:.5 G4:.5 G4:.5 G4:.5 G4:.25 G4:.25 G4:.25 G4:.25 "
                                        "C5+E5+G5+C6:2",
                          bass="G2:5 C3:2"),
    "power_play_03": dict(bpm=112, lead="C4:.25 E4:.25 G4:.25 C5:.25 D4:.25 F#4:.25 A4:.25 D5:.25 "
                                        "E4:.25 G#4:.25 B4:.25 E5:.25 F4+A4+C5+F5:2",
                          bass="C3:1 D3:1 E3:1 F2:2"),
    # ── a one-goal game, late ────────────────────────────────────────────────
    "rally_01": dict(bpm=172, lead="r:2 G4+C5+E5:1 r:1 r:2 A4+D5+F#5:1 r:1 r:2 B4+E5+G#5:1 r:1 C5+F5+A5+C6:2.5",
                     bass="C2:1 C2:1 r:2 D2:1 D2:1 r:2 E2:1 E2:1 r:2 F2:2.5"),
    "rally_02": dict(bpm=126, lead="C5:.5 C#5:.5 D5:.5 D#5:.5 E5:.4 F5:.4 F#5:.4 G5:.4 G#5:.3 A5:.3 A#5:.3 B5:.3 "
                                   "E5+G5+C6:2.5",
                     bass="C3:2 C3:1.6 G2:1.2 C3:2.5"),
    "rally_03": dict(bpm=120, lead="A3:.25 E4:.25 A4:.25 C5:.25 A3:.25 E4:.25 A4:.25 C5:.25 "
                                   "F3:.25 C4:.25 F4:.25 A4:.25 F3:.25 C4:.25 F4:.25 A4:.25 "
                                   "G3:.25 D4:.25 G4:.25 B4:.25 G3:.25 D4:.25 G4:.25 B4:.25 A4+C#5+E5+A5:2.5",
                     bass="A2:2 F2:2 G2:2 A2:2.5"),
    # ── the teams come out ───────────────────────────────────────────────────
    "pregame_01": dict(bpm=120, lead="G4:.75 G4:.25 C5:1 E5:1 G5:1 A5:1 F5:1 A5:1 C6:1 "
                                     "B5:.75 G5:.25 D5:1 G5:1 B5:1 C6:3",
                       chords=[("C", 4), ("F", 4), ("G", 4), ("C", 3)], style="march"),
    "period_01": dict(bpm=132, lead="G4:.5 C5:.5 E5:.5 G5:1.5 F5:.5 E5:.5 D5:.5 G5:.5 C6:2",
                      chords=[("C", 3), ("G7", 2), ("C", 2)], style="pad"),
    "period_02": dict(bpm=138, lead="D5:.5 D5:.25 D5:.25 G5:1 B5:1 A5:.5 F#5:.5 A5:.5 D6:.5 G5+B5+D6:2",
                      chords=[("G", 3), ("D7", 2), ("G", 2)], style="pad"),
    "period_03": dict(bpm=132, lead="F4:.5 A4:.5 C5:.5 F5:.5 A5:1 G5:.5 E5:.5 C5:.5 E5:.5 F5:2",
                      chords=[("F", 3), ("C7", 2), ("F", 2)], style="pad"),
    # ── a scoreless period's break, the ice crew out ─────────────────────────
    # Grieg, In the Hall of the Mountain King.
    "intermission_01": dict(bpm=152, lead=_MOUNTAIN_KING + _MOUNTAIN_KING_UP,
                            bass=_MOUNTAIN_KING_BASS + _MOUNTAIN_KING_BASS),
    # Offenbach, the galop from Orpheus in the Underworld.
    "intermission_02": dict(bpm=168, lead=_CAN_CAN + _CAN_CAN + "C5+E5+G5+C6:2",
                            chords=_CAN_CAN_CHORDS + _CAN_CAN_CHORDS + [("C", 2)], style="oompah"),
    # ── the final horn ───────────────────────────────────────────────────────
    "final_01": dict(bpm=116, lead="C5:.75 C5:.25 E5:1 G5:1 C6:1 A5:1 C6:1 B5:1 D6:1 E5+G5+C6+E6:3.5",
                     chords=[("C", 4), ("F", 2), ("G", 2), ("C", 3.5)], style="pad"),
    # ── a goal song a team, in data/team_colors.json's order ────────────────
    "goal_01": dict(bpm=150, lead="G4:.5 G4:.5 C5:1 E5:1 G5:1 A5:1 F5:1 G5:1 B5:1 C6:2",
                    chords=[("C", 4), ("F", 2), ("G", 2), ("C", 2)], style="march"),
    "goal_02": dict(bpm=120, lead="C5:.667 F5:.333 A5:.667 F5:.333 G5:.667 A#5:.333 G5:.667 E5:.333 "
                                  "F5:.667 A5:.333 C6:.667 A5:.333 F5:2",
                    chords=[("F", 2), ("C7", 2), ("F", 2), ("F", 2)], style="pad"),
    "goal_03": dict(bpm=126, lead="B4:.75 D5:.75 G5:.5 E5:.75 G5:.75 C6:.5 A5:.75 F#5:.75 D5:.5 G5:2",
                    chords=[("G", 2), ("C", 2), ("D", 2), ("G", 2)], style="oompah"),
    "goal_04": dict(bpm=160, lead="D5:.5 E5:.5 F#5:.5 G5:.5 A5:1 F#5:1 B5:.5 A5:.5 G5:.5 F#5:.5 E5:1 A5:1 D6:2",
                    chords=[("D", 4), ("G", 2), ("A", 2), ("D", 2)], style="march"),
    "goal_05": dict(bpm=150, lead="E5:1 G5:.5 B5:.5 E6:1 D#6:1 E6:.5 B5:.5 G5:.5 B5:.5 A5:.5 C6:.5 B5:.5 D#6:.5 "
                                  "G#5+B5+E6:2",
                    chords=[("Em", 3), ("B", 1), ("Em", 2), ("Am", 1), ("B", 1), ("E", 2)], style="pad"),
    "goal_06": dict(bpm=156, lead="A4:.5 C#5:.5 E5:.5 A5:.5 G#5:.5 E5:.5 F#5:1 D5:.5 F#5:.5 A5:.5 F#5:.5 "
                                  "E5:.5 G#5:.5 B5:.5 G#5:.5 A5:2",
                    chords=[("A", 4), ("D", 2), ("E", 2), ("A", 2)], style="march"),
    "goal_07": dict(bpm=176, lead="A#4:1 D5:1 F5:1 A#5:2 A5:1 G5:1 D#5:1 A5:1 A#5:3",
                    chords=[("Bb", 3), ("Bb", 3), ("Eb", 2), ("F7", 1), ("Bb", 3)], style="pad"),
    "goal_08": dict(bpm=150, lead="C5:1 E5:.5 G5:.5 A#5:1 G5:1 F5:.5 A5:.5 C6:1 B5:.5 G5:.5 D6:1 C6:2",
                    chords=[("C7", 4), ("F", 2), ("G", 2), ("C", 2)], style="march"),
    "goal_09": dict(bpm=138, lead="C5:.5 D5:.5 F5:1 A5:.5 G5:.5 F5:1 D5:.5 F5:.5 A#5:1 G5:.5 E5:.5 C6:1 "
                                  "F5+A5+C6:2",
                    chords=[("F", 4), ("Bb", 2), ("C", 2), ("F", 2)], style="pad"),
    "goal_10": dict(bpm=176, lead="D5:.5 G5:.5 B5:.5 G5:.5 D5:.5 G5:.5 B5:1 C6:.5 A5:.5 F#5:.5 A5:.5 D5:.5 F#5:.5 "
                                  "A5:1 G5:.5 B5:.5 D6:.5 B5:.5 G5+B5+D6+G6:2",
                    chords=[("G", 4), ("D7", 4), ("G", 4)], style="oompah"),
    "goal_11": dict(bpm=138, lead="A#4:.667 D#5:.333 G5:1 A#5:.667 G5:.333 D#5:1 C5:.667 D#5:.333 G#5:1 "
                                  "D5:.667 F5:.333 A#5:1 D#5+G5+A#5+D#6:2",
                    chords=[("Eb", 4), ("Ab", 2), ("Bb7", 2), ("Eb", 2)], style="pad"),
    "goal_12": dict(bpm=150, lead="D5:1 A4:.5 D5:.5 F5:1 A5:1 A#5:.5 A5:.5 G5:.5 A#5:.5 A5:1 C#6:1 D6:2",
                    chords=[("Dm", 4), ("Bb", 2), ("A", 2), ("D", 2)], style="march"),
    # ── a man steps out of the box ───────────────────────────────────────────
    # Pop Goes the Weasel, its last line.
    "box_exit_01": dict(bpm=224, lead="C5:1 C5:.5 D5:1 D5:.5 E5:.5 G5:.5 E5:.5 C5:1.5 "
                                      "A5:1.5 D5:1 F5:.5 E5:1.5 C5+E5+G5+C6:1.5",
                        bass="C3:3 C3:3 F2:1.5 G2:1.5 C3:1.5 C2:1.5"),
    # Handel, the Hallelujah chorus.
    "box_exit_02": dict(bpm=160, lead="D5:1.5 A4:.5 B4:.5 A4:1 r:.5 D5:1.5 A4:.5 B4:.5 A4:1 r:.5 "
                                      "A4+D5+F#5+A5:2",
                        bass="D3:4 D3:4 D2:2"),
}


def main(argv):
    if "--list" in argv:
        print("\n".join(SCORE))
        return 0
    wanted = [a for a in argv if not a.startswith("-")]
    for index, (name, riff) in enumerate(SCORE.items()):
        if wanted and not any(name.startswith(w) for w in wanted):
            continue
        stereo = render(riff, seed=index)
        path = write(name, stereo)
        print("%-18s %5.1f s  %s" % (name, stereo.shape[1] / RATE, os.path.relpath(path)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
