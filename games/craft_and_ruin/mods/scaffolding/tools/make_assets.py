# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Makes the scaffolding pictures (bamboo-style poles). Run from the mod folder: python3 tools/make_assets.py (needs Pillow)."""
import os, random
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(HERE, "..", "textures"); os.makedirs(OUT, exist_ok=True)
r = random.Random(5)
def mul(c, f): return tuple(max(0, min(255, int(v * f))) for v in c)
BASE = (214, 190, 96)        # bamboo, a yellow-green straw colour
DARK = (150, 124, 52)
ROPE = (112, 80, 44)
def px(im, x, y, c, a=255): im.putpixel((x, y), tuple(c) + (a,))
# deck (the top plate, seen from above and below): a lattice of bamboo stalks lashed at the crossings, with holes, like Minecraft's scaffolding top
deck = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
for y in range(16):
    for x in range(16):
        row = y % 8 in (0, 1, 2)          # stalks running across (x), three pixels thick, every 8 pixels
        col = x % 8 in (0, 1, 2)          # stalks running down (y)
        if row or col:
            f = 1.0 + r.uniform(-.05, .05)
            if row and not col: f *= 1.04 if y % 8 == 1 else 0.9
            if col and not row: f *= 1.0 if x % 8 == 1 else 0.88
            px(deck, x, y, mul(BASE, f))
for cy in (0, 8):
    for cx in (0, 8):
        for dy in range(3):
            for dx in range(3):
                if (dx + dy) % 2 == 0 or dx == 1: px(deck, cx + dx, cy + dy, mul(ROPE, 1 + r.uniform(-.06, .06)))
deck.save(f"{OUT}/scaffold_deck.png")
# the legs and the plate's edge: upright bamboo with a node band and a rope lashing
pole = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        f = 1.0 + r.uniform(-.05, .05)
        if x % 4 == 0: f *= 0.86
        if x % 4 == 1: f *= 1.05
        c = mul(BASE, f)
        if y in (3, 11): c = mul(DARK, 1 + r.uniform(-.05, .05))          # nodes
        if y in (6, 7, 14, 15): c = mul(ROPE, 1 + r.uniform(-.08, .08))    # lashings
        px(pole, x, y, c)
pole.save(f"{OUT}/scaffold_pole.png")
# item picture: a small scaffold tower
ic = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
for x in range(1, 15):
    for y in (2, 3): px(ic, x, y, mul(BASE, 1.05 - (x % 2) * .08))
for x in (2, 3, 12, 13):
    for y in range(4, 15): px(ic, x, y, mul(BASE, 0.95 + (x % 2) * .1))
for x in (2, 3, 12, 13):
    for y in (7, 8, 13, 14): px(ic, x, y, mul(ROPE, 1))
for x in range(1, 15):
    px(ic, x, 4, mul(DARK, 1))
ic.save(f"{OUT}/scaffold_item.png")
