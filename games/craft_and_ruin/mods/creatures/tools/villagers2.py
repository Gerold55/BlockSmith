# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Hearthfolk villagers, second generation: articulated limbs (shoulder + elbow, hip + knee), hair, clothes, tools and headwear per profession.

    python3 villagers2.py            writes models/villager_<job>_<skin>.geo.json, textures/villager_<job>_<skin>.png and models/villager.animation.json

Jobs: farmer builder forager (the lumberjack) guard elder blacksmith cleric youth child (the toddler).
Skin 0 has short hair, skin 1 a darker skin tone and long hair with a braid. Change the palettes below to recolour a job.
"""
import sys, random
sys.path.insert(0, __file__.rsplit("/", 1)[0])
from lib import *

SKINS = [(236, 194, 160), (190, 138, 100)]
HAIRS = [(84, 58, 38), (92, 56, 34)]
LEATHER = (112, 76, 48); LEATHER_D = (78, 52, 34); GOLD = (222, 180, 70); IRON = (150, 154, 162); IRON_D = (98, 102, 110)
LINEN = (222, 206, 170); BOOT = (66, 46, 34)

def noise(c, seed, v=0.05):
    r = random.Random(seed)
    return lambda: mul(c, 1 + r.uniform(-v, v))

class Pix:
    """a face painter: layers of rules, the first rule that answers wins"""
    def __init__(s, base, seed=1, v=0.045): s.base, s.rules, s.r, s.v = base, [], random.Random(seed), v
    def rule(s, fn): s.rules.append(fn); return s
    def __call__(s, f, x, y, w, h):
        for fn in s.rules:
            c = fn(f, x, y, w, h)
            if c is not None: return c
        shade = {"up": 1.08, "down": 0.78, "north": 1.0, "south": 0.93, "east": 0.88, "west": 0.88}[f]
        return mul(s.base, shade * (1 + s.r.uniform(-s.v, s.v)))

def sides(f): return f in ("north", "south", "east", "west")

# ------------------------------------------------------------------------------------------------ the person
def build(job, si):
    skin = SKINS[si]; hair = HAIRS[si]
    toddler = job == "child"
    m = Model("villager_%s_%d" % (job, si), 64)
    # (shirt, sleeves, trousers) per job
    cl = {"farmer": ((196, 170, 96), (196, 170, 96), (110, 84, 56)),
          "builder": ((180, 140, 90), (210, 190, 150), (84, 70, 60)),
          "forager": ((170, 52, 46), (170, 52, 46), (62, 84, 132)),
          "guard": ((120, 126, 136), (120, 126, 136), (70, 70, 78)),
          "elder": ((70, 100, 70), (70, 100, 70), (86, 78, 96)),
          "blacksmith": ((120, 118, 116), (120, 118, 116), (60, 56, 56)),
          "cleric": ((60, 84, 150), (60, 84, 150), (60, 84, 150)),
          "youth": ((200, 180, 140), (200, 180, 140), (92, 98, 60)),
          "child": ((236, 224, 190), (236, 224, 190), (236, 224, 190))}[job]
    shirt, sleeve, pants = cl
    sc = 1.0
    m.bone("root"); m.bone("body", "root", (0, 12, 0))
    # ---- torso
    t = Pix(shirt, 2)
    def torso(f, x, y, w, h):
        belt = job in ("forager", "builder", "guard", "blacksmith", "farmer", "youth", "elder", "cleric")
        if belt and y in (8, 9) and sides(f) and job != "cleric":
            if f == "north" and x in (3, 4) and y == 8: return GOLD
            return LEATHER_D if y == 8 else LEATHER
        if job == "forager":                                                  # red and black plaid, leather vest
            if f == "north" and (x <= 1 or x >= 6) and y >= 1 and y < 8: return None if False else LEATHER
            if (x // 2 + y // 2) % 2 == 0: return (170, 52, 46)
            return (60, 30, 30)
        if job in ("builder", "blacksmith"):                                  # apron
            ap = (118, 80, 50) if job == "builder" else (66, 48, 38)
            if f == "north" and y >= 2 and 1 <= x <= 6: return ap if not (job == "builder" and y in (5, 6) and x in (2, 3) ) else mul(ap, 0.75)
            if f == "north" and y < 2 and x in (1, 6): return ap
            if f == "south" and y < 3 and x in (2, 5): return ap
        if job == "guard":                                                    # chainmail with studded leather brigandine
            if f == "north" and 1 <= x <= 6 and y >= 1 and y <= 7:
                return mul(LEATHER, 1.1) if (x + y) % 3 else GOLD if (x * 3 + y) % 7 == 0 else mul(LEATHER, 0.9)
            return mul(IRON, 0.85 + 0.15 * ((x + y) % 2))
        if job == "elder":                                                    # woollen mantle front trim
            if f == "north" and x in (3, 4): return (150, 40, 40) if y < 8 else None
        if job == "cleric":                                                   # blue vestments, gold embroidered trim
            if f == "north" and x in (3, 4): return GOLD if y % 2 == 0 else (240, 225, 180)
            if (f == "north" or f == "south") and y == 11: return GOLD
        if job == "farmer":
            if f == "north" and y <= 7 and x in (2, 5) and y >= 2: return (122, 96, 54)       # braces
        if job == "youth":
            if f == "north" and y >= 1 and y <= 8 and (x <= 1 or x >= 6): return (150, 110, 70)  # burlap vest
        if job == "child" and f == "north" and y in (4, 5) and 3 <= x <= 4: return (210, 190, 150)
        return None
    t.rule(torso)
    m.cube("body", (-4, 12, -2), (8, 12, 4), t)
    if job == "cleric":                                                       # a long robe over the legs
        m.cube("body", (-4.4, 3, -2.4), (8.8, 9, 4.8), Pix((60, 84, 150), 9).rule(lambda f, x, y, w, h: GOLD if (y == h - 1 and sides(f)) else None))
    if job == "elder":                                                        # mantle: shoulders and a cloak down the back
        m.cube("body", (-4.6, 19, -2.6), (9.2, 5, 5.2), Pix((140, 36, 36), 4).rule(lambda f, x, y, w, h: (200, 170, 90) if y == h - 1 and sides(f) else None))
        m.cube("body", (-4.4, 5, 2.1), (8.8, 19, 1), Pix((120, 34, 34), 5))
    if job == "forager":                                                      # leather shoulder guard
        m.cube("body", (-7.2, 22, -2.6), (3.6, 2.2, 5.2), Pix(LEATHER, 6).rule(lambda f, x, y, w, h: LEATHER_D if y == 0 else None))
    if job == "guard":
        m.cube("body", (-7.2, 22, -2.8), (3.8, 2.6, 5.6), Pix(IRON, 7)); m.cube("body", (3.4, 22, -2.8), (3.8, 2.6, 5.6), Pix(IRON, 8))
    if job == "builder":                                                      # tool belt with a hammer and pouches
        m.cube("body", (-4.4, 11.4, -2.4), (8.8, 2.2, 4.8), Pix(LEATHER_D, 9))
        m.cube("body", (3.9, 9.6, -1.4), (1.6, 3, 2.8), Pix(LEATHER, 10)); m.cube("body", (-5.5, 9.6, -1.4), (1.6, 3, 2.8), Pix(LEATHER, 11))
    if job == "youth":                                                        # wicker basket on the back
        wick = Pix((176, 134, 80), 12).rule(lambda f, x, y, w, h: mul((176, 134, 80), 0.8) if (x + y) % 2 else None)
        m.cube("body", (-4.5, 11, 2.0), (9, 10, 4.5), wick)
        m.cube("body", (-4.7, 20.5, 2.2), (9.4, 1.4, 4.2), mul(LEATHER, 1.0) and Pix((120, 90, 56), 13))
        m.cube("body", (-4.5, 21.2, 1.9), (1, 1, 4.8), Pix((80, 60, 40), 14))   # strap
    if job == "blacksmith":
        m.cube("body", (-4.2, 11.8, -2.3), (8.4, 1.6, 4.6), Pix(LEATHER_D, 15))
    # ---- head
    m.bone("head", "body", (0, 24, 0))
    def head(f, x, y, w, h):
        long_hair = si == 1 and job not in ("guard", "blacksmith", "elder")
        hc = (232, 232, 232) if job == "elder" else (60, 40, 30) if job == "blacksmith" else hair
        if f == "north":
            if y == 3 and x in (1, 2, 5, 6): return mul(hc, 0.7)                                          # brows
            if y == 4 and x in (1, 6): return (250, 250, 250)
            if y == 4 and x in (2, 5): return (60, 96, 56)
            if y == 5 and x in (3, 4) and job != "child": return mul(skin, 0.86)                          # nose shadow
            if y == 6 and x in (3, 4): return mul(skin, 0.74)                                              # mouth
            if y == 5 and x in (1, 6): return mul(skin, 1.04)
            if y <= 1 or (y == 2 and x in (0, 7)): return hc
            if job == "blacksmith" and y >= 5 and (x <= 1 or x >= 6 or y == 7): return mul(hc, 1.0)
            if job == "forager" and y >= 6 and (x + y) % 2 == 0: return mul(skin, 0.82)                  # stubble
            if job == "elder" and y in (4, 5) and (x in (0, 3, 4, 7) or y == 3): return (50, 46, 44)      # glasses
            if job == "elder" and y == 3 and x not in (3, 4): return (50, 46, 44)
        if f == "up": return hc
        if f in ("east", "west", "south"):
            hairrows = 2 if not long_hair else 8
            if f == "south": hairrows = 8 if (long_hair or job == "elder") else 4
            if y < hairrows or (f != "south" and y < 3 and x >= 5): return hc
        return None
    m.cube("head", (-4, 24, -4), (8, 8, 8), Pix(skin, 3).rule(head), inflate=1.0 if toddler else None)      # a toddler has a big head
    if not toddler: m.cube("head", (-1, 26, -5.5), (2, 3, 1.5), Pix(mul(skin, 0.94), 3))                  # nose
    if si == 1 and job not in ("guard", "blacksmith", "elder", "cleric") and not toddler:               # the braid
        m.cube("head", (-1.2, 14, 3.4), (2.4, 12, 1.6), Pix(hair, 16).rule(lambda f, x, y, w, h: mul(hair, 0.7) if y % 3 == 2 else None))
        m.cube("head", (-1.4, 14, 3.3), (2.8, 1.2, 1.8), Pix((200, 60, 60), 17))
    if job == "elder":                                                                                     # long grey beard
        m.cube("head", (-3.6, 20.5, -4.6), (7.2, 5.5, 1.2), Pix((226, 226, 226), 18).rule(lambda f, x, y, w, h: mul((226, 226, 226), 0.85) if (x + y) % 4 == 0 else None))
        m.cube("head", (-4.4, 28, -4.4), (8.8, 5.2, 8.8), Pix((232, 232, 232), 19, 0.06))               # white hair
    if job == "blacksmith":
        m.cube("head", (-3.6, 21.6, -4.6), (7.2, 4.4, 1.2), Pix((60, 40, 30), 20))                      # beard
        m.cube("head", (-4.4, 29.6, -4.4), (8.8, 1.8, 8.8), Pix((40, 40, 44), 21))                      # headband
    if job == "youth":
        m.cube("head", (-4.4, 29.4, -4.4), (8.8, 1.6, 8.8), Pix((240, 236, 226), 22))
        m.cube("head", (-4.3, 29.4, 4.0), (1.4, 1.2, 3), Pix((240, 236, 226), 23))
    if job == "builder":
        m.cube("head", (-4.6, 31.6, -4.6), (9.2, 2.6, 9.2), Pix((236, 190, 52), 24))
        m.cube("head", (-4.6, 31.4, -6.4), (9.2, 0.8, 2.2), Pix((220, 174, 44), 25))
    if job == "farmer":
        m.cube("head", (-7, 31.4, -7), (14, 0.9, 14), Pix((226, 200, 110), 26).rule(lambda f, x, y, w, h: mul((226, 200, 110), 0.88) if (x + y) % 2 and f in ("up", "down") else None))
        m.cube("head", (-4.4, 32.2, -4.4), (8.8, 2.6, 8.8), Pix((216, 188, 100), 27).rule(lambda f, x, y, w, h: (150, 70, 50) if y == h - 1 and sides(f) else None))
    if job == "guard":                                                                                     # iron helm with nasal and chainmail coif
        m.cube("head", (-4.6, 27.6, -4.6), (9.2, 5.2, 9.2), Pix(IRON, 28).rule(lambda f, x, y, w, h: IRON_D if (y == 0 or y == h - 1) and sides(f) else None))
        m.cube("head", (-0.7, 25.0, -5.2), (1.4, 5, 0.9), Pix(IRON_D, 29))
        m.cube("head", (-4.4, 22, -4.4), (8.8, 5.6, 8.8), Pix(mul(IRON, 0.8), 30).rule(lambda f, x, y, w, h: mul(IRON, 0.6) if (x + y) % 2 else None) )
        m.cube("head", (-4.5, 24.2, -4.5), (9, 3.6, 9), Pix(IRON, 31))
    if job == "cleric":
        m.cube("head", (-4.4, 30.2, -4.4), (8.8, 3, 8.8), Pix((60, 84, 150), 32).rule(lambda f, x, y, w, h: GOLD if y == 0 and sides(f) else None))   # a small cap
    # ---- arms: shoulder and elbow
    forearm_bare = job in ("forager", "builder", "blacksmith", "farmer", "youth")
    glove = (50, 44, 44) if job == "blacksmith" else None
    for sgn, nm in ((1, "l"), (-1, "r")):
        ox = 4 if sgn > 0 else -7
        px = sgn * 5.5
        m.bone("upper_arm_" + nm, "body", (px, 22, 0))
        up = Pix(sleeve, 40 + sgn).rule(lambda f, x, y, w, h: (150, 40, 40) if job == "elder" and y < 2 and sides(f) else None)
        if job == "forager":
            up.rule(lambda f, x, y, w, h: ((170, 52, 46) if (x // 2 + y // 2) % 2 == 0 else (60, 30, 30)) if sides(f) else None)
        m.cube("upper_arm_" + nm, (ox, 18, -1.5), (3, 6, 3), up)
        m.bone("lower_arm_" + nm, "upper_arm_" + nm, (px, 18, 0))
        lo = Pix(skin if forearm_bare else sleeve, 50 + sgn)
        def lower(f, x, y, w, h, bare=forearm_bare):
            if f == "down": return glove or skin
            if f == "up": return None
            if glove and y >= h - 3: return glove
            if bare and y == 0 and sides(f): return mul(sleeve, 0.85)                       # the rolled cuff
            if not bare and y >= h - 1 and job in ("guard",): return IRON_D
            if not bare and y >= h - 2 and job == "cleric": return GOLD
            return None
        lo.rule(lower)
        m.cube("lower_arm_" + nm, (ox, 12, -1.5), (3, 6, 3), lo)
    # ---- legs: hip and knee
    for sgn, nm in ((1, "l"), (-1, "r")):
        ox = 0 if sgn > 0 else -4
        m.bone("upper_leg_" + nm, "body", (sgn * 2, 12, 0))
        m.cube("upper_leg_" + nm, (ox, 6, -2), (4, 6, 4), Pix(pants, 60 + sgn))
        m.bone("lower_leg_" + nm, "upper_leg_" + nm, (sgn * 2, 6, 0))
        def lower_leg(f, x, y, w, h):
            if f == "down": return BOOT
            if sides(f) and y >= h - 3: return mul(BOOT, 1.15 if y == h - 3 else 1.0) if job != "cleric" else LEATHER_D
            return None
        m.cube("lower_leg_" + nm, (ox, 0, -2), (4, 6, 4), Pix(pants, 70 + sgn).rule(lower_leg))
    # ---- what they carry (in the right hand, shield on the left arm)
    wood = Pix((126, 92, 56), 80); steel = Pix((176, 180, 190), 81)
    if job == "forager":                                                                                   # felling axe
        m.cube("lower_arm_r", (-6.4, 4, -0.6), (1.2, 15, 1.2), wood)
        m.cube("lower_arm_r", (-6.6, 15, -3.4), (1.6, 4.5, 4.4), steel)
    if job == "builder":                                                                                   # hammer
        m.cube("lower_arm_r", (-6.4, 6, -0.6), (1.2, 10, 1.2), wood)
        m.cube("lower_arm_r", (-7.4, 15, -2.4), (3.2, 2.4, 4), Pix(IRON_D, 82))
    if job == "farmer":                                                                                    # hoe
        m.cube("lower_arm_r", (-6.4, 2, -0.6), (1.2, 18, 1.2), wood)
        m.cube("lower_arm_r", (-6.6, 18.5, -3.8), (1.2, 1.6, 4.6), steel)
    if job == "blacksmith":                                                                                # smithing hammer
        m.cube("lower_arm_r", (-6.4, 6, -0.6), (1.2, 9, 1.2), wood)
        m.cube("lower_arm_r", (-8, 14.4, -2.4), (4.4, 3, 4.8), Pix(IRON_D, 83))
    if job == "elder":                                                                                     # walking staff
        m.cube("lower_arm_r", (-6.4, 0, -0.6), (1.2, 30, 1.2), wood)
        m.cube("lower_arm_r", (-7.0, 28, -1.2), (2.4, 2.4, 2.4), Pix((150, 110, 66), 84))
    if job == "guard":
        m.cube("lower_arm_r", (-6.4, 6, -0.6), (1.2, 6, 1.2), Pix(LEATHER_D, 85))                       # sword grip and blade
        m.cube("lower_arm_r", (-8.2, 11.8, -1.2), (4.8, 1.2, 2.4), Pix(GOLD, 86))
        m.cube("lower_arm_r", (-6.2, 12.6, -0.5), (0.8, 18, 1.0), steel)
        m.cube("lower_arm_l", (7.2, 6, -4.5), (1.6, 12, 9), Pix(LEATHER, 87).rule(lambda f, x, y, w, h: IRON if (x in (0, w - 1) or y in (0, h - 1)) and f in ("east", "west") else (GOLD if f in ("east", "west") and x == w // 2 and y == h // 2 else None)))
    if job == "cleric":                                                                                    # a book and a lantern
        m.cube("lower_arm_l", (4.0, 8, -3.5), (3, 4.4, 5), Pix((90, 50, 40), 88).rule(lambda f, x, y, w, h: GOLD if f in ("up", "north") and (x == 0 or y == 0) else None))
        m.cube("lower_arm_r", (-6.6, 8, -2.0), (2.4, 3.2, 2.4), Pix((60, 56, 56), 89))
        m.cube("lower_arm_r", (-6.4, 8.8, -1.8), (2.0, 1.6, 2.0), Pix((255, 214, 96), 90))
        m.cube("lower_arm_r", (-5.6, 11.2, -0.4), (0.4, 3.4, 0.4), Pix((60, 56, 56), 91))
    if job == "blacksmith":
        m.cube("lower_arm_l", (4.4, 9, -1.6), (2.4, 4, 3.2), Pix((50, 50, 54), 92))                    # tongs
    return m

def anims():
    def r(*fr): return rot([(t, v) for t, v in fr])
    T = 0.8
    walk = {"upper_leg_l": r((0, [32, 0, 0]), (T / 2, [-32, 0, 0]), (T, [32, 0, 0])), "upper_leg_r": r((0, [-32, 0, 0]), (T / 2, [32, 0, 0]), (T, [-32, 0, 0])),
            "lower_leg_l": r((0, [0, 0, 0]), (T / 4, [-5, 0, 0]), (T / 2, [26, 0, 0]), (T * 0.75, [4, 0, 0]), (T, [0, 0, 0])),
            "lower_leg_r": r((0, [26, 0, 0]), (T / 4, [4, 0, 0]), (T / 2, [0, 0, 0]), (T * 0.75, [-5, 0, 0]), (T, [26, 0, 0])),
            "upper_arm_l": r((0, [-34, 0, 0]), (T / 2, [34, 0, 0]), (T, [-34, 0, 0])), "upper_arm_r": r((0, [34, 0, 0]), (T / 2, [-34, 0, 0]), (T, [34, 0, 0])),
            "lower_arm_l": r((0, [-6, 0, 0]), (T / 2, [-28, 0, 0]), (T, [-6, 0, 0])), "lower_arm_r": r((0, [-28, 0, 0]), (T / 2, [-6, 0, 0]), (T, [-28, 0, 0])),
            "body": r((0, [0, 2, 0]), (T / 2, [0, -2, 0]), (T, [0, 2, 0])), "head": r((0, [0, -2, 0]), (T / 2, [0, 2, 0]), (T, [0, -2, 0]))}
    idle = {"head": r((0, [0, 0, 0]), (2, [3, 10, 0]), (4, [0, 0, 0]), (6, [3, -10, 0]), (8, [0, 0, 0])),
            "body": r((0, [0, 0, 0]), (2, [1.2, 0, 0]), (4, [0, 0, 0]), (6, [1.2, 0, 0]), (8, [0, 0, 0])),
            "upper_arm_l": r((0, [2, 0, 3]), (4, [-1, 0, 4]), (8, [2, 0, 3])), "upper_arm_r": r((0, [2, 0, -3]), (4, [-1, 0, -4]), (8, [2, 0, -3])),
            "lower_arm_l": r((0, [-8, 0, 0]), (4, [-12, 0, 0]), (8, [-8, 0, 0])), "lower_arm_r": r((0, [-8, 0, 0]), (4, [-12, 0, 0]), (8, [-8, 0, 0]))}
    work = {"upper_arm_r": r((0, [-50, 0, 0]), (0.2, [-125, 0, 0]), (0.45, [-30, 0, 0]), (0.8, [-50, 0, 0])),
            "lower_arm_r": r((0, [-60, 0, 0]), (0.2, [-40, 0, 0]), (0.45, [-10, 0, 0]), (0.8, [-60, 0, 0])),
            "upper_arm_l": r((0, [-30, 0, 15]), (0.45, [-45, 0, 15]), (0.8, [-30, 0, 15])), "lower_arm_l": r((0, [-50, 0, 0]), (0.8, [-50, 0, 0])),
            "body": r((0, [4, 0, 0]), (0.2, [-3, 0, 0]), (0.45, [8, 0, 0]), (0.8, [4, 0, 0])), "head": r((0, [6, 0, 0]), (0.8, [6, 0, 0]))}
    sleep = {"body": r((0, [-90, 0, 0]), (1, [-90, 0, 0])), "head": r((0, [90, 0, 0]), (1, [90, 0, 0]))}
    sit = {"upper_leg_l": r((0, [-90, 0, 0]), (1, [-90, 0, 0])), "upper_leg_r": r((0, [-90, 0, 0]), (1, [-90, 0, 0])),
           "upper_arm_l": r((0, [-25, 0, 0]), (1, [-25, 0, 0])), "upper_arm_r": r((0, [-25, 0, 0]), (1, [-25, 0, 0])),
           "lower_arm_l": r((0, [-50, 0, 0]), (1, [-50, 0, 0])), "lower_arm_r": r((0, [-50, 0, 0]), (1, [-50, 0, 0]))}
    return {"walk": anim(T, walk), "idle": anim(8.0, idle), "work": anim(0.8, work), "sleep": anim(1.0, sleep), "sit": anim(1.0, sit)}

JOBS = ["farmer", "builder", "forager", "guard", "elder", "blacksmith", "cleric", "youth", "child"]
if __name__ == "__main__":
    last = None
    for job in JOBS:
        for si in (0, 1):
            m = build(job, si)
            m.save(texname="villager_%s_%d" % (job, si)); last = m
    save_anims("villager", anims(), last)
    print("ok", len(JOBS) * 2, "villagers")
