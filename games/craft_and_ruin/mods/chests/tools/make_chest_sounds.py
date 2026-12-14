#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Synthesises sounds/chest_open.ogg and sounds/chest_close.ogg (our own, no samples): a wooden creak that rises and a latch click
for opening, a short low thud and a click for closing.  Needs numpy and ffmpeg.   python3 tools/make_chest_sounds.py"""
import numpy as np, wave, subprocess, os
SR = 44100
rng = np.random.default_rng(7)

def t(n): return np.arange(int(SR * n)) / SR
def env(x, a, d):                      # fast attack, exponential decay
    return np.minimum(1, x / a) * np.exp(-x / d)
def lowpass(x, k):                     # simple one-pole filter
    y = np.zeros_like(x); s = 0.0
    for i, v in enumerate(x): s += k * (v - s); y[i] = s
    return y
def click(dur=0.05, f=1800):
    x = t(dur); return env(x, 0.001, 0.008) * (np.sin(2 * np.pi * f * x) * 0.6 + rng.normal(0, 0.4, len(x)))
def thud(dur=0.25, f=90):
    x = t(dur); return env(x, 0.002, 0.06) * np.sin(2 * np.pi * (f + 60 * np.exp(-x * 30)) * x) + 0.25 * env(x, 0.001, 0.02) * lowpass(rng.normal(0, 1, len(x)), 0.15)
def creak(dur, f0, f1):
    x = t(dur)
    f = f0 + (f1 - f0) * (x / dur) ** 1.5
    wob = 1 + 0.18 * np.sin(2 * np.pi * 23 * x)                 # the stick-slip of old hinges
    ph = 2 * np.pi * np.cumsum(f * wob) / SR
    s = np.sign(np.sin(ph)) * 0.5 + np.sin(ph) + 0.5 * np.sin(2 * ph + 1)   # buzzy, a bit like a saw
    s = lowpass(s, 0.12) * (0.5 + 0.5 * np.sin(2 * np.pi * 11 * x) ** 2)
    return s * np.minimum(1, x / 0.05) * np.minimum(1, (dur - x) / 0.12)
def mix(parts, total):
    out = np.zeros(int(SR * total))
    for start, p in parts:
        i = int(SR * start); out[i:i + len(p)] += p[:len(out) - i]
    return out
def save(name, x):
    x = x / (np.max(np.abs(x)) + 1e-9) * 0.8
    w = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")
    wav = os.path.join(w, name + ".wav")
    with wave.open(wav, "wb") as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(SR); f.writeframes((x * 32767).astype("<i2").tobytes())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "4", os.path.join(w, name + ".ogg")], check=True)
    os.remove(wav)
save("chest_open", mix([(0.0, click(0.05, 1500) * 0.7), (0.04, creak(0.42, 150, 260) * 0.9), (0.40, thud(0.2, 70) * 0.35)], 0.7))
save("chest_close", mix([(0.0, creak(0.16, 240, 160) * 0.5), (0.15, thud(0.25, 85)), (0.17, click(0.05, 2200) * 0.8)], 0.5))
print("wrote sounds/chest_open.ogg, chest_close.ogg")
