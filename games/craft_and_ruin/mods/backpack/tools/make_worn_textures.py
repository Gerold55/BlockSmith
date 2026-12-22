# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Paints the pictures of the backpack as WORN on the back (64x32, Minecraft box layout) into ../textures. Needs Pillow.
import os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")

def box(draw, u, v, w, h, d, base, dark, light):
    """Paint the six sides of a cube of size (w,h,d) whose uv origin is (u,v)."""
    regions = {
        "top": (u + d, v, w, d), "bottom": (u + d + w, v, w, d),
        "left": (u, v + d, d, h), "front": (u + d, v + d, w, h),
        "right": (u + d + w, v + d, d, h), "back": (u + 2 * d + w, v + d, w, h),
    }
    for name, (x, y, ww, hh) in regions.items():
        col = light if name == "top" else dark if name in ("bottom", "left") else base
        draw.rectangle([x, y, x + ww - 1, y + hh - 1], fill=col + (255,))
        draw.rectangle([x, y, x + ww - 1, y + hh - 1], outline=tuple(max(0, c - 40) for c in col) + (255,))
    # a stitched seam down the back
    x, y, ww, hh = regions["back"]
    for yy in range(y + 1, y + hh - 1, 2):
        draw.point((x + ww // 2, yy), fill=tuple(min(255, c + 50) for c in light) + (255,))

def make(name, base, dark, light, strap):
    im = Image.new("RGBA", (64, 32), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    box(d, 0, 0, 8, 10, 4, base, dark, light)        # the sack      (uv 0,0     region 24 x 14)
    box(d, 24, 0, 6, 4, 2, dark, tuple(c // 2 for c in dark), base)      # the pocket   (uv 24,0)
    box(d, 40, 0, 8, 3, 3, strap, tuple(c // 2 for c in strap), light)  # the bedroll / flap (uv 40,0)
    box(d, 0, 16, 10, 13, 5, base, dark, light)      # the large sack (uv 0,16   region 30 x 18)
    im.save(os.path.join(OUT, name))

make("backpack_worn.png", (150, 100, 55), (105, 68, 36), (175, 125, 75), (190, 60, 50))
make("large_backpack_worn.png", (70, 90, 130), (46, 60, 92), (95, 120, 165), (200, 170, 60))
print("written")
