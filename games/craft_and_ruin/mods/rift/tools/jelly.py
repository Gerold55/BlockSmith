#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""The Aether Jelly-Drifter (concept sheet): model, animations, texture, three drop pictures, three spawn eggs.

Run:  python3 jelly.py        (needs Pillow; borrows the Model helper from ../../creatures/tools/lib.py)
Writes ../models/jelly_drifter.geo.json + .animation.json, ../textures/rift_jelly_drifter.png and
rift_aether_gel / rift_shard / rift_vessel_filament / rift_egg_jelly_* .png

Built at Juvenile size (about one block); the Mature (x3) and Elder (x5) are the same model scaled up.
Draw order matters (entities blend their alpha, and the dome would hide what is drawn after it): the core, the ribs,
the tentacles and the satellites come first, the translucent dome last."""
import sys, os, math, random, json, zlib
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "creatures", "tools"))
import lib
from lib import Model, rot, pos, anim, mul
from PIL import Image
OUT = os.path.join(HERE, "..")
lib.OUT = os.path.abspath(OUT)
os.makedirs(lib.OUT + "/models", exist_ok=True); os.makedirs(lib.OUT + "/textures", exist_ok=True)

def hsh(*a):
    h = 2166136261
    for v in a: h = ((h ^ (zlib.crc32(v.encode()) & 0xFFFF if isinstance(v, str) else int(v) & 0xFFFFFFFF)) * 16777619) & 0xFFFFFFFF
    return (h >> 8) / float(1 << 24)
def lift(c, k): return tuple(min(255, int(v * k)) for v in c)

# ---- palette (painted a little bright: entities are lit by the world) ---------------------------------------------------------
DOME, DOME_RIM, RIB = (178, 132, 250), (222, 196, 255), (134, 84, 214)
CORE_HOT, CORE_MID, CORE_EDGE = (255, 244, 255), (236, 150, 255), (180, 90, 240)
TENT, TENT_HI, TENT_TIP = (170, 130, 240), (214, 184, 255), (240, 228, 255)
SAT = (214, 170, 255)

def dome_paint(f, x, y, w, h):
    """A see-through shell: entities draw their alpha as on/off (a texel under 10% is skipped), so the dome is a frame of
    glowing ribs with a frosted scatter of pale pixels between them, and the core shows through the gaps."""
    seed = 7
    r = hsh(seed, f, x, y)
    if f == "up":                                   # the top: radial segments from the centre
        cx, cy = (w - 1) / 2, (h - 1) / 2
        ang = math.atan2(y - cy, x - cx)
        pos8 = ((ang + math.pi) / (2 * math.pi)) * 8
        line = abs(pos8 - round(pos8)) < 0.09
        rad = math.hypot(x - cx, y - cy) / max(cx, 1)
        if line and rad > 0.15: return lift(DOME_RIM, 1.0) + (255,)
        if rad > 0.82: return lift(DOME_RIM, 0.95) + (255,)
        if r > 0.72: return lift(DOME, 1.15) + (255,)
        return None
    if f == "down":
        return lift(RIB, 1.1) + (255,) if (x + y) % 3 == 0 else None
    rim = (y == 0 or x == 0 or x == w - 1)
    if rim: return lift(DOME_RIM, 1.0) + (255,)
    if x % 3 == 1: return lift(RIB, 1.45) + (255,)
    if r > 0.78: return lift(DOME, 1.2) + (255,)
    return None

def ribs_paint(f, x, y, w, h):
    r = hsh(3, f, x // 1, y)
    c = lift(RIB, 1.25 if (x + y) % 3 == 0 else 0.95)
    return c + (175,)

def core_paint(f, x, y, w, h):
    cx, cy = (w - 1) / 2, (h - 1) / 2
    d = max(abs(x - cx) / max(cx, 0.5), abs(y - cy) / max(cy, 0.5))
    if d < 0.45: return CORE_HOT + (255,)
    if d < 0.85: return CORE_MID + (255,)
    return CORE_EDGE + (255,)

def tent_paint(tip):
    def p(f, x, y, w, h):
        r = hsh(11, f, x, y)
        if tip and (f != "up"): return lift(TENT_TIP, 0.95 + 0.1 * r) + (255,)
        c = TENT_HI if (y % 3 == 0 and r > 0.4) else TENT
        return lift(c, 0.92 + 0.16 * r) + (255,)
    return p

def sat_paint(f, x, y, w, h):
    r = hsh(13, f, x, y)
    return lift(SAT, 0.85 + 0.3 * r) + (255,)

# ---- model --------------------------------------------------------------------------------------------------------------------
M = Model("jelly_drifter", W=128)
M.bone("root", None, (0, 0, 0))
M.bone("orbit", "root", (0, 16, 0))
SATS = [(10, 7, 0), (0, 3, 10), (-10, 8, 0), (0, 5, -10)]
for i, (x, y, z) in enumerate(SATS):
    M.bone(f"sat{i}", "orbit", (x, y, z))
    M.cube(f"sat{i}", (x - 1, y - 1.5, z - 1), (2, 3, 2), sat_paint)
M.bone("core", "root", (0, 16.5, 0))
M.cube("core", (-2.5, 14, -2.5), (5, 5, 5), core_paint)
M.bone("ribs", "root", (0, 15.5, 0))
M.cube("ribs", (-5, 14, -5), (10, 3, 10), ribs_paint)
RING = [(5.5, 0), (3.9, 3.9), (0, 5.5), (-3.9, 3.9), (-5.5, 0), (-3.9, -3.9), (0, -5.5), (3.9, -3.9)]
for i, (x, z) in enumerate(RING):
    M.bone(f"t{i}a", "root", (x, 12, z)); M.cube(f"t{i}a", (x - 0.75, 8, z - 0.75), (1.5, 4, 1.5), tent_paint(False))
    M.bone(f"t{i}b", f"t{i}a", (x, 8, z)); M.cube(f"t{i}b", (x - 0.75, 4, z - 0.75), (1.5, 4, 1.5), tent_paint(False))
    M.bone(f"t{i}c", f"t{i}b", (x, 4, z)); M.cube(f"t{i}c", (x - 0.5, 0, z - 0.5), (1, 4, 1), tent_paint(True))
M.bone("bell", "root", (0, 12, 0))
M.cube("bell", (-6, 12, -6), (12, 1, 12), dome_paint)       # skirt
M.cube("bell", (-7, 13, -7), (14, 5, 14), dome_paint)       # body
M.cube("bell", (-6, 18, -6), (12, 2, 12), dome_paint)       # shoulder
M.cube("bell", (-4, 20, -4), (8, 2, 8), dome_paint)         # crown
M.save()
print("model ok, texture", M.im.size)

# ---- animations ---------------------------------------------------------------------------------------------------------------
def sway(i, amp, T, parts=(1.0, 1.5, 2.1)):
    ph = i * math.pi / 4
    out = {}
    for k, name in enumerate("abc"):
        a = amp * parts[k]
        fr = []
        for s in range(5):
            t = T * s / 4
            ang = 2 * math.pi * s / 4 + ph
            fr.append((t, [a * math.sin(ang), 0, a * math.cos(ang)]))
        out[f"t{i}{name}"] = rot(fr)
    return out

def pulse(T, squash):
    sy = 1 - squash
    sxz = 1 + squash * 0.45
    return {"bell": {"scale": {"0.00": [1, 1, 1], f"{T*0.3:.2f}": [sxz, sy, sxz], f"{T*0.7:.2f}": [1 - squash * 0.1, 1 + squash * 0.1, 1 - squash * 0.1], f"{T:.2f}": [1, 1, 1]}},
            "core": {"scale": {"0.00": [1, 1, 1], f"{T*0.3:.2f}": [1.25, 1.25, 1.25], f"{T:.2f}": [1, 1, 1]}},
            "ribs": {"scale": {"0.00": [1, 1, 1], f"{T*0.3:.2f}": [1.06, 0.8, 1.06], f"{T:.2f}": [1, 1, 1]}}}

def build(T, squash, amp, bob):
    b = {}
    b.update(pulse(T, squash))
    for i in range(8): b.update(sway(i, amp, T))
    b["root"] = pos([(0, [0, 0, 0]), (T * 0.3, [0, bob, 0]), (T, [0, 0, 0])])
    return b

orbit = {"0.00": [0, 0, 0], "4.00": [0, 180, 0], "8.00": [0, 360, 0]}
idle = build(4.0, 0.14, 5, 0.5); idle["orbit"] = {"rotation": orbit}
for i in range(4):
    idle[f"sat{i}"] = pos([(0, [0, 0, 0]), (1 + i * 0.5, [0, 0.8, 0]), (3 + i * 0.3, [0, -0.6, 0]), (4, [0, 0, 0])])
swim = build(1.4, 0.24, 9, 1.4); swim["orbit"] = {"rotation": {"0.00": [0, 0, 0], "2.00": [0, 360, 0]}}
hurt = {"bell": {"scale": {"0.00": [1, 1, 1], "0.10": [1.18, 0.72, 1.18], "0.40": [1, 1, 1]}},
        "core": {"scale": {"0.00": [1, 1, 1], "0.10": [1.5, 1.5, 1.5], "0.40": [1, 1, 1]}}}
for i in range(8): hurt.update({f"t{i}a": rot([(0, [0, 0, 0]), (0.1, [22, 0, 22]), (0.4, [0, 0, 0])])})
death = {"bell": {"scale": {"0.00": [1, 1, 1], "0.50": [1.3, 0.55, 1.3], "1.30": [0.3, 0.2, 0.3]}},
         "core": {"scale": {"0.00": [1, 1, 1], "0.60": [2.0, 2.0, 2.0], "1.30": [0.1, 0.1, 0.1]}}}
for i in range(8):
    for n, a in (("a", 35), ("b", 55), ("c", 75)):
        death[f"t{i}{n}"] = rot([(0, [0, 0, 0]), (1.3, [a, 0, 0])])
death["root"] = pos([(0, [0, 0, 0]), (1.3, [0, -3, 0])])
lib.save_anims("jelly_drifter", {"idle": anim(4.0, idle), "swim": anim(1.4, swim), "hurt": anim(0.4, hurt, loop=False), "death": anim(1.3, death, loop=False)}, M)
print("animations ok")

# ---- item pictures (16x16) ----------------------------------------------------------------------------------------------------
def canvas(): return Image.new("RGBA", (16, 16), (0, 0, 0, 0))
def save(im, name): im.save(f"{lib.OUT}/textures/{name}.png")

def gel():
    im = canvas()
    for y in range(16):
        for x in range(16):
            d = math.hypot(x - 7.5, y - 8.5)
            if d < 5.6:
                t = 1 - d / 5.6
                c = (int(120 + 90 * t), int(60 + 70 * t), int(200 + 50 * t))
                if math.hypot(x - 5.5, y - 6.5) < 1.4: c = (255, 240, 255)
                elif d > 4.6: c = (96, 50, 170)
                im.putpixel((x, y), c + (255,))
    return im
def shard():
    im = canvas()
    pts = [(7, 1), (10, 5), (10, 11), (8, 14), (6, 14), (5, 10), (5, 5)]
    from PIL import ImageDraw
    d = ImageDraw.Draw(im); d.polygon(pts, fill=(168, 108, 240, 255))
    d.polygon([(7, 1), (10, 5), (8, 6), (6, 5)], fill=(226, 190, 255, 255))
    d.polygon([(8, 6), (10, 5), (10, 11), (8, 14)], fill=(120, 70, 200, 255))
    d.line([(6, 6), (6, 12)], fill=(210, 170, 255, 255))
    return im
def filament():
    im = canvas()
    from PIL import ImageDraw
    d = ImageDraw.Draw(im)
    pts = [(3, 13), (5, 10), (7, 8), (9, 6), (12, 3)]
    for a, b in zip(pts, pts[1:]): d.line([a, b], fill=(190, 160, 245, 255), width=2)
    for p in pts[:3]: d.point(p, fill=(236, 224, 255, 255))
    d.rectangle([11, 1, 14, 4], fill=(232, 218, 255, 255)); d.rectangle([2, 12, 5, 15], fill=(232, 218, 255, 255))
    return im
def egg(shell, spots, seed):
    im = canvas(); r = random.Random(seed)
    for y in range(16):
        for x in range(16):
            if ((x - 7.5) / 4.4) ** 2 + ((y - 8.5) / 5.6) ** 2 < 1:
                im.putpixel((x, y), shell + (255,))
    for _ in range(7):
        x, y = r.randrange(4, 12), r.randrange(4, 13)
        if im.getpixel((x, y))[3]: im.putpixel((x, y), spots + (255,)); im.putpixel((x + 1, y), spots + (255,))
    return im
save(gel(), "rift_aether_gel"); save(shard(), "rift_shard"); save(filament(), "rift_vessel_filament")
save(egg((170, 120, 240), (240, 220, 255), 1), "rift_egg_jelly_juvenile")
save(egg((140, 90, 220), (255, 200, 255), 2), "rift_egg_jelly_mature")
save(egg((96, 60, 180), (255, 160, 240), 3), "rift_egg_jelly_elder")
print("items ok")
