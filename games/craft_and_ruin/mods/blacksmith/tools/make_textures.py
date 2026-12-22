#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Draws the blacksmith mod's pictures (16x16): tools in five materials, ingots, diamond, furnace, anvil.
Run from the mod folder:  python3 tools/make_textures.py   (needs Pillow). Colours are in MATERIALS: change them and run again."""
from PIL import Image
import os, random
OUT = os.path.join(os.path.dirname(__file__), "..", "textures")
CORE = "/tmp/bs/games/craft_and_ruin/mods/core_blocks/textures"
MATERIALS = {   # name: (light, mid, dark)
    "wooden":  ((190, 150, 90), (150, 111, 65), (101, 72, 40)),
    "stone":   ((170, 170, 170), (130, 130, 130), (90, 90, 90)),
    "iron":    ((240, 240, 245), (205, 205, 215), (140, 140, 155)),
    "golden":  ((255, 245, 140), (250, 214, 55), (190, 140, 20)),
    "diamond": ((190, 255, 250), (80, 225, 215), (30, 140, 150)),
}
HANDLE = ((160, 115, 60), (120, 80, 40))
OUTLINE = (30, 24, 20)

def canvas(): return Image.new("RGBA", (16, 16), (0, 0, 0, 0))
def put(im, x, y, c):
    if 0 <= x < 16 and 0 <= y < 16: im.putpixel((x, y), c + (255,))
def handle(im, x0=2, y0=13, x1=10, y1=5):
    n = max(abs(x1 - x0), abs(y1 - y0))
    for i in range(n + 1):
        x = x0 + (x1 - x0) * i // n; y = y0 + (y1 - y0) * i // n
        put(im, x, y, HANDLE[0]); put(im, x + 1, y, HANDLE[1])
def shade(m, i): return m[min(2, i)]
def paint(im, cells, m):
    for (x, y, s) in cells: put(im, x, y, shade(m, s))
def outline(im):
    src = im.copy()
    for y in range(16):
        for x in range(16):
            if src.getpixel((x, y))[3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < 16 and 0 <= ny < 16 and src.getpixel((nx, ny))[3] > 0:
                        im.putpixel((x, y), OUTLINE + (255,)); break

def pickaxe(m):
    im = canvas(); handle(im, 2, 14, 11, 5)
    cells = [(x, 3, 0) for x in range(5, 12)] + [(4, 4, 1), (3, 5, 2), (12, 4, 1), (13, 5, 2), (5, 4, 1), (11, 4, 1), (6, 2, 0), (7, 2, 0), (8, 2, 0), (9, 2, 0), (10, 2, 0)]
    paint(im, cells, m); return im
def axe(m):
    im = canvas(); handle(im, 2, 14, 10, 6)
    cells = [(8, 2, 0), (9, 2, 0), (10, 2, 0), (8, 3, 0), (9, 3, 1), (10, 3, 1), (11, 3, 1), (9, 4, 1), (10, 4, 1), (11, 4, 2), (12, 4, 2), (10, 5, 1), (11, 5, 2), (7, 3, 1), (7, 4, 2), (8, 4, 2)]
    paint(im, cells, m); return im
def shovel(m):
    im = canvas(); handle(im, 2, 14, 10, 6)
    cells = [(11, 2, 0), (12, 2, 0), (10, 3, 0), (11, 3, 0), (12, 3, 1), (13, 3, 1), (10, 4, 1), (11, 4, 1), (12, 4, 1), (13, 4, 2), (11, 5, 1), (12, 5, 2), (11, 1, 0), (12, 1, 1)]
    paint(im, cells, m); return im
def hoe(m):
    im = canvas(); handle(im, 2, 14, 10, 6)
    cells = [(7, 2, 0), (8, 2, 0), (9, 2, 0), (10, 2, 1), (11, 2, 1), (11, 3, 1), (7, 3, 1), (7, 4, 2), (10, 6, 1)]
    paint(im, cells, m); return im
def sword(m):
    im = canvas()
    for i in range(10):
        put(im, 5 + i, 10 - i, shade(m, 0)); put(im, 6 + i, 10 - i, shade(m, 1)); put(im, 5 + i, 11 - i, shade(m, 2))
    put(im, 14, 1, shade(m, 0)); put(im, 15, 1, shade(m, 1)); put(im, 15, 0, shade(m, 0))
    for (x, y) in ((3, 9), (4, 10), (4, 8), (5, 11), (2, 8), (3, 11)): put(im, x, y, HANDLE[1])
    put(im, 5, 9, HANDLE[0]); put(im, 6, 10, HANDLE[0])
    for (x, y) in ((2, 13), (3, 12), (1, 14)): put(im, x, y, HANDLE[0])
    put(im, 3, 13, HANDLE[1]); put(im, 2, 14, HANDLE[1]); return im

for tier, m in MATERIALS.items():
    for kind, fn in (("pickaxe", pickaxe), ("axe", axe), ("shovel", shovel), ("sword", sword), ("hoe", hoe)):
        im = fn(m); outline(im); im.save(os.path.join(OUT, f"{tier}_{kind}.png"))

def ingot(c):
    im = canvas()
    rows = [(3, 12), (2, 13), (2, 13), (3, 12)]
    for k, (a, b) in enumerate(rows):
        for x in range(a, b + 1):
            put(im, x, 6 + k, c[0] if k == 0 else (c[1] if k < 3 else c[2]))
    put(im, 4, 6, (255, 255, 255)); outline(im); return im
ingot(MATERIALS["iron"]).save(os.path.join(OUT, "iron_ingot.png"))
ingot(((240, 170, 120), (200, 110, 60), (140, 70, 35))).save(os.path.join(OUT, "copper_ingot.png"))
d = canvas()
for (x, y, s) in [(7, 2, 0), (8, 2, 0), (5, 3, 0), (6, 3, 0), (7, 3, 0), (8, 3, 1), (9, 3, 1), (10, 3, 1), (4, 4, 0), (5, 4, 1), (6, 4, 1), (7, 4, 1), (8, 4, 1), (9, 4, 1), (10, 4, 2), (11, 4, 2),
                  (5, 5, 1), (6, 5, 1), (7, 5, 1), (8, 5, 1), (9, 5, 2), (10, 5, 2), (6, 6, 1), (7, 6, 1), (8, 6, 2), (9, 6, 2), (7, 7, 2), (8, 7, 2)]:
    put(d, x, y + 3, MATERIALS["diamond"][s])
put(d, 6, 6, (255, 255, 255)); outline(d); d.save(os.path.join(OUT, "diamond.png"))

# furnace: cobble sides with a dark mouth, lit = glowing mouth
cobble = Image.open(os.path.join(CORE, "cw_cobblestone.png")).convert("RGBA").resize((16, 16))
def furnace_side(lit):
    im = cobble.copy()
    for y in range(8, 14):
        for x in range(4, 12):
            edge = x in (4, 11) or y in (8, 13)
            c = (35, 32, 32) if edge else ((255, 150, 40) if lit and y > 10 else ((255, 220, 90) if lit and y == 10 else (18, 16, 16)))
            if lit and not edge and y > 11: c = (255, 120, 30)
            im.putpixel((x, y), c + (255,))
    for x in range(3, 13): im.putpixel((x, 4), (60, 58, 58, 255))
    return im
furnace_side(False).save(os.path.join(OUT, "blacksmith_furnace_side.png"))
furnace_side(True).save(os.path.join(OUT, "blacksmith_furnace_side_on.png"))
top = cobble.copy()
for y in range(16):
    for x in range(16):
        r, g, b, a = top.getpixel((x, y)); top.putpixel((x, y), (int(r * .8), int(g * .8), int(b * .8), 255))
for y in range(5, 11):
    for x in range(5, 11): top.putpixel((x, y), (40, 38, 38, 255))
top.save(os.path.join(OUT, "blacksmith_furnace_top.png"))

# anvil: dark iron with a bright working face
random.seed(5)
def anvil_tex(base, top_c):
    im = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16):
            v = random.randint(-8, 8); im.putpixel((x, y), (base[0] + v, base[1] + v, base[2] + v + 2, 255))
    return im
anvil_tex((68, 68, 74), None).save(os.path.join(OUT, "blacksmith_anvil_side.png"))
t = anvil_tex((98, 98, 108), None)
for x in range(2, 14): t.putpixel((x, 7), (150, 150, 165, 255))
t.save(os.path.join(OUT, "blacksmith_anvil_top.png"))
print("done")
