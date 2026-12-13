#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Draws the smeltery's pictures (seared bricks, glass, tank, drain, controller, faucet, casting table, basin, casts, new ingots, metal blocks, tin ore,
molten liquids). Run from the forgecraft folder.  Re-save core pictures with a bad colour profile first:  convert x.png -strip PNG32:/tmp/ftex2/x.png"""
import os, random, colorsys
from PIL import Image, ImageDraw
OUT = "textures"; os.makedirs(OUT, exist_ok=True)
SRC = "/tmp/ftex2/"
def save(im, name): im.save(os.path.join(OUT, name))
def noise(im, amt, seed):
    r = random.Random(seed); px = im.load()
    for x in range(im.width):
        for y in range(im.height):
            p = px[x, y]
            if p[3] == 0: continue
            d = r.randint(-amt, amt); px[x, y] = (max(0, min(255, p[0] + d)), max(0, min(255, p[1] + d)), max(0, min(255, p[2] + d)), p[3])
    return im
def bricks(base=(66, 60, 62), mortar=(38, 34, 36), seed=1):
    im = Image.new("RGBA", (16, 16), base + (255,)); d = ImageDraw.Draw(im)
    for y in (0, 5, 10, 15): d.line([(0, y), (15, y)], fill=mortar + (255,))
    for i, y0 in enumerate((0, 5, 10)):
        off = 0 if i % 2 == 0 else 4
        for x in (off, off + 8): d.line([(x % 16, y0), (x % 16, y0 + 5)], fill=mortar + (255,))
    return noise(im, 7, seed)
save(bricks(), "seared_bricks.png")
# the item: one brick
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.rectangle([3, 5, 12, 10], fill=(74, 66, 68, 255), outline=(30, 26, 28, 255)); d.line([(4, 6), (11, 6)], fill=(110, 100, 102, 255))
save(noise(im, 5, 2), "seared_brick.png")
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.ellipse([3, 5, 12, 11], fill=(120, 112, 100, 255), outline=(70, 64, 56, 255)); save(noise(im, 8, 3), "grout.png")
# glass: seared frame, clear middle
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.rectangle([0, 0, 15, 15], outline=(60, 54, 56, 255)); d.rectangle([1, 1, 14, 14], outline=(84, 78, 80, 255)); d.rectangle([2, 2, 13, 13], fill=(190, 200, 205, 70))
d.line([(4, 4), (7, 4)], fill=(255, 255, 255, 140)); d.line([(4, 5), (4, 7)], fill=(255, 255, 255, 140))
save(im, "seared_glass.png")
# the tank's box: frame with an empty middle (the liquid shows through)
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.rectangle([0, 0, 15, 15], fill=(66, 60, 62, 255)); d.rectangle([2, 2, 13, 13], fill=(0, 0, 0, 0)); d.rectangle([1, 1, 14, 14], outline=(40, 36, 38, 255))
save(noise(im, 5, 4), "seared_tank.png")
# drain: bricks with a dark slot and a grate
im = bricks(seed=5); d = ImageDraw.Draw(im)
d.rectangle([4, 4, 11, 11], fill=(24, 22, 24, 255), outline=(20, 18, 20, 255))
for x in (6, 9): d.line([(x, 5), (x, 10)], fill=(120, 80, 40, 255))
save(im, "seared_drain.png")
# controller fronts: a fire opening, dark and lit
for lit in (False, True):
    im = bricks(seed=6); d = ImageDraw.Draw(im)
    d.rectangle([3, 4, 12, 13], fill=(18, 16, 18, 255), outline=(30, 26, 28, 255))
    if lit:
        d.rectangle([4, 7, 11, 12], fill=(255, 120, 20, 255)); d.rectangle([6, 5, 9, 9], fill=(255, 210, 60, 255)); d.rectangle([7, 7, 8, 8], fill=(255, 250, 200, 255))
    save(im, "smeltery_controller_front_on.png" if lit else "smeltery_controller_front.png")
# faucet (item picture and the model's texture): a little spout
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.rectangle([5, 3, 10, 8], fill=(74, 66, 68, 255), outline=(30, 26, 28, 255)); d.rectangle([6, 8, 9, 13], fill=(66, 60, 62, 255), outline=(30, 26, 28, 255))
save(noise(im, 5, 7), "seared_faucet.png")
# casting table: top with a shallow dish, sides
im = Image.new("RGBA", (16, 16), (60, 54, 56, 255)); d = ImageDraw.Draw(im); d.rectangle([2, 2, 13, 13], fill=(34, 30, 32, 255), outline=(84, 78, 80, 255))
save(noise(im, 5, 8), "casting_table_top.png"); save(bricks(seed=9), "casting_table_side.png")
# the cast: an ingot-shaped dent in a gold plate
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
d.rectangle([2, 4, 13, 11], fill=(210, 170, 50, 255), outline=(120, 90, 20, 255)); d.rectangle([4, 6, 11, 9], fill=(120, 90, 20, 255)); d.line([(3, 5), (12, 5)], fill=(250, 225, 120, 255))
save(noise(im, 4, 10), "cast_ingot.png")
# molten liquids: a flat colour with a light shimmer, one per liquid
LIQ = {"iron": (205, 205, 215), "gold": (250, 214, 55), "copper": (200, 110, 60), "tin": (190, 200, 210), "bronze": (190, 140, 60), "steel": (120, 130, 150),
       "riftsteel": (150, 100, 255), "obsidian": (60, 30, 100), "rift": (190, 120, 255)}
for name, c in LIQ.items():
    im = Image.new("RGBA", (16, 16), c + (255,)); r = random.Random(name)
    px = im.load()
    for x in range(16):
        for y in range(16):
            k = 0.88 + 0.12 * r.random() + (0.1 if (x + y) % 7 == 0 else 0)
            px[x, y] = tuple(min(255, int(v * k)) for v in c) + (255,)
    save(im, f"molten_{name}.png")
# recoloured ingots and metal blocks
def recolor(src, lo, hi, out):
    im = Image.open(SRC + src).convert("RGBA"); px = im.load()
    L = [0.299 * px[x, y][0] + 0.587 * px[x, y][1] + 0.114 * px[x, y][2] for x in range(im.width) for y in range(im.height) if px[x, y][3] > 0]
    a, b = min(L), max(L)
    for x in range(im.width):
        for y in range(im.height):
            p = px[x, y]
            if p[3] == 0: continue
            t = ((0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2]) - a) / max(1, b - a)
            px[x, y] = tuple(int(lo[i] + (hi[i] - lo[i]) * t) for i in range(3)) + (p[3],)
    save(im, out)
METAL = {"tin": ((110, 120, 130), (225, 232, 240)), "bronze": ((120, 80, 30), (225, 175, 90)), "steel": ((70, 78, 95), (170, 180, 200)),
         "riftsteel": ((80, 40, 170), (200, 160, 255)), "copper": ((120, 60, 30), (235, 150, 95))}
for n, (lo, hi) in METAL.items():
    if n != "copper": recolor("iron_ingot.png", lo, hi, f"{n}_ingot.png")
    recolor("iron_block.png", lo, hi, f"{n}_block.png")
# tin ore: copper ore with the orange turned silver
im = Image.open(SRC + "copper_ore.png").convert("RGBA"); px = im.load()
for x in range(16):
    for y in range(16):
        r, g, b, a = px[x, y]
        h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        if s > 0.35 and 0.02 < h < 0.12: rr, gg, bb = colorsys.hsv_to_rgb(0.58, 0.12, min(1, v * 1.25)); px[x, y] = (int(rr * 255), int(gg * 255), int(bb * 255), a)
save(im, "tin_ore.png")
print("done")
