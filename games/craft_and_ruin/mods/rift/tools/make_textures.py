#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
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
    c = mix((118, 84, 196), (196, 160, 244), puff ** 0.7)       # deep violet vapour, not white: it reads as depth
    return c[:3] + (int(190 + 60 * puff),)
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

# ---- Rift materials: luminescent moss, soil, Void Timber, glow-leaves, hanging roots ------------------------------------------------
def moss_top(x, y):                         # dark teal moss with bright spots of glow
    c = mul((38, 120, 110), 0.7 + 0.5 * h("mt", x, y))
    if h("mg", x, y) > 0.9: return mix(c, (150, 255, 220), 0.8)
    return c
save("rift_moss.png", moss_top)
def soil(x, y):                              # dark violet earth with pale grit
    c = mul((52, 40, 66), 0.8 + 0.4 * h("so", x, y))
    if h("sg", x, y) > 0.93: return mix(c, (140, 120, 170), 0.6)
    return c
save("rift_soil.png", soil)
def timber(x, y):                            # Void Timber: near-black wood with violet grain
    c = mul((58, 46, 76), 0.75 + 0.5 * h("tm", x // 2, y))
    if x % 4 == 1: c = mul(c, 0.7)
    if h("tv", x, y) > 0.94: return mix(c, VEIN, 0.7)
    return c
save("rift_timber.png", timber)
def timber_planks(x, y):
    c = mul((74, 58, 96), 0.85 + 0.3 * h("tp", x, y // 4))
    if y % 4 == 3: c = mul(c, 0.55)
    if x in (0, 8) and y % 8 < 4: c = mul(c, 0.7)
    return c
save("rift_timber_planks.png", timber_planks)
def glowleaf(x, y):                          # leaves that glow: teal-violet with bright tips, see-through gaps
    if h("gl", x, y) > 0.82: return (0, 0, 0, 0)
    c = mix((40, 150, 140), (140, 90, 230), h("gl2", x // 2, y // 2))
    if h("gl3", x, y) > 0.88: c = mix(c, (210, 255, 240), 0.8)
    return mul(c, 0.8 + 0.4 * h("gl4", x, y))
save("rift_glowleaf.png", glowleaf)
def root(x, y):                              # a hanging root / vine with the odd glowing bulb
    import math
    cx = 8 + int(math.sin(y * 0.6) * 2)
    if abs(x - cx) <= 1:
        c = mul((70, 50, 84), 0.8 + 0.4 * h("rt", x, y))
        if y % 5 == 2 and x == cx: return mix(c, (150, 255, 220), 0.9)
        return c
    return (0, 0, 0, 0)
save("rift_root.png", root)
print("materials written")

def crystal_ore(x, y):                       # plain grey stone with veins of violet crystal (the overworld's way to the Rift)
    c = mul((128, 128, 132), 0.85 + 0.3 * h("co", x, y))
    for cx, cy in ((4, 4), (11, 6), (6, 11), (12, 12)):
        d = abs(x - cx) + abs(y - cy) * 0.8
        if d < 2.4: return mix((125, 60, 235), (235, 200, 255), 1 - d / 2.4)
    return c
save("rift_crystal_ore.png", crystal_ore)

# ---- the Hollow Abyss: crystals lit by the lava, mushrooms, vents, lantern, geode, forge ----------------------------------------------
def warm(name_in, name_out, amount=0.5):     # the same picture, glowing pink-orange as if lava light fell on it
    im = Image.open(os.path.join(OUT, name_in)).convert("RGBA")
    out = Image.new("RGBA", im.size)
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            r, g, b, a = im.getpixel((x, y))
            if a == 0: continue
            glow = 0.55 + 0.45 * (y / (im.size[1] - 1))          # hotter towards the bottom, nearest the lava
            t = amount * glow
            out.putpixel((x, y), (min(255, int(r + (255 - r) * t * 0.9)), min(255, int(g + (150 - g) * t)), min(255, int(b + (120 - b) * t * 0.7)), a))
    out.save(os.path.join(OUT, name_out))
warm("rift_cluster.png", "rift_cluster_hot.png"); warm("rift_crystal.png", "rift_crystal_hot.png"); warm("rift_crystal_ore.png", "rift_crystal_ore_hot.png", 0.5)

def geode(x, y):                              # raw crystal: faceted violet, bright
    c = mix((95, 45, 200), (215, 160, 255), 0.5 + 0.5 * h("ge", x // 3, y // 3))
    if (x + y) % 5 == 0: c = mix(c, (255, 255, 255), 0.35)
    return c
save("rift_geode.png", geode)
def stem(x, y):                               # pale mushroom stem with soft rings
    c = mul((205, 195, 225), 0.85 + 0.2 * h("st", x, y // 2))
    if y % 5 == 0: c = mul(c, 0.8)
    return c
save("rift_mushroom_stem.png", stem)
def cap(x, y):                                # glowing violet cap with pale spots
    c = mix((120, 50, 200), (190, 110, 255), h("cp", x // 2, y // 2))
    if h("cs", x, y) > 0.9: c = mix(c, (240, 220, 255), 0.85)
    return c
save("rift_mushroom_cap.png", cap)
def spore(x, y):                              # a small glowing mushroom (a card)
    for cx, top, w in ((4, 8, 3), (9, 4, 4), (13, 9, 2)):
        if y >= top and y < top + 3 and abs(x - cx) <= w - (y - top) * 0.3: return mix((130, 60, 220), (215, 150, 255), h("sp", x, y))
        if y >= top + 3 and abs(x - cx) < 1 and y < 16: return (215, 205, 230, 255)
    return (0, 0, 0, 0)
save("rift_spore.png", spore)
def vent(x, y):                               # dark basalt with glowing orange cracks
    c = mul((38, 34, 44), 0.8 + 0.4 * h("vn", x, y))
    if (x * 5 + y * 3) % 9 == 0 or (x + y * 7) % 13 == 0: return mix((255, 120, 20), (255, 210, 90), h("vc", x, y))
    return c
save("rift_vent.png", vent)
def lantern(x, y):                            # an iron cage round a glowing violet-orange flame (a card)
    if 3 <= x <= 12 and 3 <= y <= 13:
        edge = x in (3, 12) or y in (3, 13) or x == 8
        if edge: return (50, 46, 60, 255)
        return mix((255, 150, 60), (255, 230, 150), 1 - abs(y - 8) / 5.0)
    if 6 <= x <= 9 and 0 <= y < 3: return (50, 46, 60, 255)
    return (0, 0, 0, 0)
save("rift_lantern.png", lantern)
def forge_top(x, y):                          # molten rim stones with a glowing seam
    c = bricks(x, y)
    if 4 <= x <= 11 and 4 <= y <= 11: return mix((255, 110, 20), (255, 215, 80), h("fg", x, y))
    return c
save("rift_forge_top.png", forge_top)
print("abyss textures written")
