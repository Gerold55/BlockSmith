#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Draws forgecraft's pictures (16x16): a pickaxe, axe, shovel and sword for every head material. The shapes are the blacksmith mod's
(its drawing code is loaded from tools/make_textures.py there); here only the colours change: the head takes the material's colour in
three shades, the handle stays wood. Run from this folder:  python3 tools/make_textures.py   (needs Pillow)."""
import os, re
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "textures")
SRC = os.path.join(HERE, "..", "..", "blacksmith", "tools", "make_textures.py")
text = open(SRC).read()
text = text.split("for tier, m in MATERIALS.items():")[0]      # the helpers and shapes, not the part that saves
ns = {"__file__": SRC}
exec(compile(text, SRC, "exec"), ns)
MATERIALS = {   # head material: base colour (r, g, b)
    "wood": (150, 111, 65), "stone": (130, 130, 130), "bone": (232, 226, 205), "copper": (200, 110, 60), "iron": (205, 205, 215),
    "bronze": (190, 140, 60), "gold": (250, 214, 55), "steel": (120, 130, 150), "diamond": (80, 225, 215), "riftsteel": (150, 100, 255),
}
def shades(c):
    light = tuple(min(255, int(v * 1.2 + 25)) for v in c)
    dark = tuple(int(v * 0.6) for v in c)
    return (light, c, dark)
for mat, base in MATERIALS.items():
    m = shades(base)
    for kind in ("pickaxe", "axe", "shovel", "sword"):
        im = ns[kind](m); ns["outline"](im); im.save(os.path.join(OUT, f"forgecraft_{kind}_{mat}.png"))
print("done")
