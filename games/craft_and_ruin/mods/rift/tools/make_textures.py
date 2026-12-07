#!/usr/bin/env python3
"""Draws The Rift's 16x16 textures (deterministic). Run: python3 make_textures.py  (writes ../textures/*.png)"""
import os, zlib
from PIL import Image
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")
os.makedirs(OUT, exist_ok=True)
def h(*a):
    return (zlib.crc32(repr(a).encode()) & 0xffff) / 65535.0
def mul(c, f): return tuple(max(0, min(255, int(v * f))) for v in c[:3]) + (255,)
def mix(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,)
def save(name, fn, size=16):
    im = Image.new("RGBA", (size, size))
    for y in range(size):
        for x in range(size): im.putpixel((x, y), fn(x, y))
    im.save(os.path.join(OUT, name))
STONE = (80, 78, 96); STONE2 = (60, 58, 76); VEIN = (150, 80, 255); VEIN2 = (205, 150, 255); RUNE = (230, 140, 60); GEM = (70, 130, 255); MOSS = (74, 110, 52)

def riftstone(x, y):                       # dark slate, cracked, with a few glowing purple seams
    c = mul(STONE, 0.85 + 0.3 * h("rs", x, y))
    if (x * 3 + y * 5) % 11 == 0 and h("v", x, y) > 0.35: return mix(c, VEIN, 0.8)
    if (x + y * 2) % 13 == 0 and h("v2", x, y) > 0.6: return VEIN + (0,) if False else mix(c, VEIN2, 0.7)
    return c
save("rift_riftstone.png", riftstone)

def mossy(x, y):
    c = riftstone(x, y)
    if y < 5 and h("m", x, y) > 0.35 or h("m2", x, y) > 0.9: return mul(MOSS, 0.8 + 0.4 * h("mm", x, y))
    return c
save("rift_riftstone_mossy.png", mossy)

def bricks(x, y):                          # carved blocks with a dark mortar line
    if y % 8 == 0 or (x + (4 if (y // 8) % 2 else 0)) % 8 == 0: return mul(STONE2, 0.8)
    return mul(riftstone(x, y), 0.95)
save("rift_riftstone_bricks.png", bricks)

def keystone_face(lit):
    def f(x, y):
        c = bricks(x, y)
        edge = min(x, y, 15 - x, 15 - y)
        if edge == 1: return mul(STONE2, 0.7)                                   # a recessed panel
        if edge == 2 and (x + y) % 2 == 0: return mix(c, RUNE, 0.85 if lit else 0.35)  # rune ticks round the panel
        d = abs(x - 7.5) + abs(y - 7.5)                                         # a diamond gem in the middle
        if d < 2.6: return mix(GEM, (225, 240, 255), 0.7 if lit else 0.35)
        if d < 4.2: return mix(GEM, (20, 40, 120), 0.55 if lit else 0.65)
        return c
    return f
save("rift_keystone.png", keystone_face(False)); save("rift_keystone_lit.png", keystone_face(True))

def portal(x, y):                          # swirling violet-blue energy with bright sparks (see-through at the edges)
    import math
    a = math.sin(x * 0.7 + math.sin(y * 0.5) * 1.6) * 0.5 + math.sin(y * 0.6 - x * 0.3) * 0.5
    t = (a + 1) / 2
    c = mix((60, 30, 150), (140, 90, 255), t)
    if h("sp", x, y) > 0.93: c = (235, 215, 255, 255)
    return c[:3] + (190,)
save("rift_portal.png", portal)

def crystal_pic(core):
    def f(x, y):
        if core:                            # a crystal on a little stone plinth
            if 12 <= y <= 14 and 3 <= x <= 12: return mul(STONE, 0.9 + 0.2 * h("p", x, y))
            if 14 < y: return (0, 0, 0, 0)
            if 11 <= y <= 11 and 4 <= x <= 11: return mul(RUNE, 0.8)
        d = abs(x - 7.5) / (4.2 - (0 if core else -1.2) - max(0, (y - 2)) * 0.12 if False else 4.0) + abs(y - (6.5 if core else 7.5)) / (5.8 if core else 7.0)
        if d < 1.0:
            t = h("cr", x // 2, y // 3) * 0.3
            c = mix((130, 70, 255), (215, 170, 255), (1 - d) * 0.9 + t * 0.4)
            if x < 7: c = mul(c, 1.15)
            return c
        return (0, 0, 0, 0)
    return f
save("rift_crystal.png", crystal_pic(False)); save("rift_core.png", crystal_pic(True))

def pedestal_top(x, y):
    c = bricks(x, y)
    if abs(x - 7.5) + abs(y - 7.5) < 3.4: return mix((60, 30, 120), VEIN, 0.5 + 0.4 * h("pt", x, y))
    return c
save("rift_pedestal_top.png", pedestal_top)
def pedestal_side(x, y):
    c = bricks(x, y)
    if y in (3, 12) and 3 <= x <= 12: return mul(RUNE, 0.75)
    return c
save("rift_pedestal_side.png", pedestal_side)

def cluster(x, y):                         # crystal cluster (plant-like cards use this)
    import math
    for cx, w, top in ((4, 2.4, 6), (8, 3.2, 1), (12, 2.2, 8)):
        if abs(x - cx) < w * (1 - max(0, (y - top)) / 22.0) and y >= top + abs(x - cx) * 0.8:
            return mix((120, 60, 245), (225, 185, 255), 1 - (y - top) / 16.0 * 0.9 + 0.1 * h("cl", x, y)) if True else None
    return (0, 0, 0, 0)
save("rift_cluster.png", cluster)
print("Rift textures written to", os.path.normpath(OUT))

# The Rift's moon: an eclipse - a black disc ringed with violet fire (the concept art's sky). 48x48, see-through round it.
import math
def eclipse(x, y):
    d = math.hypot(x - 23.5, y - 23.5)
    if d < 12.5: return (6, 3, 14, 255)                                   # the dark disc
    if d < 14.5:                                                           # the thin bright ring
        t = (d - 12.5) / 2.0
        return (int(250 - 60 * t), int(220 - 90 * t), 255, 255)
    if d < 23.5:                                                           # the corona fading out
        a = int(210 * (1 - (d - 14.5) / 9.0) ** 2.2)
        return (150, 80, 255, a)
    return (0, 0, 0, 0)
save("rift_moon.png", eclipse, 48)

# ---- animated strips (vertical, square frames; the engine plays them: animation = { frame_time }) ----------------------------------
def strip(name, frames, fn):
    im = Image.new("RGBA", (16, 16 * frames))
    for f in range(frames):
        for y in range(16):
            for x in range(16): im.putpixel((x, f * 16 + y), fn(x, y, f, frames))
    im.save(os.path.join(OUT, name))

def portal_anim(x, y, f, n):                # the swirl turns. Every term repeats exactly every 16 px (whole waves per block) and every
    ph = 2 * math.pi * f / n                # frame count, so neighbouring portal blocks join with no seam, sideways or up and down.
    u, v = 2 * math.pi * x / 16, 2 * math.pi * y / 16
    a = math.sin(2 * u + 1.3 * math.sin(v + ph) + ph) * 0.5 + math.sin(v - u - ph) * 0.35 + math.sin(u + 2 * v + 2 * ph) * 0.15
    t = (a + 1) / 2
    c = mix((60, 30, 150), (150, 100, 255), t)
    if h("sp", x * 31 + y * 17 + (f // 2) * 5) > 0.965: c = mix(c, (240, 225, 255), 0.85)
    return c[:3] + (190,)
strip("rift_portal.png", 8, portal_anim)

def charging(x, y, f, n):                   # dark violet with white-hot cracks that jump about (tiles like the portal)
    u, v = 2 * math.pi * x / 16, 2 * math.pi * y / 16
    base = mix((22, 10, 50), (70, 35, 140), (math.sin(u + 2 * math.pi * f / n) * math.sin(v - 2 * math.pi * f / n) + 1) / 2)
    crack = (x * 5 + y * 3 + f * 7) % 16 == 0 or (x * 2 - y * 7 + f * 3) % 16 == 0
    if crack and h("ck", x, y, f) > 0.3: return (255, 235, 255, 235)
    return base[:3] + (205,)
strip("rift_portal_charging.png", 6, charging)

def pnoise(x, y, f, n, k, s):               # periodic value noise (tiles every 16 px, drifts f/n of a tile across the strip)
    sx = (x + 16.0 * f / n * 1) / 16.0 * k; sy = y / 16.0 * k
    x0, y0 = int(math.floor(sx)), int(math.floor(sy)); fx, fy = sx - x0, sy - y0
    fx = fx * fx * (3 - 2 * fx); fy = fy * fy * (3 - 2 * fy)
    g = lambda a, b: h("pn", s, a % k, b % k)
    a = g(x0, y0) + (g(x0 + 1, y0) - g(x0, y0)) * fx
    b = g(x0, y0 + 1) + (g(x0 + 1, y0 + 1) - g(x0, y0 + 1)) * fx
    return a + (b - a) * fy
def cloud(x, y, f, n):                      # a puffy cumulus: bright rounded tops, lilac shadows, soft see-through edges, drifting sideways
    v = 0.55 * pnoise(x, y, f, n, 2, 1) + 0.3 * pnoise(x, y, f, n, 4, 2) + 0.15 * pnoise(x, y, f, n, 8, 3)
    puff = max(0.0, min(1.0, (v - 0.22) * 2.6))
    c = mix((215, 185, 250), (255, 252, 255), puff ** 0.6)
    return c[:3] + (int(170 + 80 * puff),)
strip("rift_cloud.png", 8, cloud)

def waterfall(x, y, f, n):                  # falling water: bright streaks that run down and wrap, so the strip loops
    yy = (y + f * 16 // n * 1) % 16
    v = 0.0
    for col, sp, ph in ((x, 1, 0),):
        pass
    streak = pnoise(x * 1, 0, 0, n, 16, 5)              # per-column brightness
    t = (y - f * 2) % 16                                 # 8 frames x 2 px = 16 px: a seamless loop
    drop = (math.sin(t / 16.0 * 2 * math.pi * 2 + h('wp', x) * 6.28) + 1) / 2
    b = max(0.0, min(1.0, 0.35 + 0.45 * drop + 0.3 * (streak - 0.5)))
    if h("fo", x, t) > 0.93: b = 1.0                      # foam flecks
    c = mix((70, 140, 235), (240, 250, 255), b ** 0.8)
    return c[:3] + (165,)
strip("rift_waterfall.png", 8, waterfall)

def mist(x, y, f, n):                       # a thin white veil of spray
    v = 0.6 * pnoise(x, y, f, n, 4, 7) + 0.4 * pnoise(x, y, f * 2, n, 8, 8)
    a = int(max(0.0, min(1.0, (v - 0.25) * 2.2)) * 175)
    return (235, 240, 255, a)
strip("rift_mist.png", 4, mist)

def glowrock(x, y):                         # riftstone full of bright violet crystal: lights the undersides of the islands
    c = mul(STONE, 0.8 + 0.3 * h("gr", x, y))
    d = min(math.hypot(x - cx, y - cy) for cx, cy in ((4, 4), (11, 5), (6, 11), (12, 12)))
    if d < 2.6: return mix((120, 60, 230), (235, 200, 255), 1 - d / 2.6)
    return c
save("rift_glowrock.png", glowrock)
print("animated strips written")

# ---- particle pictures: white, so the particle's colour tints them (8x8) ------------------------------------------------------------
def particle(name, fn, size=8):
    im = Image.new("RGBA", (size, size))
    for y in range(size):
        for x in range(size): im.putpixel((x, y), fn(x, y))
    im.save(os.path.join(OUT, name))
def spark_p(x, y):                          # a four-pointed star
    dx, dy = abs(x - 3.5), abs(y - 3.5)
    v = max(0.0, 1 - min(dx, dy) * 1.2 - max(dx, dy) * 0.28)
    return (255, 255, 255, int(255 * min(1, v * 1.4)))
def mote_p(x, y):                           # a soft round dot
    d = math.hypot(x - 3.5, y - 3.5)
    return (255, 255, 255, int(255 * max(0.0, 1 - d / 3.8) ** 0.8))
def crackle_p(x, y):                        # a bright jagged streak
    return (255, 255, 255, 255 if abs(x - (y if y < 4 else 7 - y)) <= 1 and (x + y) % 5 != 4 else 0)
particle("rift_particle_spark.png", spark_p); particle("rift_particle_mote.png", mote_p); particle("rift_particle_crackle.png", crackle_p)
print("particle pictures written")

# ---- the castle chest: dark riftstone box with violet bands and a glowing gem lock ----------------------------------------------
def chest_side(x, y):
    c = mul(STONE, 0.9 + 0.2 * h("cs", x, y))
    if y in (0, 15) or x in (0, 15): return mul(STONE2, 0.8)
    if y in (4, 5) or x in (2, 13) and y > 5: return mix((70, 40, 140), (140, 90, 240), 0.5 + 0.5 * h("cb", x, y))
    if 7 <= y <= 10 and 6 <= x <= 9: return mix((90, 200, 255), (230, 250, 255), 1 - abs(x - 7.5) / 3) if (y in (8, 9) or x in (7, 8)) else (230, 140, 60, 255)
    return c
def chest_top(x, y):
    c = mul(STONE, 0.95 + 0.2 * h("ct", x, y))
    if x in (0, 15) or y in (0, 15): return mul(STONE2, 0.8)
    if x in (2, 13): return mix((70, 40, 140), (140, 90, 240), 0.5 + 0.5 * h("cb", x, y))
    return c
save("rift_chest_side.png", chest_side); save("rift_chest_top.png", chest_top)
print("chest textures written")

def foam(x, y, f, n):                       # white spray froth: bright puffs with blue-grey hollows, drifting up
    v = 0.6 * pnoise(x, y + f * 4 * 16 // n % 16, 0, n, 4, 11) + 0.4 * pnoise(x, y, f, n, 8, 12)
    puff = max(0.0, min(1.0, (v - 0.2) * 2.4))
    c = mix((170, 205, 245), (255, 255, 255), puff ** 0.6)
    return c[:3] + (int(120 + 125 * puff),)
strip("rift_foam.png", 4, foam)
print("foam written")

def beam(x, y, f, n):                       # a column of violet-white light with streaks running up
    t = (y + f * 4) % 16
    core = 1 - abs(x - 7.5) / 8.0
    s = (math.sin(t / 16.0 * 2 * math.pi * 2 + h("bm", x) * 6) + 1) / 2
    b = max(0.0, min(1.0, core * 0.9 + s * 0.35 - 0.2))
    c = mix((140, 80, 255), (255, 245, 255), b)
    return c[:3] + (int(90 + 140 * b),)
strip("rift_beam.png", 4, beam)
print("beam written")
