#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Draws the tool part pictures: part_<kind>_<material>.png (6 shapes x 10 materials), cast_<kind>.png and the two station blocks.
Run from this folder:  python3 make_part_textures.py   (needs Pillow). Colours are the materials' own (see forgecraft_materials.lua)."""
from PIL import Image
import os
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")
MATS = {"wood": (150, 111, 65), "stone": (130, 130, 130), "bone": (232, 226, 205), "copper": (200, 110, 60), "iron": (205, 205, 215),
        "bronze": (190, 140, 60), "gold": (250, 214, 55), "steel": (120, 130, 150), "diamond": (80, 225, 215), "riftsteel": (150, 100, 255)}
SHAPES = {
 "pickaxe_head": ["................",
                  "....########....",
                  "..############..",
                  ".####......####.",
                  ".###........###.",
                  ".##....##....##.",
                  ".#.....##.....#.",
                  "................"],
 "axe_head":     ["................",
                  "....#####.......",
                  "..#########.....",
                  ".###########....",
                  ".############...",
                  "..###########...",
                  "....#########...",
                  "......#####.....",],
 "shovel_head":  ["................",
                  ".....#####......",
                  "....#######.....",
                  "...#########....",
                  "...#########....",
                  "...#########....",
                  "....#######.....",
                  ".....#####......"],
 "sword_blade":  ["................",
                  "..............##",
                  ".............###",
                  "............###.",
                  "...........###..",
                  "..........###...",
                  ".........###....",
                  "........###....."],
 "handle":       ["................",
                  "..............##",
                  ".............###",
                  "............###.",
                  "...........###..",
                  "..........###...",
                  ".........###....",
                  "........###....."],
 "binding":      ["................",
                  "................",
                  "......####......",
                  ".....######.....",
                  ".....##..##.....",
                  ".....######.....",
                  "......####......",
                  "................"],
}
# the shapes above are 8 rows: centre them in 16 rows (the sword blade and handle run diagonally over the whole square)
def full(rows):
    if len(rows) == 16: return rows
    pad = (16 - len(rows)) // 2
    return ["." * 16] * pad + rows + ["." * 16] * (16 - len(rows) - pad)
SHAPES["axe_head"] = ["................", "......#####.....", ".....#######....", "....#########...", "...###########..", "..#####....###..", ".######....###..", ".#####.....###..", ".######....###..", "..#####....###..", "...###########..", "....#########...", ".....#######....", "......#####.....", "................", "................"]
SHAPES["shovel_head"] = ["................", ".....######.....", "....########....", "...##########...", "...##########...", "...##########...", "...##########...", "...##########...", "....########....", "....########....", ".....######.....", ".....######.....", "......####......", ".......##.......", "................", "................"]
SHAPES["sword_blade"] = ["...............#", "..............##", ".............###", "............###.", "...........###..", "..........###...",
    ".#.......###....", ".##.....###.....", "..##...###......", "...##.###.......", "....#####.......", ".....###........", "....###.#.......", "...###..........", "..###...........", ".##............."]
SHAPES["handle"] = ["..............##.", ".............###.", "............###..", "...........###...", "..........###....", ".........###.....", "........###......",
    ".......###.......", "......###........", ".....###.........", "....###..........", "...###...........", "..###............", ".###.............", ".##..............", "................"]
def shade(c, f): return tuple(max(0, min(255, int(v * f))) for v in c)
def draw(rows, color, outline=0.55, hi=1.25):
    rows = full(rows)
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    on = lambda x, y: 0 <= x < 16 and 0 <= y < 16 and rows[y][x] == "#"
    for y in range(16):
        for x in range(16):
            if not on(x, y): continue
            edge = not (on(x - 1, y) and on(x + 1, y) and on(x, y - 1) and on(x, y + 1))
            if edge and (not on(x + 1, y) or not on(x, y + 1)): c = shade(color, outline)
            elif not on(x - 1, y) or not on(x, y - 1): c = shade(color, hi)
            else: c = shade(color, 0.95 + 0.1 * ((x + y) % 2))
            img.putpixel((x, y), c + (255,))
    return img
os.makedirs(OUT, exist_ok=True)
for kind, rows in SHAPES.items():
    for mat, col in MATS.items():
        draw(rows, col).save(os.path.join(OUT, f"part_{kind}_{mat}.png"))
    draw(rows, (176, 150, 80), 0.5, 1.15).save(os.path.join(OUT, f"cast_{kind}.png"))        # a cast: the shape in dull gold
def block(name, icon_rows, base=(120, 86, 48)):
    img = Image.new("RGBA", (16, 16), base + (255,))
    for y in range(16):
        for x in range(16):
            if x in (0, 15) or y in (0, 15): img.putpixel((x, y), shade(base, 0.6) + (255,))
            elif (x + y * 3) % 7 == 0: img.putpixel((x, y), shade(base, 0.9) + (255,))
    ic = draw(icon_rows, (225, 225, 235)); img.alpha_composite(ic)
    img.save(os.path.join(OUT, name))
block("part_builder.png", SHAPES["handle"])
block("tool_station.png", SHAPES["pickaxe_head"], (86, 96, 120))
print("done")
