# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Draws the two 16x16 backpack pictures into ../textures. Run: python3 make_textures.py   (needs Pillow)
import os
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")

def pack(body, dark, light, strap, buckle, tall):
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    px = im.load()
    top = 1 if tall else 2
    # the sack: rounded rectangle
    for y in range(top, 15):
        for x in range(3, 13):
            if (y in (top, 14)) and x in (3, 12):
                continue
            px[x, y] = body
    for y in range(top, 15):               # shading: left light, right dark, bottom dark
        px[3 if y not in (top, 14) else 4, y] = light
        px[12 if y not in (top, 14) else 11, y] = dark
    for x in range(4, 12):
        px[x, 14] = dark
    # top flap
    for x in range(4, 12):
        px[x, top + 1] = light
        px[x, top + 4] = dark
    for y in range(top + 2, top + 4):
        for x in range(4, 12):
            px[x, y] = body
    # buckle and strap
    px[7, top + 4] = buckle; px[8, top + 4] = buckle
    px[7, top + 5] = strap;  px[8, top + 5] = strap
    # side pockets
    for y in range(9, 13):
        for x in (2, 13):
            px[x, y] = dark if x == 13 else light
    for x in range(5, 11):                 # front pocket seam
        px[x, 9] = dark
    for y in range(10, 13):
        for x in range(5, 11):
            px[x, y] = light if (x + y) % 7 else body
    # carry loop
    for x in (6, 7, 8, 9):
        px[x, top - 1] = strap if top > 0 else strap
    return im

pack((150, 94, 52, 255), (96, 58, 30, 255), (186, 124, 72, 255), (70, 44, 24, 255), (220, 190, 80, 255), False).save(os.path.join(OUT, "backpack.png"))
pack((92, 64, 110, 255), (56, 38, 70, 255), (128, 96, 150, 255), (40, 28, 52, 255), (200, 205, 215, 255), True).save(os.path.join(OUT, "large_backpack.png"))
print("wrote backpack.png, large_backpack.png")
