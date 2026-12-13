# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Reef fauna: Abyssal Tide-Glider, Deep Jelly-Drifter, Sunken Reef Guardian (models, textures, animations) and the skiff/raft art.
Run:  python3 fauna.py   (needs Pillow; uses the creatures mod's tools/lib.py Model class)
Entity textures draw alpha as on/off, so the jelly's bell is a frosted lattice, not a smooth see-through colour."""
import sys, os, random, shutil
sys.path.insert(0, "/tmp/bs/games/craft_and_ruin/mods/creatures/tools")
import lib
from lib import *
HERE = "/tmp/bs/games/craft_and_ruin/mods/reef"
lib.OUT = HERE
os.makedirs(HERE + "/models", exist_ok=True); os.makedirs(HERE + "/textures", exist_ok=True)

NAVY = (22, 38, 74); DEEP = (14, 24, 52); GLOW = (96, 240, 226); PALE = (150, 190, 208)

# ---------------------------------------------------------------- Abyssal Tide-Glider: a big ray with glowing spots
def make_glider():
    m = Model("tide_glider", 128)
    def body(f, x, y, w, h):
        if f == "down": return mul(PALE, 1 + ((x + y) % 3 - 1) * 0.03)
        hsh = (x * 7 + y * 13 + (x * y) % 5) % 23
        if f == "up" and hsh == 0: return GLOW
        if f == "up" and hsh == 1: return mix(GLOW, NAVY, 0.55)
        if f in ("east", "west") and y == 0: return mix(GLOW, NAVY, 0.4)
        return mul(NAVY, 1 + ((x + y) % 4 - 1.5) * 0.04)
    def wing(f, x, y, w, h):
        if f == "down": return mul(PALE, 0.95)
        if f == "up" and (x % 6 == 2) and (y % 5 == 2): return GLOW
        if x == 0 or x == w - 1 or y == 0 or y == h - 1: return mix(GLOW, NAVY, 0.5)     # glowing rim
        return mul(NAVY, 1 + ((x * 3 + y) % 5 - 2) * 0.03)
    m.bone("root"); m.bone("body", "root", (0, 10, 0))
    m.cube("body", (-8, 8, -10), (16, 5, 20), body)
    m.cube("body", (-4, 9, -15), (8, 4, 5), body)                                          # head
    m.cube("body", (-3.5, 12.5, -14), (1.5, 1, 1.5), solid(GLOW)); m.cube("body", (2, 12.5, -14), (1.5, 1, 1.5), solid(GLOW))
    for s, n in ((1, "l"), (-1, "r")):
        m.bone("fin_" + n, "body", (s * 4, 9, -14)); m.cube("fin_" + n, (3 if s > 0 else -7, 8.5, -18), (4, 2, 5), body)   # cephalic fins
        m.bone("wing_" + n, "body", (s * 8, 11, 0))
        m.cube("wing_" + n, (8 if s > 0 else -22, 10.2, -8), (14, 2, 16), wing)
        m.bone("tip_" + n, "wing_" + n, (s * 22, 11, 0))
        m.cube("tip_" + n, (22 if s > 0 else -36, 10.5, -6), (14, 1.5, 12), wing)
    m.bone("tail", "body", (0, 10, 10)); m.cube("tail", (-1.5, 9.5, 10), (3, 2.5, 14), body)
    m.bone("tail2", "tail", (0, 10, 24)); m.cube("tail2", (-1, 9.8, 24), (2, 2, 14), body)
    m.cube("tail2", (-0.5, 9.8, 36), (1, 1, 4), solid(GLOW))
    m.save()
    fl = {}
    for n, s in (("l", 1), ("r", -1)):
        fl["wing_" + n] = rot([(0, [0, 0, s * 20]), (0.9, [0, 0, -s * 20]), (1.8, [0, 0, s * 20])])
        fl["tip_" + n] = rot([(0, [0, 0, s * 28]), (0.9, [0, 0, -s * 28]), (1.8, [0, 0, s * 28])])
    fl["tail"] = rot([(0, [0, 10, 0]), (0.9, [0, -10, 0]), (1.8, [0, 10, 0])])
    fl["tail2"] = rot([(0, [0, 16, 0]), (0.9, [0, -16, 0]), (1.8, [0, 16, 0])])
    gl = {k: rot([(0, [0, 0, v * 0.25]), (3, [0, 0, -v * 0.25]), (6, [0, 0, v * 0.25])]) for k, v in (("wing_l", 20), ("wing_r", -20))}
    gl["tail"] = rot([(0, [0, 6, 0]), (3, [0, -6, 0]), (6, [0, 6, 0])])
    save_anims("tide_glider", {"swim": anim(1.8, fl), "idle": anim(6.0, gl)}, m)

# ---------------------------------------------------------------- Deep Jelly-Drifter: frosted bell, glowing core, trailing tentacles
def make_jelly():
    m = Model("deep_jelly", 128)
    rnd = random.Random(5)
    def bell(f, x, y, w, h):
        if rnd.random() < 0.62: return None                                                 # holes: you see the core through the frost
        c = mix((120, 200, 255), GLOW, rnd.random() * 0.6)
        return mul(c, 0.8 + rnd.random() * 0.3)
    def rib(f, x, y, w, h):
        return mix((150, 230, 255), GLOW, 0.5) if (x % 4 == 0 or f in ("up", "down")) else bell(f, x, y, w, h)
    def core(f, x, y, w, h): return mul((255, 240, 150), 0.9 + ((x + y) % 3) * 0.06)
    def tent(f, x, y, w, h): return mix((130, 150, 255), GLOW, (y % 6) / 6.0)
    m.bone("root"); m.bone("bell", "root", (0, 8, 0))
    m.cube("bell", (-3, 9, -3), (6, 6, 6), core)                                          # the core first (the frost is drawn after it)
    for k, (ox, oz) in enumerate(((-5, -5), (3, -5), (-5, 3), (3, 3), (-1, -5), (-1, 3), (-5, -1), (3, -1))):
        n = "t%d" % k; m.bone(n, "bell", (ox + 1, 9, oz + 1)); m.cube(n, (ox + 0.5, -4, oz + 0.5), (1, 13, 1), tent)
        n2 = n + "b"; m.bone(n2, n, (ox + 1, -4, oz + 1)); m.cube(n2, (ox + 0.6, -14, oz + 0.6), (0.8, 10, 0.8), tent)
    m.cube("bell", (-8, 8, -8), (16, 4, 16), rib)
    m.cube("bell", (-6, 12, -6), (12, 4, 12), rib)
    m.cube("bell", (-3.5, 16, -3.5), (7, 2, 7), rib)
    m.save()
    sq = {}
    sq["bell"] = {"scale": {"0.00": [1, 1, 1], "0.45": [0.82, 1.18, 0.82], "1.00": [1, 1, 1]}}
    for k in range(8):
        sq["t%d" % k] = rot([(0, [8, 0, 0]), (0.5, [-10, 0, 6]), (1, [8, 0, 0])]); sq["t%db" % k] = rot([(0, [14, 0, 0]), (0.5, [-18, 0, 10]), (1, [14, 0, 0])])
    idle = {"bell": {"scale": {"0.00": [1, 1, 1], "2.00": [0.94, 1.06, 0.94], "4.00": [1, 1, 1]}}}
    for k in range(8):
        idle["t%d" % k] = rot([(0, [4, 0, 0]), (2, [-4, 0, 3]), (4, [4, 0, 0])])
    save_anims("deep_jelly", {"swim": anim(1.0, sq), "idle": anim(4.0, idle)}, m)

# ---------------------------------------------------------------- Sunken Reef Guardian: a mossy verdigris construct, dormant on the seabed
def make_guardian():
    m = Model("reef_guardian", 128)
    VER = (78, 150, 128); DARK = (44, 92, 84); MOSS = (58, 120, 62); BARN = (170, 168, 150); EYE = (110, 250, 235)
    rr = random.Random(9)
    def stone(f, x, y, w, h):
        r = rr.random()
        if r < 0.16: return MOSS
        if r < 0.22: return BARN
        if (x + y * 2) % 9 == 0: return DARK
        return mul(VER, 0.85 + r * 0.3)
    def rune(f, x, y, w, h):
        if f == "north" and (x == w // 2 or y == h // 2) and 1 < y < h - 1: return EYE
        return stone(f, x, y, w, h)
    def eye(f, x, y, w, h): return EYE if f == "north" else stone(f, x, y, w, h)
    m.bone("root"); m.bone("body", "root", (0, 18, 0))
    m.cube("body", (-8, 18, -5), (16, 14, 10), rune)                                         # chest
    m.cube("body", (-6, 14, -4), (12, 5, 8), stone)                                          # hips
    m.cube("body", (-10, 30, -5), (20, 4, 10), stone)                                        # shoulders
    m.cube("body", (-3, 33, 4.5), (6, 8, 3), solid(BARN))                                    # a barnacled back plate
    m.bone("head", "body", (0, 34, 0))
    m.cube("head", (-5, 34, -5), (10, 9, 10), stone)
    m.cube("head", (-4, 38, -5.2), (3, 2, 1), eye); m.cube("head", (1, 38, -5.2), (3, 2, 1), eye)   # eyes
    m.cube("head", (-1, 43, -1), (2, 4, 2), solid(MOSS))
    for s, n in ((1, "l"), (-1, "r")):
        m.bone("arm_" + n, "body", (s * 12, 32, 0))
        m.cube("arm_" + n, (10 if s > 0 else -16, 14, -3.5), (6, 20, 7), stone)
        m.bone("fist_" + n, "arm_" + n, (s * 13, 14, 0)); m.cube("fist_" + n, (9.5 if s > 0 else -17.5, 6, -4.5), (8, 8, 9), stone)
        m.bone("leg_" + n, "root", (s * 4, 14, 0)); m.cube("leg_" + n, (1 if s > 0 else -7, 0, -3.5), (6, 14, 7), stone)
        m.cube("leg_" + n, (0.5 if s > 0 else -8.5, 0, -5), (7, 3, 10), stone)               # foot
    m.save()
    T = 1.0
    walk = {"leg_l": rot([(0, [28, 0, 0]), (T / 2, [-28, 0, 0]), (T, [28, 0, 0])]), "leg_r": rot([(0, [-28, 0, 0]), (T / 2, [28, 0, 0]), (T, [-28, 0, 0])]),
            "arm_l": rot([(0, [-22, 0, 0]), (T / 2, [22, 0, 0]), (T, [-22, 0, 0])]), "arm_r": rot([(0, [22, 0, 0]), (T / 2, [-22, 0, 0]), (T, [22, 0, 0])]),
            "body": rot([(0, [0, 0, 2]), (T / 2, [0, 0, -2]), (T, [0, 0, 2])])}
    dormant = {"head": rot([(0, [38, 0, 0]), (4, [38, 0, 0])]), "body": rot([(0, [14, 0, 0]), (4, [14, 0, 0])]),
               "arm_l": rot([(0, [18, 0, 0]), (4, [18, 0, 0])]), "arm_r": rot([(0, [18, 0, 0]), (4, [18, 0, 0])])}
    wake = {"head": rot([(0, [38, 0, 0]), (0.8, [0, 0, 0]), (1.2, [-6, 0, 0]), (1.6, [0, 0, 0])]), "body": rot([(0, [14, 0, 0]), (0.8, [0, 0, 0])]),
            "arm_l": rot([(0, [18, 0, 0]), (1.0, [-10, 0, 0]), (1.6, [0, 0, 0])]), "arm_r": rot([(0, [18, 0, 0]), (1.0, [-10, 0, 0]), (1.6, [0, 0, 0])])}
    slam = {"arm_l": rot([(0, [0, 0, 0]), (0.25, [-150, 0, 0]), (0.5, [20, 0, 0]), (0.9, [0, 0, 0])]),
            "arm_r": rot([(0, [0, 0, 0]), (0.25, [-150, 0, 0]), (0.5, [20, 0, 0]), (0.9, [0, 0, 0])]), "body": rot([(0, [0, 0, 0]), (0.25, [-8, 0, 0]), (0.5, [12, 0, 0]), (0.9, [0, 0, 0])])}
    idle = {"head": rot([(0, [0, 0, 0]), (2, [3, 4, 0]), (4, [0, 0, 0])]), "arm_l": rot([(0, [0, 0, 0]), (2, [3, 0, 0]), (4, [0, 0, 0])])}
    save_anims("reef_guardian", {"walk": anim(T, walk), "dormant": anim(4.0, dormant), "wake": anim(1.6, wake, False), "slam": anim(0.9, slam, False), "idle": anim(4.0, idle)}, m)

# ---------------------------------------------------------------- skiff and raft: the transport mod's oak boat, recoloured
def make_boats():
    T = "/tmp/bs/games/craft_and_ruin/mods/transport"
    for name, tint, mixc in (("reef_skiff", (0.55, 1.05, 0.95), (60, 130, 120)), ("reef_raft", (1.05, 0.95, 0.8), (170, 150, 110))):
        shutil.copy(T + "/models/boat_oak.geo.json", HERE + "/models/boat_%s.geo.json" % name)
        for src, dst in (("boat_oak.png", "boat_%s.png" % name), ("tr_boat_oak.png", "tr_boat_%s.png" % name)):
            im = Image.open(T + "/textures/" + src).convert("RGBA")
            px = im.load()
            for yy in range(im.height):
                for xx in range(im.width):
                    r, g, b, a = px[xx, yy]
                    if a: px[xx, yy] = (*(int(max(0, min(255, c * t * 0.6 + mc * 0.4))) for c, t, mc in zip((r, g, b), tint, mixc)), a)
            im.save(HERE + "/textures/" + dst)

make_glider(); make_jelly(); make_guardian(); make_boats()
print("reef fauna written")
