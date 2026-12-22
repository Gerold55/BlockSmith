# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Generates furnishings' pictures and the armor stand model. Run: python3 tools/make_assets.py (from this mod's folder).
Uses the creatures mod's tools/lib.py (Model, animation helpers)."""
import sys, os, random
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "creatures", "tools"))
import lib
from lib import *
MOD = os.path.abspath(os.path.join(HERE, ".."))
lib.OUT = MOD
os.makedirs(MOD + "/models", exist_ok=True); os.makedirs(MOD + "/textures", exist_ok=True)

def tex(name, fn):
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    for y in range(16):
        for x in range(16):
            c = fn(x, y)
            if c: im.putpixel((x, y), tuple(c) + ((255,) if len(c) == 3 else ()))
    im.save(f"{MOD}/textures/{name}.png")

def canvas(): return Image.new("RGBA", (16, 16), (0, 0, 0, 0))
def P(im, pts, c):
    for x, y in pts:
        if 0 <= x < 16 and 0 <= y < 16: im.putpixel((x, y), tuple(c) + (255,))
def save(im, name):
    src = im.copy()                                   # a dark outline round the shape, like the other item pictures
    for y in range(16):
        for x in range(16):
            if src.getpixel((x, y))[3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < 16 and 0 <= ny < 16 and src.getpixel((nx, ny))[3] > 0: im.putpixel((x, y), (40, 30, 28, 255)); break
    im.save(f"{MOD}/textures/{name}.png")

r = random.Random(7)
# flower pot: terracotta, a darker rim line near the top
def pot(x, y):
    base = (158, 84, 58)
    k = 1 + r.uniform(-.06, .06)
    if y in (0, 1): k *= 1.12
    if y == 2: k *= .8
    return mul(base, k)
tex("furn_pot", pot)
tex("furn_pot_soil", lambda x, y: mul((96, 66, 42), 1 + r.uniform(-.12, .12)))

# gunpowder: a grey-black pile of grains
def pile(img, cx, cy, rad, c1, c2, seed):
    rr = random.Random(seed)
    for y in range(16):
        for x in range(16):
            d = ((x - cx) / rad) ** 2 + ((y - cy) / (rad * .7)) ** 2
            if d <= 1 and rr.random() < .93: img.putpixel((x, y), (mix(c1, c2, rr.random()) + (255,)))
im = canvas(); pile(im, 7.5, 9, 6, (52, 52, 56), (118, 118, 124), 3)
for p in ((4, 6), (10, 5), (12, 9), (6, 12)): P(im, [p], (150, 150, 156))
save(im, "furn_gunpowder")

# saddle: brown leather seat, two straps, a metal ring
im = canvas()
for y in range(5, 12):
    for x in range(2, 14): im.putpixel((x, y), mul((128, 80, 44), 1 + r.uniform(-.07, .07)) + (255,))
for x in range(2, 14): im.putpixel((x, 5), mul((150, 98, 56), 1) + (255,))
for y in range(11, 15):
    for x in (4, 5, 10, 11): im.putpixel((x, y), mul((98, 60, 34), 1 + r.uniform(-.05, .05)) + (255,))
for x in range(3, 13): im.putpixel((x, 8), (86, 52, 30, 255))
for p in ((4, 14), (5, 14), (10, 14), (11, 14)): im.putpixel(p, (190, 190, 196, 255))
for y in range(3, 6):
    for x in (6, 7, 8, 9): im.putpixel((x, y), (110, 68, 38, 255))
save(im, "furn_saddle")

# armor stand item: a little stand with a plate
im = canvas()
wood = (150, 118, 72)
for y in range(1, 12): im.putpixel((7, y), mul(wood, 1 + r.uniform(-.05, .05)) + (255,)); im.putpixel((8, y), mul(wood, .85) + (255,))
for x in range(3, 13): im.putpixel((x, 4), mul(wood, 1.05) + (255,))
for x in range(2, 14): im.putpixel((x, 14), (130, 130, 134, 255)); im.putpixel((x, 13), (160, 160, 164, 255))
for y in (11, 12): im.putpixel((5, y), mul(wood, .9) + (255,)); im.putpixel((10, y), mul(wood, .9) + (255,))
save(im, "furn_armor_stand")

# ---- armor stand model: thin wooden sticks on a stone plate (like Minecraft's)
W = (160, 126, 80); S = (136, 136, 140)
m = Model("armor_stand", 64)
m.bone("root")
m.cube("root", (-6, 0, -6), (12, 1, 12), shaded(S, seed=2))                      # base plate
m.bone("body", "root", (0, 12, 0))
m.cube("body", (-1, 12, -1), (2, 12, 2), shaded(W, seed=3))                      # centre post
m.cube("body", (-6, 22, -1), (12, 2, 2), shaded(W, seed=4))                      # shoulders
m.cube("body", (-3, 11, -1), (6, 1, 2), shaded(W, seed=5))                      # hips
m.bone("head", "body", (0, 24, 0))
m.cube("head", (-1, 24, -1), (2, 7, 2), shaded(W, seed=6))                       # head stick
m.bone("arm_r", "body", (-6, 23, 0)); m.cube("arm_r", (-8, 14, -1), (2, 10, 2), shaded(W, seed=7))
m.bone("arm_l", "body", (6, 23, 0));  m.cube("arm_l", (6, 14, -1), (2, 10, 2), shaded(W, seed=8))
m.bone("leg_r", "root", (-2, 12, 0)); m.cube("leg_r", (-3, 1, -1), (2, 11, 2), shaded(W, seed=9))
m.bone("leg_l", "root", (2, 12, 0));  m.cube("leg_l", (1, 1, -1), (2, 11, 2), shaded(W, seed=10))
m.save()
def hold(d): return rot([(0, d), (1, d)])
save_anims("armor_stand", {
    "idle": anim(2.0, {"arm_r": hold([0, 0, 5]), "arm_l": hold([0, 0, -5]), "leg_r": hold([0, 0, 2]), "leg_l": hold([0, 0, -2])}),
    "pose_out": anim(2.0, {"arm_r": hold([0, 0, 70]), "arm_l": hold([0, 0, -70]), "leg_r": hold([0, 0, 8]), "leg_l": hold([0, 0, -8])}),
    "pose_wave": anim(2.0, {"arm_r": hold([-150, 0, 20]), "arm_l": hold([0, 0, -5]), "head": hold([0, 0, 8])}),
    "pose_march": anim(2.0, {"arm_r": hold([-40, 0, 5]), "arm_l": hold([40, 0, -5]), "leg_r": hold([30, 0, 2]), "leg_l": hold([-30, 0, -2])}),
    "hit": anim(0.4, {"body": rot([(0, [0, 0, 0]), (.1, [0, 0, 7]), (.25, [0, 0, -5]), (.4, [0, 0, 0])])}, False)}, m)
print("ok")

# ---------------------------------------------------------------------------------------------------------------------------
# Paintings: pixel art at 16 pixels per block, in a wooden frame; one model per size (a flat panel 1 pixel thick)
# ---------------------------------------------------------------------------------------------------------------------------
from PIL import ImageDraw
import json
FRAME = (92, 64, 38); FRAME2 = (122, 88, 52)
def sky(im, top, bot, h=None):
    w, hh = im.size
    for y in range(hh):
        t = y / max(1, (h or hh) - 1)
        c = mix(top, bot, min(1, t))
        for x in range(w): im.putpixel((x, y), c + (255,))
def px(im, pts, c):
    for x, y in pts:
        if 0 <= x < im.size[0] and 0 <= y < im.size[1]: im.putpixel((x, y), tuple(c) + (255,))
def disc(im, cx, cy, rad, c):
    for y in range(im.size[1]):
        for x in range(im.size[0]):
            if (x - cx) ** 2 + (y - cy) ** 2 <= rad * rad: im.putpixel((x, y), tuple(c) + (255,))
def stars(im, n, seed, ymax):
    rr = random.Random(seed)
    for _ in range(n): px(im, [(rr.randrange(im.size[0]), rr.randrange(ymax))], (240, 240, 210))
def ridge(im, base, amp, col, seed, period=7.0):
    rr = random.Random(seed); ph = [rr.uniform(0, 6) for _ in range(3)]
    w, h = im.size
    for x in range(w):
        top = int(base + amp * (math.sin(x / period + ph[0]) * .6 + math.sin(x / (period * .43) + ph[1]) * .4))
        for y in range(max(0, top), h): im.putpixel((x, y), mul(col, 1 + ((x * 7 + y * 3) % 5 - 2) * .02) + (255,))

def art_moon(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (10, 14, 42), (44, 40, 90)); stars(im, 10, 1, h - 5)
    disc(im, 9, 6, 4, (236, 232, 200)); disc(im, 11, 5, 4, (30, 34, 76)); ridge(im, h - 4, 1.5, (14, 18, 30), 2); return im
def art_pine(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (232, 128, 84), (250, 206, 120))
    for i, y in enumerate(range(3, 13)): px(im, [(x, y) for x in range(8 - (i // 2) - 1 + 1, 8 + (i // 2) + 1)], (20, 44, 30))
    px(im, [(8, y) for y in range(12, 16)], (40, 28, 18)); px(im, [(7, y) for y in range(12, 16)], (40, 28, 18)); return im
def art_lantern(w, h):
    im = Image.new("RGBA", (w, h), (18, 16, 24, 255)); disc(im, 8, 8, 6, (96, 64, 18)); disc(im, 8, 8, 4, (240, 176, 50)); disc(im, 8, 8, 2, (255, 240, 180))
    px(im, [(x, 2) for x in range(6, 11)], (60, 60, 66)); px(im, [(x, 14) for x in range(6, 11)], (60, 60, 66)); return im
def art_sunset(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (86, 50, 120), (252, 150, 80), h - 5); disc(im, 16, h - 5, 6, (255, 226, 130))
    for y in range(h - 5, h):
        for x in range(w): im.putpixel((x, y), mix((40, 70, 120), (230, 150, 90), 1 - (y - (h - 5)) / 5 * .5 if abs(x - 16) < 6 else .0) + (255,))
    return im
def art_mountains(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (120, 170, 230), (210, 230, 250)); disc(im, 25, 4, 2, (255, 250, 220))
    ridge(im, 8, 4, (110, 120, 140), 3, 5.0); ridge(im, 11, 3, (70, 84, 96), 4, 3.5); ridge(im, 13, 1.2, (34, 60, 40), 5, 2.4)
    for x, y in ((9, 5), (10, 6), (8, 6), (22, 5), (21, 6), (23, 6)): px(im, [(x, y)], (240, 244, 250))
    return im
def art_dunes(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (250, 214, 150), (255, 240, 200)); disc(im, 6, 5, 3, (255, 150, 60))
    ridge(im, 9, 2.4, (214, 170, 100), 7, 6); ridge(im, 12, 2, (190, 140, 80), 8, 4.5); px(im, [(24, 8), (24, 7), (25, 7), (23, 7)], (40, 110, 50)); return im
def art_tower(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (24, 20, 60), (96, 60, 110)); stars(im, 8, 2, 12); disc(im, 4, 5, 2, (236, 230, 205))
    px(im, [(x, y) for x in range(6, 11) for y in range(10, 32)], (50, 44, 62)); px(im, [(x, y) for x in range(5, 12) for y in range(7, 10)], (60, 52, 74))
    px(im, [(5, 6), (7, 6), (9, 6), (11, 6)], (60, 52, 74)); px(im, [(8, 15), (8, 16), (8, 22), (8, 23)], (250, 200, 80))
    ridge(im, 28, 1.5, (18, 22, 30), 3); return im
def art_waterfall(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (108, 160, 90), (70, 110, 70))
    for y in range(h):
        for x in range(w): im.putpixel((x, y), mul((88, 84, 92), 1 + ((x * 5 + y * 3) % 7 - 3) * .03) + (255,))
    for y in range(4, h - 3):
        for x in range(5, 11): im.putpixel((x, y), mix((120, 190, 240), (230, 246, 255), ((x + y) % 4) / 3) + (255,))
    for y in range(h - 5, h): px(im, [(x, y) for x in range(2, 14)], (60, 130, 190))
    return im
def art_rift(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (40, 14, 82), (170, 70, 170)); stars(im, 18, 5, h - 8)
    for cx, cy, rr in ((9, 20, 5), (23, 12, 4), (16, 25, 3)):
        for dy in range(rr):
            for dx in range(-rr + dy // 2, rr - dy // 2):
                px(im, [(cx + dx, cy + dy)], mix((70, 70, 90), (46, 40, 60), dy / rr))
        px(im, [(cx + dx, cy - 1) for dx in range(-rr + 1, rr - 1)], (120, 200, 160))
    disc(im, 22, 6, 2, (250, 200, 255)); return im
def art_village(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (130, 190, 240), (210, 236, 250)); disc(im, 26, 5, 3, (255, 244, 180))
    for y in range(22, h): px(im, [(x, y) for x in range(w)], mul((84, 150, 60), 1 + (y % 3 - 1) * .05))
    for hx, hw, hh, col in ((3, 9, 8, (160, 100, 70)), (15, 8, 11, (190, 190, 196)), (24, 6, 7, (150, 90, 60))):
        px(im, [(x, y) for x in range(hx, hx + hw) for y in range(22 - hh, 22)], col)
        for i in range(hw // 2 + 1): px(im, [(x, 22 - hh - 1 - i) for x in range(hx + i - 1, hx + hw - i + 1)], (110, 52, 40))
        px(im, [(hx + hw // 2, 20), (hx + hw // 2, 19)], (60, 40, 24))
    return im
def art_arch(w, h):
    im = Image.new("RGBA", (w, h)); sky(im, (30, 12, 46), (80, 26, 90)); stars(im, 10, 9, 20)
    for y in range(6, 30):
        for x in list(range(6, 10)) + list(range(22, 26)): im.putpixel((x, y), mul((60, 54, 66), 1 + ((x + y) % 3 - 1) * .08) + (255,))
    for x in range(6, 26): px(im, [(x, 6), (x, 7), (x, 8)], (72, 66, 80))
    for y in range(9, 30):
        for x in range(10, 22):
            t = (math.sin(x * .8 + y * .5) + 1) / 2; im.putpixel((x, y), mix((120, 40, 200), (230, 120, 255), t) + (255,))
    px(im, [(x, 30) for x in range(4, 28)], (50, 46, 56)); return im

PAINTINGS = [  # name, size in blocks (w, h), function
    ("moon", (1, 1), art_moon), ("pine", (1, 1), art_pine), ("lantern", (1, 1), art_lantern),
    ("sunset", (2, 1), art_sunset), ("mountains", (2, 1), art_mountains), ("dunes", (2, 1), art_dunes),
    ("tower", (1, 2), art_tower), ("waterfall", (1, 2), art_waterfall),
    ("rift", (2, 2), art_rift), ("village", (2, 2), art_village), ("archway", (2, 2), art_arch)]

def painting_texture(name, bw, bh, fn):
    w, h = bw * 16, bh * 16
    art = fn(w, h).convert("RGBA")
    d = ImageDraw.Draw(art)
    d.rectangle([0, 0, w - 1, h - 1], outline=FRAME + (255,))                                   # the frame
    d.rectangle([1, 1, w - 2, h - 2], outline=FRAME2 + (255,))
    tw, th = 2 * w + 2, h + 1                                                                    # box layout with depth 1
    im = Image.new("RGBA", (tw, th), FRAME + (255,))
    im.paste(art, (1, 1))                                                                        # north (front)
    for y in range(h):
        for x in range(w): im.putpixel((w + 2 + x, 1 + y), mul(FRAME, .8) + (255,))              # south (back)
    im.save(f"{MOD}/textures/painting_{name}.png")
    return tw, th

for name, (bw, bh), fn in PAINTINGS: painting_texture(name, bw, bh, fn)
# item picture: a tiny framed landscape
im = canvas()
for y in range(2, 14):
    for x in range(2, 14): put = im.putpixel((x, y), (92, 64, 38, 255))
sk = Image.new("RGBA", (10, 10)); sky(sk, (110, 170, 230), (240, 220, 170)); ridge(sk, 6, 2, (60, 110, 60), 3, 3)
im.paste(sk, (3, 3)); save(im, "furn_painting")

# one flat panel model per size: a box w x h x 1, front = north
for bw, bh in ((1, 1), (2, 1), (1, 2), (2, 2)):
    w, h = bw * 16, bh * 16
    geo = {"format_version": "1.12.0", "minecraft:geometry": [{"description": {"identifier": f"geometry.painting_{bw}x{bh}",
           "texture_width": 2 * w + 2, "texture_height": h + 1, "visible_bounds_width": 4, "visible_bounds_height": 3, "visible_bounds_offset": [0, 1, 0]},
           "bones": [{"name": "root", "pivot": [0, 0, 0], "cubes": [{"origin": [-w / 2, 0, -0.5], "size": [w, h, 1], "uv": [0, 0]}]}]}]}
    json.dump(geo, open(f"{MOD}/models/painting_{bw}x{bh}.geo.json", "w"), indent=1)
print("paintings ok")
