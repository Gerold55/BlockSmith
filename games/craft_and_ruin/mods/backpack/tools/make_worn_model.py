# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Builds the backpacks as WORN on the back: a Bedrock model (../models/*_worn.json) and its painted picture (../textures/*_worn.png).
# Run: python3 make_worn_model.py     (needs Pillow)
#
# Every part is a box: from = corner (pixels), size = whole pixels, mat = what it is made of. Coordinates are relative to the middle of the
# player's back at shoulder height (the "back" anchor of lualib/accessories.lua): +x is the player's left, +y up, +z AWAY from the back.
# The torso is 8 wide and 4 deep and the anchor sits 1 px behind its back (see accessories.lua), so the chest is at about z = -6 and the back at z = 0:
# the shoulder straps lie flat on the chest (z -6.6..-5.6), nothing crosses the body.
# The painting packs a region for each box on the sheet, shades the six faces, adds leather grain, stitches and buckles.
import json, os, random
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
SHEET = (128, 64)

# material -> (base colour, kind)
def themes(body, trim):
    return {
        "body": (body, "leather"), "trim": (trim, "leather"), "strap": ((196, 168, 112), "webbing"),
        "metal": ((205, 170, 70), "metal"), "roll": ((205, 190, 150), "cloth"), "roll_end": ((120, 95, 70), "cloth"),
    }

def small():
    return [
        # the sack: a core with a thin bulging shell, so the sides are not flat
        dict(n="sack", f=(-4, -5, 0), s=(8, 10, 4), m="body"),
        dict(n="belly", f=(-3.5, -4.5, 3.6), s=(7, 9, 1), m="body", infl=0.15),
        dict(n="base", f=(-4, -6, 0), s=(8, 1, 4), m="trim", infl=0.2),                 # the reinforced bottom
        dict(n="lid", f=(-4, 4, 0), s=(8, 2, 4), m="trim", infl=0.3),                   # the top of the lid
        dict(n="flap", f=(-4, -1, 4), s=(8, 7, 1), m="trim", infl=0.1),                  # the lid folding over the back of the pack
        dict(n="pocket", f=(-3, -4.5, 5), s=(6, 4, 1), m="body", infl=0.15),            # the front pocket
        dict(n="pocket_lip", f=(-3, -0.8, 5), s=(6, 1, 1), m="trim", infl=0.25),
        dict(n="strap_v", f=(-1, -2.5, 5), s=(2, 8, 1), m="strap", infl=0.05),           # the closing strap over lid and pocket
        dict(n="buckle", f=(-1.5, -1.5, 5.6), s=(3, 2, 1), m="metal", infl=0.0),
        dict(n="side_l", f=(4, -5, 0.5), s=(1, 5, 3), m="trim", infl=0.1),               # side pockets (a bottle fits)
        dict(n="side_r", f=(-5, -5, 0.5), s=(1, 5, 3), m="trim", infl=0.1),
        dict(n="shoulder_l", f=(1.2, 0, -6.6), s=(2, 6, 1), m="strap", infl=0.0),      # the shoulder straps, over the chest
        dict(n="shoulder_r", f=(-3.2, 0, -6.6), s=(2, 6, 1), m="strap", infl=0.0),
        dict(n="chest_strap", f=(-3.2, 3, -6.9), s=(6, 1, 1), m="strap", infl=0.0),
        dict(n="chest_buckle", f=(-0.5, 2.5, -7.2), s=(1, 2, 1), m="metal", infl=0.0),
    ]

def large():
    parts = [
        dict(n="sack", f=(-4.5, -6, 0), s=(9, 12, 5), m="body"),
        dict(n="belly", f=(-4, -5.5, 4.6), s=(8, 11, 1), m="body", infl=0.2),
        dict(n="base", f=(-4.5, -7, 0), s=(9, 1, 5), m="trim", infl=0.2),
        dict(n="lid", f=(-4.5, 5, 0), s=(9, 2, 5), m="trim", infl=0.3),
        dict(n="flap", f=(-4.5, -1, 5), s=(9, 8, 1), m="trim", infl=0.1),
        dict(n="pocket", f=(-3.5, -5.5, 6), s=(7, 5, 1), m="body", infl=0.2),
        dict(n="pocket_lip", f=(-3.5, -1, 6), s=(7, 1, 1), m="trim", infl=0.25),
        dict(n="strap_l", f=(2, -4, 6), s=(1, 10, 1), m="strap", infl=0.05),
        dict(n="strap_r", f=(-3, -4, 6), s=(1, 10, 1), m="strap", infl=0.05),
        dict(n="buckle_l", f=(1.6, -1.5, 6.6), s=(2, 2, 1), m="metal", infl=0.0),
        dict(n="buckle_r", f=(-3.6, -1.5, 6.6), s=(2, 2, 1), m="metal", infl=0.0),
        dict(n="side_l", f=(4.5, -6, 0.5), s=(1, 6, 4), m="trim", infl=0.1),
        dict(n="side_r", f=(-5.5, -6, 0.5), s=(1, 6, 4), m="trim", infl=0.1),
        dict(n="roll", f=(-5, -10, 0.5), s=(10, 3, 4), m="roll", infl=0.1),               # a bedroll strapped under the pack
        dict(n="roll_band_l", f=(-3, -10, 0.5), s=(1, 3, 4), m="strap", infl=0.3),
        dict(n="roll_band_r", f=(2, -10, 0.5), s=(1, 3, 4), m="strap", infl=0.3),
        dict(n="shoulder_l", f=(1.2, 0, -6.6), s=(2, 6, 1), m="strap"),
        dict(n="shoulder_r", f=(-3.2, 0, -6.6), s=(2, 6, 1), m="strap"),
        dict(n="chest_strap", f=(-3.2, 3, -6.9), s=(6, 1, 1), m="strap"),
        dict(n="chest_buckle", f=(-0.5, 2.5, -7.2), s=(1, 2, 1), m="metal"),
    ]
    return parts

def region(s):
    w, h, d = (int(x) for x in s)
    return 2 * d + 2 * w, d + h

def pack(parts):
    order = sorted(range(len(parts)), key=lambda i: -region(parts[i]["s"])[1])
    x = y = row = 0
    for i in order:
        rw, rh = region(parts[i]["s"])
        if x + rw > SHEET[0]: x, y, row = 0, y + row, 0
        assert y + rh <= SHEET[1], "the sheet is too small"
        parts[i]["uv"] = (x, y)
        x, row = x + rw, max(row, rh)
    return parts

def shade(c, k): return tuple(max(0, min(255, int(v * k))) for v in c)

def paint_face(px, rect, base, kind, face, rnd):
    x, y, w, h = rect
    k = {"top": 1.15, "bottom": 0.7, "left": 0.88, "right": 0.82, "front": 1.0, "back": 0.95}[face]
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            g = rnd.randint(-7, 7) if kind != "metal" else rnd.randint(-3, 3)
            c = shade(base, k)
            c = tuple(max(0, min(255, v + g)) for v in c)
            if kind == "webbing" and (xx + yy // 2) % 3 == 0: c = shade(c, 0.88)          # woven ridges
            if kind == "cloth" and face in ("left", "right"):                              # the swirl of a rolled mat
                c = shade(c, 0.8 if (max(abs(xx - x - w / 2), abs(yy - y - h / 2)) % 2) < 1 else 1.0)
            px[xx, yy] = c + (255,)
    if kind == "metal":                                                                       # a bright edge, a dark underside
        for xx in range(x, x + w): px[xx, y] = shade(base, 1.3) + (255,); px[xx, y + h - 1] = shade(base, 0.6) + (255,)
        return
    edge = shade(base, 0.62 * k)
    for xx in range(x, x + w): px[xx, y] = edge + (255,); px[xx, y + h - 1] = edge + (255,)
    for yy in range(y, y + h): px[x, yy] = edge + (255,); px[x + w - 1, yy] = edge + (255,)
    if kind == "leather" and face in ("front", "back") and w >= 6 and h >= 5:               # stitching a pixel inside the edge
        st = shade(base, 1.35)
        for xx in range(x + 2, x + w - 2, 2): px[xx, y + 2] = st + (255,); px[xx, y + h - 3] = st + (255,)
        for yy in range(y + 2, y + h - 2, 2): px[x + 2, yy] = st + (255,); px[x + w - 3, yy] = st + (255,)

def build(name, parts, body, trim, seed):
    mats = themes(body, trim)
    parts = pack(parts)
    im = Image.new("RGBA", SHEET, (0, 0, 0, 0))
    px = im.load()
    rnd = random.Random(seed)
    cubes = []
    for p in parts:
        w, h, d = (int(v) for v in p["s"])
        u, v = p["uv"]
        base, kind = mats[p["m"]]
        if p["m"] == "roll": pass
        faces = {"top": (u + d, v, w, d), "bottom": (u + d + w, v, w, d), "left": (u, v + d, d, h),
                 "front": (u + d, v + d, w, h), "right": (u + d + w, v + d, d, h), "back": (u + 2 * d + w, v + d, w, h)}
        for face, rect in faces.items():
            b, k = base, kind
            if p["m"] == "roll" and face in ("left", "right"): b, k = mats["roll_end"]
            paint_face(px, rect, b, k, face, rnd)
        cube = {"origin": list(p["f"]), "size": [w, h, d], "uv": [u, v]}
        if p.get("infl"): cube["inflate"] = p["infl"]
        cubes.append(cube)
    model = {"format_version": "1.12.0", "minecraft:geometry": [{
        "description": {"identifier": "geometry.backpack_worn", "texture_width": SHEET[0], "texture_height": SHEET[1]},
        "bones": [{"name": "accessory", "pivot": [0, 0, 0], "cubes": cubes}]}]}
    json.dump(model, open(os.path.join(HERE, "..", "models", name + ".json"), "w"), indent=1)
    im.save(os.path.join(HERE, "..", "textures", name + ".png"))
    print(name, len(cubes), "boxes")

build("backpack_worn", small(), (166, 108, 56), (112, 70, 36), 1)
build("large_backpack_worn", large(), (74, 124, 88), (122, 84, 46), 2)
