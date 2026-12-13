#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""The Thornling (redesign after the concept sheet): model, animations, four variant textures, drop item pictures, spawn eggs.

Run from this folder:  python3 thornling.py
Writes ../models/thornling.geo.json + thornling.animation.json, ../textures/thornling*.png (forest = thornling.png, ruins, blossom,
withered), creatures_vine_fiber / leaf_cluster / ancient_sap / thorn_shard and the three new spawn eggs.

A tall, lanky wooden skeleton: a skull with a crown of leaves and thorn antlers, glowing eyes, a ribcage wrapped in vines, mossy
shoulders, root feet, hanging vines, and a twisted bow. All variants share one model; only the paint changes."""
import sys, zlib
from lib import *
from PIL import Image

def hsh(*a):
    h = 2166136261
    for v in a: h = ((h ^ (zlib.crc32(v.encode()) & 0xFFFF if isinstance(v, str) else int(v) & 0xFFFFFFFF)) * 16777619) & 0xFFFFFFFF
    return (h >> 8) / float(1 << 24)

# ---- palettes ------------------------------------------------------------------------------------------------------------------
PAL = {
    "forest":   dict(bark=(78, 56, 38), bark2=(112, 82, 54), dark=(34, 26, 20), leaf=[(62, 112, 40), (44, 88, 34), (118, 164, 62)],
                     vine=(54, 98, 38), bone=(168, 172, 112), bone2=(128, 134, 84), eye=(255, 196, 40), eye2=(255, 240, 150),
                     thorn=(206, 196, 150), flower=None, armor=None),
    "ruins":    dict(bark=(74, 76, 72), bark2=(108, 110, 102), dark=(26, 28, 30), leaf=[(52, 78, 48), (38, 60, 40), (86, 112, 70)],
                     vine=(44, 70, 44), bone=(150, 152, 144), bone2=(106, 108, 102), eye=(255, 170, 40), eye2=(255, 226, 140),
                     thorn=(170, 172, 166), flower=None, armor=(64, 66, 70)),
    "blossom":  dict(bark=(66, 52, 44), bark2=(100, 78, 62), dark=(30, 22, 26), leaf=[(54, 100, 50), (38, 74, 44), (96, 150, 76)],
                     vine=(50, 90, 52), bone=(150, 160, 140), bone2=(108, 120, 104), eye=(255, 190, 60), eye2=(255, 238, 160),
                     thorn=(196, 186, 170), flower=[(186, 88, 214), (226, 130, 236), (150, 70, 190)], armor=None),
    "withered": dict(bark=(104, 72, 46), bark2=(140, 100, 62), dark=(38, 26, 18), leaf=[(122, 88, 40), (90, 62, 32), (160, 120, 54)],
                     vine=(100, 76, 38), bone=(186, 164, 118), bone2=(148, 126, 88), eye=(255, 150, 30), eye2=(255, 218, 110),
                     thorn=(224, 206, 160), flower=None, armor=None),
}

def _lift(c, k): return tuple(min(255, int(v * k)) for v in c)
for _v in PAL.values():                              # entities are drawn with the world's light: paint brighter than it should look
    for _k in ("bark", "bark2", "vine", "bone", "bone2", "thorn", "armor"):
        if _v[_k]: _v[_k] = _lift(_v[_k], 1.45)
    _v["leaf"] = [_lift(c, 1.5) for c in _v["leaf"]]
    if _v["flower"]: _v["flower"] = [_lift(c, 1.15) for c in _v["flower"]]

def painters(p, seed):
    bark, bark2, dark, leaf, vine = p["bark"], p["bark2"], p["dark"], p["leaf"], p["vine"]
    bone, bone2, eye, eye2, thorn = p["bone"], p["bone2"], p["eye"], p["eye2"], p["thorn"]
    flower, armor = p["flower"], p["armor"]

    def wood(f, x, y, w, h):                        # bark with vertical grain
        g = hsh(seed, "g", f, x // 1, y // 3)
        c = bark2 if g > 0.62 else bark
        if hsh(seed, "k", f, x, y) > 0.9: c = dark
        k = {"up": 1.12, "down": 0.7}.get(f, 1.0)
        return mul(c, k * (0.94 + 0.12 * hsh(seed, "n", f, x, y)))

    def mossy(f, x, y, w, h):                       # bark with moss / vine patches
        c = wood(f, x, y, w, h)
        r = hsh(seed, "m", f, x // 2, y // 2)
        if r > 0.68: return mul(vine, 0.9 + 0.3 * hsh(seed, "mm", f, x, y))
        return c

    def leafy(f, x, y, w, h):                       # a cluster of leaves, a few flowers on the blossom variant
        r = hsh(seed, "l", f, x, y)
        if flower and r > 0.86: return flower[int(hsh(seed, "f", f, x, y) * len(flower)) % len(flower)]
        c = leaf[int(r * 3) % 3]
        return mul(c, {"up": 1.15, "down": 0.65}.get(f, 0.95) * (0.9 + 0.2 * hsh(seed, "ln", f, x, y)))

    def vines(f, x, y, w, h):
        r = hsh(seed, "v", f, x, y)
        return mul(vine, 0.8 + 0.4 * r) if r < 0.85 else mul(leaf[1], 1.0)

    def skull(f, x, y, w, h):
        if f == "north":                            # the face: leafy brow, deep sockets with a bright glow, a nose, a few teeth
            if y <= 1: return leafy(f, x, y, w, h) if hsh(seed, "br", x, y) > 0.3 else mul(bone2, 0.9)
            if y in (3, 4, 5) and x in (1, 2, 6, 7):
                if y == 4 or (y == 3 and x in (2, 6)) or (y == 5 and x in (2, 6)): return eye2 if (y == 4 and x in (2, 6)) else eye
                return mul(dark, 1.1)
            if y == 2 and x in (1, 2, 6, 7): return mul(dark, 1.4)
            if x == 4 and y in (5, 6): return dark
            if y == 7 and 2 <= x <= 6: return mul(bone, 1.0) if x % 2 == 0 else mul(dark, 1.3)
            if y >= 7: return mossy(f, x, y, w, h)
            if x in (0, 8) and y >= 2: return mossy(f, x, y, w, h)
            return mul(bone, 0.9 + 0.16 * hsh(seed, "sk", x, y)) if hsh(seed, "sm", x, y) < 0.88 else mul(vine, 1.0)
        if f == "up": return leafy(f, x, y, w, h)
        if f == "south": return leafy(f, x, y, w, h)
        r = hsh(seed, "sd", f, x, y)
        return mossy(f, x, y, w, h) if r > 0.45 or y < 2 else mul(bone2, 0.9)

    def ribs(f, x, y, w, h):                        # a bark torso: moss and vines, a hollow dark chest with a few pale ribs
        if f == "north":
            if 2 <= x <= w - 3 and 2 <= y <= h - 3:
                if y % 3 == 0: return mul(bone, 0.85 + 0.2 * hsh(seed, "r", x, y))
                return mul(dark, 1.4 + 0.5 * hsh(seed, "rd", x, y))
            if (x + y) % 6 == 0 and hsh(seed, "vr", x, y) > 0.25: return vines(f, x, y, w, h)
        return mossy(f, x, y, w, h)

    def plate(f, x, y, w, h):                       # ruins armour: hard dark plates; others: bark
        if armor:
            e = x in (0, w - 1) or y in (0, h - 1)
            return mul(armor, (0.7 if e else 1.0) * (0.92 + 0.16 * hsh(seed, "ar", f, x, y)))
        return mossy(f, x, y, w, h)

    def thornc(f, x, y, w, h): return mul(thorn, 0.85 + 0.25 * hsh(seed, "th", f, x, y))
    def bow(f, x, y, w, h): return wood(f, x, y, w, h) if hsh(seed, "bw", f, x, y) > 0.25 else mul(vine, 0.9)
    def string(f, x, y, w, h): return (226, 220, 196)
    def hanging(f, x, y, w, h): return vines(f, x, y, w, h)
    return dict(wood=wood, mossy=mossy, leafy=leafy, vines=vines, skull=skull, ribs=ribs, plate=plate, thorn=thornc, bow=bow, string=string,
                hanging=hanging)

# ---- the model -------------------------------------------------------------------------------------------------------------------
def build(variant):
    p = PAL[variant]; K = painters(p, variant)
    m = Model("thornling", 128)
    m.bone("root")
    m.bone("body", "root", (0, 14, 0))
    # legs: thick gnarled thigh with a leaf clump, knee thorn, vine-wrapped shin, a foot of roots
    for sgn, ln in ((1, "leg_l"), (-1, "leg_r")):
        m.bone(ln, "body", (sgn * 2.6, 14, 0))
        ox = 0.5 if sgn > 0 else -4.5
        m.cube(ln, (ox, 7, -2), (4, 7, 4), K["mossy"])
        m.cube(ln, (ox - 0.3, 9, -2.5), (2.6, 3.5, 1.4), K["leafy"])
        m.cube(ln, (ox + 0.4, 5.5, -2.6), (3.2, 2, 1), K["thorn"])
        m.cube(ln, (ox + 0.4, 1.4, -1.6), (3.2, 5.8, 3.2), K["vines"])
        m.cube(ln, (ox - 0.5, 0, -3.5), (5, 1.4, 6.5), K["wood"])
        for i, dx in enumerate((-0.5, 1.2, 3.0)):
            m.cube(ln, (ox + dx, 0, -5.6 - (i == 1) * 0.8), (1.2, 1.1, 2.3), K["wood"])
    # pelvis and a skirt of hanging vines and leaves
    m.cube("body", (-4.5, 14, -2), (9, 3, 4), K["mossy"])
    m.cube("body", (-4, 10, -2.7), (8, 5, 0.7), K["hanging"])
    m.cube("body", (-4, 10.5, 2.0), (8, 5, 0.7), K["hanging"])
    m.cube("body", (-5.1, 11, -1), (1, 4, 2), K["hanging"]); m.cube("body", (4.1, 11, -1), (1, 4, 2), K["hanging"])
    # torso: bark with moss, vines and a few ribs showing; spine thorns; a broad yoke across the shoulders
    m.cube("body", (-4, 17, -2), (8, 10, 4), K["ribs"])
    m.cube("body", (-1.4, 17, 1.8), (2.8, 10, 1.2), K["mossy"])
    for yy in (18, 21, 24): m.cube("body", (-0.5, yy, 3), (1, 1.8, 1), K["thorn"])
    m.cube("body", (-0.6, 26, 2.8), (1.2, 3.5, 1.4), K["thorn"])
    m.cube("body", (-6, 25, -2.5), (12, 2.5, 5), K["plate"])
    m.cube("body", (-1.2, 27, -1.2), (2.4, 1.2, 2.4), K["wood"])
    m.cube("body", (-3.5, 20, -2.6), (3, 2.5, 1), K["leafy"])                              # a patch of leaves on the chest
    # head: a big pale skull wrapped in a thick crown of leaves, with antler thorns
    m.bone("head", "body", (0, 27, 0))
    m.cube("head", (-4.5, 27.5, -4), (9, 9, 8), K["skull"])
    m.cube("head", (-5.6, 36, -5.1), (11.2, 2.4, 10.2), K["leafy"])
    m.cube("head", (-4.2, 38.4, -3.8), (8.4, 2.2, 7.6), K["leafy"])
    m.cube("head", (-5.4, 28.5, 4), (10.8, 9, 2), K["leafy"])                             # hair down the back
    m.cube("head", (-6.2, 29.5, -3.5), (1.8, 7.5, 7), K["leafy"]); m.cube("head", (4.4, 29.5, -3.5), (1.8, 7.5, 7), K["leafy"])
    m.cube("head", (-4.8, 34.4, -5.3), (9.6, 2.2, 1.3), K["leafy"])                       # fringe over the brow
    m.cube("head", (-2.2, 24.8, -3.2), (4.4, 2.8, 4), K["mossy"])                          # a mossy beard / jaw
    for x in (-4.2, -0.6, 3.2): m.cube("head", (x, 40.4, -0.8), (1, 3.4, 1), K["thorn"])
    m.cube("head", (-6.8, 34, -0.5), (1.2, 3.2, 1), K["thorn"]); m.cube("head", (5.6, 34, -0.5), (1.2, 3.2, 1), K["thorn"])
    # arms: thick and gnarled, a leafy pauldron with a second clump on top, vine wraps, root fingers
    for sgn, an in ((1, "arm_l"), (-1, "arm_r")):
        m.bone(an, "body", (sgn * 6.2, 26.5, 0))
        ox = 4.4 if sgn > 0 else -8
        m.cube(an, (ox, 13.5, -1.8), (3.6, 13, 3.6), K["mossy"])
        m.cube(an, (ox - 0.2, 13.8, -2.0), (4, 1.8, 4), K["vines"])
        m.cube(an, (ox - 0.2, 18.5, -2.0), (4, 1.6, 4), K["vines"])
        m.cube(an, (ox + (3.3 if sgn > 0 else -1.6), 21, -0.6), (1.7, 2.4, 1.2), K["thorn"])
        m.cube(an, (ox - 0.4, 15.5, -2.6), (2.6, 3, 1.6), K["leafy"])
        for i in range(3): m.cube(an, (ox + 0.2 + i * 1.1, 10.8, -1.3), (0.9, 3.2, 0.9), K["wood"])
        m.cube(an, (ox - 1.0 if sgn > 0 else ox - 1.6, 25.5, -3), (6.2, 3.6, 6), K["leafy"])   # pauldron
        m.cube(an, (ox + 0.2 if sgn > 0 else ox - 0.2, 29, -2), (3.6, 2.4, 4), K["leafy"])
    # the bow in the left (+x) hand: a big gnarled limb with thorns and a string
    m.bone("bow", "arm_l", (6, 12.5, -1.5))
    m.cube("bow", (5.6, 9.5, -4.6), (2.2, 6, 2.2), K["bow"])
    for sgn in (1, -1):
        base = 15.5 if sgn > 0 else 9.5
        d = 1 if sgn > 0 else -1
        m.cube("bow", (5.6, base if sgn > 0 else base - 3.5, -4.2), (2.2, 3.5, 2), K["bow"])
        m.cube("bow", (5.6, base + (3.5 if sgn > 0 else -7.0), -3.2), (2.2, 3.5, 2), K["bow"])
        m.cube("bow", (5.6, base + (7.0 if sgn > 0 else -10.2), -2.2), (2.2, 3.2, 1.8), K["bow"])
        m.cube("bow", (7.6, base + (1 if sgn > 0 else -1.5), -3.8), (0.9, 1.6, 0.9), K["thorn"])
        m.cube("bow", (7.6, base + (5 if sgn > 0 else -5), -2.8), (0.9, 1.6, 0.9), K["thorn"])
    m.cube("bow", (6.4, 3.0, -1.4), (0.5, 22.6, 0.5), K["string"])
    # loose vines that sway
    m.bone("vines", "body", (0, 26, 0))
    for i, (x, z) in enumerate(((-4.4, -2.3), (3.8, -2.3), (-4.2, 2.0), (3.6, 2.0), (0, -2.3), (-2, 2.2), (2, 2.2))):
        m.cube("vines", (x, 15 - (i % 2) * 2, z), (0.7, 9 + (i % 3), 0.7), K["hanging"])
    return m

# ---- animations ------------------------------------------------------------------------------------------------------------------
def animations(m):
    T = 0.9
    def sw(a, ph=1): return rot([(0, [a * ph, 0, 0]), (T / 2, [-a * ph, 0, 0]), (T, [a * ph, 0, 0])])
    walk = {"leg_l": sw(28), "leg_r": sw(28, -1), "arm_r": sw(24, -1), "arm_l": rot([(0, [8, 0, 0]), (T / 2, [-8, 0, 0]), (T, [8, 0, 0])]),
            "body": rot([(0, [0, 0, 2]), (T / 2, [0, 0, -2]), (T, [0, 0, 2])]), "head": rot([(0, [2, 0, 0]), (T / 2, [-2, 0, 0]), (T, [2, 0, 0])]),
            "vines": rot([(0, [0, 0, 8]), (T / 2, [0, 0, -8]), (T, [0, 0, 8])])}
    idle = {"head": rot([(0, [0, 0, 0]), (2, [3, 10, 0]), (4, [0, 0, 0]), (6, [3, -10, 0]), (8, [0, 0, 0])]),
            "body": rot([(0, [0, 0, 0]), (2, [1.5, 0, 0]), (4, [0, 0, 0]), (6, [1.5, 0, 0]), (8, [0, 0, 0])]),
            "vines": rot([(0, [0, 0, 3]), (2, [0, 0, -3]), (4, [0, 0, 3]), (6, [0, 0, -3]), (8, [0, 0, 3])]),
            "arm_r": rot([(0, [0, 0, 0]), (4, [4, 0, 3]), (8, [0, 0, 0])])}
    run = {"leg_l": rot([(0, [42, 0, 0]), (0.25, [-42, 0, 0]), (0.5, [42, 0, 0])]), "leg_r": rot([(0, [-42, 0, 0]), (0.25, [42, 0, 0]), (0.5, [-42, 0, 0])]),
           "arm_r": rot([(0, [-48, 0, 0]), (0.25, [48, 0, 0]), (0.5, [-48, 0, 0])]), "arm_l": rot([(0, [20, 0, 0]), (0.25, [-20, 0, 0]), (0.5, [20, 0, 0])]),
           "body": rot([(0, [10, 0, 0]), (0.5, [10, 0, 0])]), "vines": rot([(0, [-12, 0, 0]), (0.25, [12, 0, 0]), (0.5, [-12, 0, 0])])}
    # aim: bow arm out, bow upright (the bow bone turns back against the arm), the other hand pulling the string
    aim = {"arm_l": rot([(0, [-90, 0, 0]), (1.2, [-90, 0, 0])]), "bow": rot([(0, [90, 0, 0]), (1.2, [90, 0, 0])]),
           "arm_r": rot([(0, [-90, 40, 0]), (0.6, [-80, 20, 0]), (1.2, [-90, 40, 0])]), "head": rot([(0, [0, -8, 0]), (1.2, [0, -8, 0])]),
           "vines": rot([(0, [0, 0, 2]), (0.6, [0, 0, -2]), (1.2, [0, 0, 2])])}
    shoot = {"arm_l": rot([(0, [-90, 0, 0]), (0.3, [-90, 0, 0])]), "bow": rot([(0, [90, 0, 0]), (0.3, [90, 0, 0])]),
             "arm_r": rot([(0, [-80, 20, 0]), (0.08, [-100, 10, 0]), (0.3, [-90, 40, 0])]), "body": rot([(0, [-5, 0, 0]), (0.3, [0, 0, 0])])}
    hurt = {"body": rot([(0, [0, 0, 0]), (0.12, [-14, 0, 4]), (0.4, [0, 0, 0])]), "head": rot([(0, [0, 0, 0]), (0.12, [-22, 10, 0]), (0.4, [0, 0, 0])]),
            "arm_l": rot([(0, [0, 0, 0]), (0.12, [30, 0, -20]), (0.4, [0, 0, 0])]), "arm_r": rot([(0, [0, 0, 0]), (0.12, [30, 0, 20]), (0.4, [0, 0, 0])]),
            "vines": rot([(0, [0, 0, 0]), (0.12, [0, 0, 25]), (0.4, [0, 0, 0])])}
    death = {"root": rot([(0, [0, 0, 0]), (0.5, [40, 0, 0]), (0.9, [88, 0, 0]), (1.0, [84, 0, 0]), (1.2, [88, 0, 0])]),
             "head": rot([(0, [0, 0, 0]), (0.5, [-20, 0, 0]), (1.2, [-30, 20, 0])]),
             "arm_l": rot([(0, [0, 0, 0]), (0.5, [40, 0, -30]), (1.2, [20, 0, -50])]), "arm_r": rot([(0, [0, 0, 0]), (0.5, [40, 0, 30]), (1.2, [20, 0, 50])]),
             "leg_l": rot([(0, [0, 0, 0]), (1.2, [-12, 0, 0])]), "leg_r": rot([(0, [0, 0, 0]), (1.2, [10, 0, 0])])}
    save_anims("thornling", {"walk": anim(T, walk), "idle": anim(8.0, idle), "aim": anim(1.2, aim), "shoot": anim(0.3, shoot, False),
                             "run": anim(0.5, run), "hurt": anim(0.4, hurt, False), "death": anim(1.2, death, False)}, m)

# ---- item pictures -------------------------------------------------------------------------------------------------------------
def canvas(): return Image.new("RGBA", (16, 16), (0, 0, 0, 0))
def px(im, pts, c):
    for x, y in pts:
        if 0 <= x < 16 and 0 <= y < 16: im.putpixel((x, y), tuple(c) + (255,) if len(c) == 3 else c)
def outline(im, c=(24, 20, 18)):
    src = im.copy()
    for y in range(16):
        for x in range(16):
            if src.getpixel((x, y))[3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < 16 and 0 <= ny < 16 and src.getpixel((nx, ny))[3] > 0: im.putpixel((x, y), tuple(c) + (255,)); break
    return im
def save_item(im, name): outline(im).save(f"{OUT}/textures/{name}.png")

def items():
    im = canvas()                                                                          # vine fiber: twisted strands
    for i in range(13):
        px(im, [(2 + i, 12 - (i * 8) // 13 + (1 if i % 4 < 2 else 0))], (70, 120, 46)); px(im, [(2 + i, 13 - (i * 8) // 13 + (1 if i % 4 < 2 else 0))], (44, 88, 34))
        px(im, [(3 + i, 9 - (i * 5) // 13 + (1 if i % 4 >= 2 else 0))], (96, 150, 60))
    px(im, [(2, 13), (3, 13), (13, 4), (14, 4), (13, 3)], (120, 90, 56)); save_item(im, "creatures_vine_fiber")
    im = canvas()                                                                          # leaf cluster
    for cx, cy, c in ((6, 8, (54, 110, 42)), (10, 6, (86, 150, 58)), (8, 11, (40, 88, 36))):
        for y in range(16):
            for x in range(16):
                if ((x - cx) / 3.6) ** 2 + ((y - cy) / 2.6) ** 2 <= 1: im.putpixel((x, y), mul(c, 0.9 + 0.2 * hsh("lc", x, y)) + (255,))
    px(im, [(5, 8), (6, 8), (7, 8), (9, 6), (10, 6), (11, 6), (7, 11), (8, 11)], (150, 200, 90)); save_item(im, "creatures_leaf_cluster")
    im = canvas()                                                                          # ancient sap: a glowing amber drop
    for y in range(16):
        for x in range(16):
            d = ((x - 7.5) / 4.6) ** 2 + ((y - 9.5) / 5) ** 2
            if d <= 1 or (6 <= x <= 9 and 2 <= y <= 5 and abs(x - 7.5) <= (y - 1.5) * 0.8):
                t = max(0, 1 - d)
                im.putpixel((x, y), mix((196, 100, 20), (255, 200, 60), t) + (255,))
    px(im, [(6, 8), (6, 9), (7, 8)], (255, 244, 170)); px(im, [(10, 12), (9, 13)], (150, 70, 14)); save_item(im, "creatures_ancient_sap")
    im = canvas()                                                                          # thorn: a curved grey-bone spike
    for i in range(11):
        px(im, [(3 + i, 12 - i), (4 + i, 12 - i)], mix((226, 220, 196), (150, 146, 128), i / 10.0))
        if i < 9: px(im, [(3 + i, 13 - i)], (110, 96, 78))
    px(im, [(2, 13), (3, 13), (2, 12), (1, 14)], (96, 70, 44)); px(im, [(11, 3), (12, 3), (12, 4)], (140, 190, 84)); save_item(im, "creatures_thorn_shard")
    EGG = {"thornling_ruins": ((92, 96, 90), (170, 172, 160)), "thornling_blossom": ((74, 108, 66), (214, 120, 226)),
           "thornling_withered": ((120, 84, 50), (214, 190, 120))}
    for nm, (a, b) in EGG.items():
        im = canvas()
        for y in range(16):
            for x in range(16):
                if ((x - 7.5) / 4.4) ** 2 + ((y - 8.5) / 5.6) ** 2 <= 1: im.putpixel((x, y), mul(a, 0.95 + 0.1 * hsh(nm, x, y)) + (255,))
        for i in range(7):
            x, y = 4 + int(hsh(nm, i, 1) * 8), 4 + int(hsh(nm, i, 2) * 9)
            if im.getpixel((x, y))[3]: px(im, [(x, y), (x + 1, y)], b)
        save_item(im, "creatures_egg_" + nm)

if __name__ == "__main__":
    for v, tex in (("ruins", "thornling_ruins"), ("blossom", "thornling_blossom"), ("withered", "thornling_withered"), ("forest", "thornling")):
        m = build(v); m.save(texname=tex)                    # (forest last: it leaves the model files for everybody)
    animations(m)
    items()
    print("Thornling: model, animations, 4 textures, items written; texture", m.im.size)
