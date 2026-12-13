#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Synthesises the six note block instruments (deterministic). Needs ffmpeg for the .ogg. Run: python3 make_sounds.py
Each sample is played at pitch 2^((note-12)/12), so note 12 is the sample as written (F#4-ish for the harp)."""
import math, os, random, struct, subprocess, tempfile, wave
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")
os.makedirs(OUT, exist_ok=True)
SR = 44100
def attack(t, a): return min(1.0, t / a)
def make(name, secs, fn):
    rnd = random.Random(name)
    n = int(SR * secs)
    data = b"".join(struct.pack("<h", int(max(-1, min(1, fn(i / SR, rnd))) * 30000 * 0.8)) for i in range(n))
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, name + ".wav")
        w = wave.open(p, "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(data); w.close()
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", p, "-c:a", "libvorbis", "-q:a", "4", os.path.join(OUT, name + ".ogg")], check=True)
    print(name)
S = lambda f, t: math.sin(2 * math.pi * f * t)
make("copperflow_note_harp", 1.4, lambda t, r: 0.6 * (S(370, t) * math.exp(-3.5 * t) + 0.35 * S(740, t) * math.exp(-6 * t) + 0.12 * S(1110, t) * math.exp(-9 * t)) * attack(t, 0.0025))
make("copperflow_note_bass", 1.2, lambda t, r: 0.8 * (S(185, t) + 0.4 * S(370, t)) * math.exp(-4 * t) * attack(t, 0.003))
make("copperflow_note_drum", 0.7, lambda t, r: 0.9 * math.sin(2 * math.pi * (50 * t + 100 * (1 - math.exp(-30 * t)) / 30)) * math.exp(-7 * t))
make("copperflow_note_snare", 0.4, lambda t, r: 0.5 * (r.random() * 2 - 1) * math.exp(-20 * t) + 0.35 * S(190, t) * math.exp(-25 * t))
make("copperflow_note_click", 0.15, lambda t, r: 0.8 * S(1900, t) * math.exp(-110 * t) + 0.2 * (r.random() * 2 - 1) * math.exp(-200 * t))
make("copperflow_note_bell", 2.0, lambda t, r: 0.5 * (S(740, t) * math.exp(-2.2 * t) + 0.6 * S(740 * 2.76, t) * math.exp(-3.5 * t) + 0.3 * S(740 * 5.4, t) * math.exp(-6 * t)) * attack(t, 0.002))
