# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Draws the coloured HUD variants from the normal icons: poisoned (green-yellow) and withered (dark) hearts, a sickly hunger bar.
import os, colorsys
from PIL import Image
d = os.path.join(os.path.dirname(__file__), "..", "textures")
def recolor(src, dst, hue, sat_mul, val_mul):
    im = Image.open(os.path.join(d, src)).convert("RGBA")
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if a == 0: continue
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            if s > 0.25:                       # only the coloured fill; outlines and highlights keep their grey
                h = hue; s = min(1, s * sat_mul); v = min(1, v * val_mul)
                r, g, b = [int(c * 255) for c in colorsys.hsv_to_rgb(h, s, v)]
            px[x, y] = (r, g, b, a)
    im.save(os.path.join(d, dst))
for part in ("full", "half"):
    recolor("heart_%s.png" % part, "heart_poison_%s.png" % part, 0.17, 0.9, 0.95)
    recolor("heart_%s.png" % part, "heart_wither_%s.png" % part, 0.0, 0.0, 0.35)
    recolor("hunger_%s.png" % part, "hunger_sick_%s.png" % part, 0.25, 0.8, 0.8)
