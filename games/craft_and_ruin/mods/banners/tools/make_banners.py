#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Draws every banner / cape picture and the models. Run:  python3 make_banners.py   (writes ../textures, ../models, ../designs.lua; needs Pillow)

Pictures (all 64x72):
  banner_<base>_plain.png              the cloth, pole and crossbar of a banner of that colour (and the cape's plain cloth)
  banner_layer_<pattern>_<colour>.png  one PATTERN LAYER: transparent, only the pattern is painted (on the front of the cloth, mirrored on
                                       its back, and on the cape's back). A banner is the plain cloth plus up to 6 layer entities lying on
                                       top of it, each with its own pattern and colour (like Minecraft's banner patterns).
  banner_item_<colour>.png             the 16x16 icon
Layout of a picture (each model reads its own part):
    banner cloth   box 20x40x1 at uv (0, 0)        front (1,1)  back (22,1)
    crossbar       box 20x2x3  at uv (0, 42)
    pole           box 2x40x2  at uv (44, 0)
    cape           box 10x16x1 at uv (0, 48)       the side that shows is its BACK face: (12, 49)
Models: banner_standing, banner_wall, the split pieces banner_wall_left/right (10 wide) and banner_wall_top/bottom (20x20 pennants),
banner_layer_<cut>_<n> (n = 1..6: the same box moved a little further out for every layer so the layers do not flicker), cape and cape_layer_<n>.
Keep COLOURS and PATTERNS in step with banners.lua (it reads them from designs.lua, which this file also writes)."""
import json, os, math
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
TEX = os.path.join(HERE, "..", "textures"); MOD = os.path.join(HERE, "..", "models")
os.makedirs(TEX, exist_ok=True); os.makedirs(MOD, exist_ok=True)
SIZE = (64, 72)
LAYERS = 6

COLOURS = [("white", (236, 238, 240)), ("orange", (235, 128, 28)), ("magenta", (199, 80, 189)), ("light_blue", (58, 178, 217)),
           ("yellow", (254, 217, 61)), ("lime", (128, 199, 31)), ("pink", (243, 140, 170)), ("gray", (71, 79, 82)),
           ("light_gray", (157, 157, 151)), ("cyan", (22, 156, 157)), ("purple", (137, 50, 184)), ("blue", (60, 68, 170)),
           ("brown", (130, 84, 50)), ("green", (94, 124, 22)), ("red", (176, 46, 38)), ("black", (28, 28, 33))]
PATTERNS = ["stripe_bottom", "stripe_top", "stripe_left", "stripe_right", "stripe_center", "stripe_middle", "cross", "saltire",
            "diagonal_left", "diagonal_right", "border", "chevron", "circle", "rhombus", "half_top", "half_bottom", "half_left",
            "half_right", "gradient", "bricks", "triangle_top", "triangle_bottom"]
SHAPES = ["straight", "swallow", "pointed", "tattered"]
TOPS = ["flat", "tabs"]
# emblems: one-colour pictures drawn from these bitmaps ('#' = painted), centred on the cloth; players stack them with the patterns
EMBLEMS = {
 "skull": (6, [
  "..#########..", ".###########.", "#############", "###..###..###", "###..###..###", "#############", ".####.#.####.", "..####.####..", "...#.#.#.#...", "...#######..."]),
 "crossbones": (6, [
  "##.........##", "###.......###", ".###.....###.", "..###...###..", "...#######...", "....#####....", "...#######...", "..###...###..", ".###.....###.", "###.......###", "##.........##"]),
 "anchor": (4, [
  ".....###.....", "....#...#....", ".....###.....", "...#######...", ".....###.....", ".....###.....", ".....###.....", ".....###.....", "#....###....#", "##...###...##", ".##..###..##.", "..#########..", "...#######...", "....#####...."]),
 "crown": (6, [
  "#.....#.....#", "##...###...##", "###.#####.###", "#############", "#############", "#############", ".###########.", "#############"]),
 "fleur": (5, [
  ".....###.....", "....#####....", "....#####....", "#...#####...#", "##..#####..##", "###.#####.###", "#############", ".###.###.###.", "..##.###.##..", ".....###.....", "...#######...", "...#######...", ".....###.....", "....#####...."]),
 "tower": (5, [
  "#.#.#.#.#.#.#", "#############", ".###########.", ".###########.", ".##.#####.##.", ".###########.", ".###########.", ".###########.", ".####...####.", ".####...####.", ".####...####.", "#############"]),
 "swords": (4, [
  "#...........#", "##.........##", ".##.......##.", "..##.....##..", "...##...##...", "....##.##....", ".....###.....", "....##.##....", "...##...##...", "..##.#.#.##..", ".###.....###.", "###.......###", "##.........##"]),
 "sun": (6, [
  "......#......", "..#...#...#..", "...#.....#...", "....#####....", "#..#######..#", ".#.#######.#.", "#..#######..#", "....#####....", "...#.....#...", "..#...#...#..", "......#......"]),
 "compass": (6, [
  "......#......", "......#......", ".....###.....", ".....###.....", "..#########..", ".###########.", "..#########..", ".....###.....", ".....###.....", "......#......", "......#......"]),
 "shield": (6, [
  "#############", "#############", "#############", "#############", "#############", ".###########.", ".###########.", "..#########..", "...#######...", "....#####....", ".....###.....", "......#......"]),
 "wave": (16, [
  "..##....##....##..", ".#..#..#..#..#..#.", "#....##....##....#", "..................", "..##....##....##..", ".#..#..#..#..#..#.", "#....##....##....#"]),
 "fish": (10, [
  "........###....", ".....#######..#", "...##########.#", ".#####.########", "...##########.#", ".....#######..#", "........###...."]),
 "star": (8, [
  "......#......", "......#......", ".....###.....", "#############", ".###########.", "..#########..", "...#######...", "..####.####..", "..###...###..", ".##.......##."]),
 "heart": (8, [
  ".###...###.", "#####.#####", "###########", "###########", ".#########.", "..#######..", "...#####...", "....###....", ".....#....."]),
 "tentacle": (4, [
  ".....####....", "....######...", "...##...###..", "...##....##..", "....#....##..", "..........##.", ".........###.", "........###..", ".......###...", "......###....", ".....###.....", ".....###.....", "....###......", "....###......", "...###.......", "..####.......", "..###........", "..##.........", "..#.........."]),
}
PATTERNS = PATTERNS + list(EMBLEMS)
WOOD = (110, 78, 44); WOOD_D = (80, 56, 30); WOOD_L = (140, 102, 60)

def shade(c, f): return tuple(max(0, min(255, int(v * f))) for v in c)

def mask(kind, x, y, w, h):
    """alpha 0..1 of pattern `kind` at pixel (x, y) of a w x h cloth. u, v run 0..1; s is the unit in pixels of the cloth's width."""
    u, v = (x + .5) / w, (y + .5) / h
    px, py = x + .5 - w / 2, y + .5                      # px: pixels right of the middle, py: pixels down from the top
    if kind in EMBLEMS:                                  # a bitmap, centred, drawn at the size of a 20-wide banner whatever w is
        top, rows = EMBLEMS[kind]
        k = w / 20.0
        gx, gy = int((x + .5) / k - (20 - len(rows[0])) / 2.0), int((y + .5) / k) - top - 5
        return 0 <= gy < len(rows) and 0 <= gx < len(rows[gy]) and rows[gy][gx] == "#"
    t = max(1.0, w * .2)                                 # a stroke
    if kind == "stripe_bottom":  return v > 1 - .2
    if kind == "stripe_top":     return v < .2
    if kind == "stripe_left":    return u < .25
    if kind == "stripe_right":   return u > .75
    if kind == "stripe_center":  return abs(px) < t * .6
    if kind == "stripe_middle":  return abs(v - .5) < .1
    if kind == "cross":          return abs(px) < t * .6 or abs(v - .4) < .09
    if kind == "saltire":        return abs(px - (py - h / 2) * w / h) < t * .55 or abs(px + (py - h / 2) * w / h) < t * .55
    if kind == "diagonal_left":  return u + v * .5 < .55            # a corner cut off, top left
    if kind == "diagonal_right": return (1 - u) + v * .5 < .55
    if kind == "border":         return min(x, y, w - 1 - x, h - 1 - y) < max(1, w * .12)
    if kind == "chevron":        return abs((py - h * .62) + abs(px) * 1.1) < t * .8
    if kind == "circle":         return (px * px + (py - h * .4) ** 2) < (w * .32) ** 2
    if kind == "rhombus":        return abs(px) + abs(py - h * .4) < w * .42
    if kind == "half_top":       return v < .5
    if kind == "half_bottom":    return v >= .5
    if kind == "half_left":      return u < .5
    if kind == "half_right":     return u >= .5
    if kind == "gradient":       return max(0.0, (v - .35) / .65) * 0.85
    if kind == "bricks":
        row = int(py // 4); col = (x + (2 if row % 2 else 0)) % 4
        return (py % 4 < 1) or col == 0
    if kind == "triangle_top":   return abs(px) < (1 - v) * w * .5 * .9 and v < .5
    if kind == "triangle_bottom":return abs(px) < v * w * .5 * .9 and v > .5
    return False

def layer_picture(kind, col):
    im = Image.new("RGBA", SIZE, (0, 0, 0, 0)); px = im.load()
    def paint(ox, oy, w, h, mirror=False, shade_k=1.0):
        for y in range(h):
            for x in range(w):
                a = mask(kind, x, y, w, h)
                if not a: continue
                c = shade(col, shade_k * (0.93 if (x % 3 == 2) else 1.0))
                X = ox + (w - 1 - x if mirror else x)
                px[X, oy + y] = c + (int(255 * a) if isinstance(a, float) else 255,)
    paint(1, 1, 20, 40, True)            # banner front (the engine puts a face's picture left-to-right the other way round, so it is drawn mirrored)
    paint(22, 1, 20, 40, False, .85)     # banner back
    paint(12, 49, 10, 16, True)          # cape back face
    return im

def cloth(d, ox, oy, w, h, base):
    d.rectangle([ox, oy, ox + w - 1, oy + h - 1], fill=base)
    for x in range(ox + 1, ox + w - 1, 3): d.line([x, oy, x, oy + h - 1], fill=shade(base, 0.96))      # faint threads
    d.line([ox, oy + h - 1, ox + w - 1, oy + h - 1], fill=shade(base, 0.7)); d.line([ox, oy + h - 2, ox + w - 1, oy + h - 2], fill=shade(base, 0.85))

def plain(base):
    im = Image.new("RGBA", SIZE, (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    front = Image.new("RGBA", (20, 40)); cloth(ImageDraw.Draw(front), 0, 0, 20, 40, base)
    im.paste(front, (1, 1)); im.paste(front.transpose(Image.FLIP_LEFT_RIGHT), (22, 1))
    for (x, y, w, h) in ((0, 0, 22, 1), (21, 1, 1, 40), (0, 1, 1, 40), (42, 1, 1, 40), (1, 0, 20, 1), (22, 0, 20, 1), (1, 41, 20, 1)):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=shade(base, 0.82))
    d.rectangle([0, 42, 43, 46], fill=WOOD)                                  # the crossbar
    for x in range(0, 44, 5): d.line([x, 42, x, 46], fill=WOOD_D)
    d.line([0, 42, 43, 42], fill=WOOD_L)
    d.rectangle([44, 0, 51, 41], fill=WOOD)                                  # the pole
    for y in range(0, 42, 6): d.line([44, y, 51, y], fill=WOOD_D)
    back = Image.new("RGBA", (10, 16)); cloth(ImageDraw.Draw(back), 0, 0, 10, 16, base)       # the cape: front a little darker, back plain cloth
    front_c = Image.new("RGBA", (10, 16)); cloth(ImageDraw.Draw(front_c), 0, 0, 10, 16, shade(base, 0.75))
    im.paste(front_c, (1, 49)); im.paste(back, (12, 49))
    for (x, y, w, h) in ((0, 49, 1, 16), (11, 49, 1, 16), (22, 49, 1, 16), (1, 48, 10, 1), (12, 48, 10, 1)):
        d.rectangle([x, y, x + w - 1, y + h - 1], fill=shade(base, 0.8))
    return im

def save(im, name):
    im.convert("RGBA").quantize(colors=64, method=Image.FASTOCTREE, dither=Image.NONE).save(os.path.join(TEX, name), optimize=True)

n = 0
for bn, base in COLOURS:
    save(plain(base), "banner_%s_plain.png" % bn); n += 1
    ic = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); d = ImageDraw.Draw(ic)       # the icon in the hotbar: a small flag
    d.rectangle([7, 1, 8, 15], fill=WOOD); d.rectangle([2, 1, 13, 2], fill=WOOD_D); d.rectangle([3, 3, 12, 12], fill=base)
    d.line([3, 12, 12, 12], fill=shade(base, 0.7)); d.polygon([(3, 13), (3, 15), (5, 13)], fill=(0, 0, 0, 0))
    ic.save(os.path.join(TEX, "banner_item_%s.png" % bn))
    for kind in PATTERNS:
        # (RGBA kept as is: palette quantizing would lose the soft edge of the gradient)
        layer_picture(kind, base).save(os.path.join(TEX, "banner_layer_%s_%s.png" % (kind, bn)), optimize=True); n += 1
print("pictures:", n)

# ---- models (Bedrock geometry, like furnishings' paintings) -----------------------------------------------------------------------
def geo(name, cubes):
    return {"format_version": "1.12.0", "minecraft:geometry": [{
        "description": {"identifier": "geometry." + name, "texture_width": SIZE[0], "texture_height": SIZE[1],
                        "visible_bounds_width": 3, "visible_bounds_height": 4, "visible_bounds_offset": [0, 1, 0]},
        "bones": [{"name": "root", "pivot": [0, 0, 0], "cubes": cubes}]}]}
def put(name, cubes): json.dump(geo(name, cubes), open(os.path.join(MOD, name + ".geo.json"), "w"), indent=1)
def box(o, s, uv, dz=0):
    """dz moves the whole box along z (layers stand a little proud of the cloth: -z is the front of a banner, +z the back of a cape)"""
    return {"origin": [o[0], o[1], round(o[2] + dz, 3)], "size": s, "uv": uv}

BAR = box([-11, 40, -2], [22, 2, 3], [0, 42]); POLE = box([-1, 0, -1], [2, 40, 2], [44, 0])
import random

def rows_of(shape, top):
    """the cloth as a list of (row_from_top, row_to, x0, x1): 20 columns (0..20), 40 rows; x counted from the model's -x edge"""
    rnd = random.Random(7)
    spans = []                                   # one entry per row: list of (x0, x1)
    for r in range(40):
        iv = [(0, 20)]
        if top == "tabs" and r < 4: iv = [(0, 4), (5, 9), (10, 14), (15, 19)]
        if shape == "swallow" and r >= 30:
            g = (r - 30 + 1) // 2 + (1 if r >= 36 else 0); g = min(g, 5)
            iv = [(0, 10 - g), (10 + g, 20)]
        if shape == "pointed" and r >= 24:
            half = max(1, round(10 - (r - 23) * 9.0 / 16)); iv = [(10 - half, 10 + half)]
        spans.append(iv)
    if shape == "tattered":                      # the bottom 8 rows: ten ragged strips of different length
        depth = [rnd.randint(1, 8) for _ in range(10)]
        for r in range(32, 40):
            iv = [(2 * c, 2 * c + 2) for c in range(10) if r - 32 < depth[c]]
            # merge neighbours
            m = []
            for x0, x1 in iv:
                if m and m[-1][1] == x0: m[-1] = (m[-1][0], x1)
                else: m.append((x0, x1))
            spans[r] = m
    out, r = [], 0                               # merge equal rows into one box
    while r < 40:
        e = r
        while e + 1 < 40 and spans[e + 1] == spans[r]: e += 1
        for x0, x1 in spans[r]: out.append((r, e + 1, x0, x1))
        r = e + 1
    return out

def cloth_boxes(shape, top, dz=0.0):
    boxes = []
    for r0, r1, x0, x1 in rows_of(shape, top):
        xa, xb = -10 + x0 + (0.5 if top == "tabs" and r1 <= 4 else 0), -10 + x1 + (0.5 if top == "tabs" and r1 <= 4 else 0)
        ya, yb = 40 - r1, 40 - r0
        # the picture runs right-to-left over a front face (see layer_picture), so a box takes the columns counted from the model's +x edge
        u = 10 - (-10 + x1); v = r0
        boxes.append(box([xa, ya, -2], [x1 - x0, yb - ya, 1], [u, v], dz))
    return boxes

for shape in SHAPES:
    for top in TOPS:
        put("banner_standing_%s_%s" % (shape, top), [POLE, BAR] + cloth_boxes(shape, top))
        put("banner_wall_%s_%s" % (shape, top), [BAR] + cloth_boxes(shape, top))
        for i in range(1, LAYERS + 1): put("banner_layer_%s_%s_%d" % (shape, top, i), cloth_boxes(shape, top, -0.14 * i))
# the cape: a thin 10x16 sheet; the accessory anchor is the top of the back and the sheet hangs down from it (y from -16 to 0)
CAPE_UV = {"north": {"uv": [12, 49], "uv_size": [10, 16]}, "south": {"uv": [12, 49], "uv_size": [10, 16]}, "east": {"uv": [0, 49], "uv_size": [1, 16]},
           "west": {"uv": [11, 49], "uv_size": [1, 16]}, "up": {"uv": [1, 48], "uv_size": [10, 1]}, "down": {"uv": [11, 48], "uv_size": [10, 1]}}
put("cape", [box([-5, -16, 0], [10, 16, 1], CAPE_UV)])
for i in range(1, LAYERS + 1): put("cape_layer_%d" % i, [box([-5, -16, 0], [10, 16, 1], CAPE_UV, 0.3 * i)])

def lua_list(items): return "{ " + ", ".join('"%s"' % i for i in items) + " }"
open(os.path.join(HERE, "..", "designs.lua"), "w").write(
"-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)\n"
"-- WRITTEN BY tools/make_banners.py - the colours and patterns the pictures exist for. Run the tool again after changing them.\n"
"return { colours = %s,\n  patterns = %s,\n  shapes = %s,\n  tops = %s,\n  layers = %d }\n" % (lua_list([c[0] for c in COLOURS]), lua_list(PATTERNS), lua_list(SHAPES), lua_list(TOPS), LAYERS))
