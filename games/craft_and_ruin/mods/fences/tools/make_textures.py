#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Draws the Iron Bars textures and the inventory pictures of fences, gates, walls and bars (run from this folder)."""
# NOTE: some core_blocks textures have a bad colour-profile chunk Pillow refuses: re-save them first, e.g. `convert x.png /tmp/ftex/x.png`.
from PIL import Image, ImageDraw
import os
os.makedirs("textures", exist_ok=True)

# --- iron bars: a 16x16 sheet. The post/end caps use columns 7-8; the long sides of an arm (z 0..7) use columns 0..7,
#     so bars at 1 and 4 plus the middle pair read as a row of bars, with a rail top and bottom ---
bars = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
d = ImageDraw.Draw(bars)
dark, mid, light = (70, 72, 80, 255), (128, 132, 142, 255), (190, 194, 204, 255)
for col in (1, 4, 7, 8, 11, 14):
    d.line([(col, 0), (col, 15)], fill=mid)
for col in (4, 8, 11):          # a lit edge on each bar
    d.line([(col, 0), (col, 15)], fill=light)
for col in (1, 7, 14):          # a shaded edge
    d.line([(col, 0), (col, 15)], fill=dark)
for y in (0, 15):               # the cap rails
    d.line([(0, y), (15, y)], fill=mid)
for y in (7,):
    d.line([(0, y), (15, y)], fill=dark)
bars.save("textures/iron_bars.png")

def icon(name, draw):
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); draw(ImageDraw.Draw(im), im); im.save("textures/" + name)

def tex(path):
    for root in ("/tmp/ftex", "../core_blocks/textures", "../blacksmith/textures", "textures"):
        p = os.path.join(root, path)
        if os.path.exists(p): return Image.open(p).convert("RGBA")
    raise SystemExit("missing " + path)

def fence_icon(planks, gate=False):
    def f(d, im):
        t = tex(planks)
        def blit(x0, y0, x1, y1):
            im.paste(t.crop((x0, y0, x1, y1)), (x0, y0))
        if gate:
            for x0, x1 in ((0, 3), (13, 16)): blit(x0, 3, x1, 15)
            blit(3, 5, 13, 8); blit(3, 10, 13, 13); blit(6, 3, 10, 12)
        else:
            blit(0, 4, 16, 7); blit(0, 10, 16, 13)
            for x0 in (1, 11): blit(x0, 1, x0 + 4, 15)
    return f

for wood, planks in {"oak": "planks_oak.png", "birch": "planks_birch.png", "spruce": "cw_spruce_planks.png", "jungle": "planks_jungle.png", "dark_oak": "planks_dark_oak.png", "mangrove": "planks_mangrove.png", "cherry": "planks_cherry.png", "balsa": "planks_balsa.png"}.items():
    icon(f"fence_{wood}.png", fence_icon(planks))
    icon(f"fencegate_{wood}.png", fence_icon(planks, True))

def wall_icon(src):
    def f(d, im):
        t = tex(src)
        for x0 in (0, 10): im.paste(t.crop((x0, 1, x0 + 6, 16)), (x0, 1))
        im.paste(t.crop((5, 4, 11, 14)), (5, 4))
        d.rectangle([5, 4, 10, 4], fill=(0, 0, 0, 40))
    return f
icon("wall_cobble.png", wall_icon("cw_cobblestone.png"))
icon("wall_stonebricks.png", wall_icon("stone_brick.png"))
icon("iron_bars_item.png", lambda d, im: im.paste(bars, (0, 0)))
