#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Writes models/chest_<wood>[_left|_right].json: a chest framed in the wood's real LOG and panelled in its real PLANKS.

Run from anywhere:  python3 tools/make_chest_models.py     (rewrites every model; edit WOODS to add a wood)

Layout (pixels of a 16 px block; drawn with the latch on the south, then turned by front_north() so the front is north (-z), as the engine wants):
  * four corner posts: the log's bark (end grain on top)      * panels: the planks, set back 1 px between the posts
  * a lid seam: a band of bark all the way round at y 9..10   * the latch: the log's end grain on the south face
  * single chest: 14 wide, 14 high.  Double halves: the left half runs to the right edge of its block, the right half
    to the left edge, so the two blocks make one 30 px wide chest with one latch in the middle.
"""
import json, os

# wood: (planks texture, log bark, log end grain)
WOODS = {
    "oak":      ("planks_oak",      "cw_oak_log",      "cw_oak_log_top"),
    "birch":    ("planks_birch",    "cw_birch_log",    "cw_birch_log_top"),
    "spruce":   ("cw_spruce_planks", "cw_spruce_log",  "cw_spruce_log_top"),
    "jungle":   ("planks_jungle",   "log_jungle",      "log_jungle_top"),
    "acacia":   ("acacia_planks",   "acacia_log",      "acacia_log_top"),
    "dark_oak": ("planks_dark_oak", "dark_oak_log",    "dark_oak_log_top"),
    "mangrove": ("planks_mangrove", "mangrove_log",    "mangrove_log_top"),
    "cherry":   ("planks_cherry",   "cherry_log",      "cherry_log_top"),
    "balsa":    ("planks_balsa",    "balsa_log",       "balsa_log_top"),
}
H = 14   # height in pixels

def box(x0, y0, z0, x1, y1, z1, side, top=None, bottom=None):
    top = top or side; bottom = bottom or side
    f = lambda t: {"texture": "#" + t}
    return {"from": [x0, y0, z0], "to": [x1, y1, z1],
            "faces": {"north": f(side), "south": f(side), "east": f(side), "west": f(side), "up": f(top), "down": f(bottom)}}

def model(kind):
    # x extent of the chest in this block, and which ends have a post
    x0, x1 = {"single": (1, 15), "left": (1, 16), "right": (0, 15)}[kind]
    el = []
    left_post = kind in ("single", "left")
    right_post = kind in ("single", "right")
    for (px, on) in ((x0, left_post), (x1 - 2, right_post)):
        if on:
            for (z0, z1) in ((1, 3), (13, 15)):
                el.append(box(px, 0, z0, px + 2, H, z1, "bark", "end", "end"))
    # the planks body, between the posts (it runs under them so there is no gap)
    # (0.02 px shorter than the posts so its top and bottom never share a plane with theirs: that was z-fighting)
    el.append(box(x0 + (1 if left_post else 0), 0.02, 2, x1 - (1 if right_post else 0), H - 0.02, 14, "planks"))
    # the lid seam: bark all round, standing 0.5 px proud of the panels
    el.append(box(x0 + (2 if left_post else 0), 9, 1.5, x1 - (2 if right_post else 0), 10.5, 2.3, "bark", "bark", "bark"))
    el.append(box(x0 + (2 if left_post else 0), 9, 13.7, x1 - (2 if right_post else 0), 10.5, 14.5, "bark", "bark", "bark"))
    if left_post:
        el.append(box(x0 + 0.5, 9, 2, x0 + 1.3, 10.5, 14, "bark", "bark", "bark"))
    if right_post:
        el.append(box(x1 - 1.3, 9, 2, x1 - 0.5, 10.5, 14, "bark", "bark", "bark"))
    # the latch, on the south face, over the seam
    lx = {"single": (7, 9), "left": (15, 16), "right": (0, 1)}[kind]
    el.append(box(lx[0], 7.5, 14.5, lx[1], 11, 15.5, "end"))
    return el


LID_Y = 9          # the lid starts at the seam
HINGE_Z = 2        # the hinge is on the back (north) side; the latch is on the south
STATES = {"ajar": 22, "open": 68}    # lid angles in degrees

def lid_model(kind, angle):
    """The chest with its lid raised `angle` degrees: base below y 9, lid (posts' top, planks' top, seam bands, latch) turned about the back edge."""
    x0, x1 = {"single": (1, 15), "left": (1, 16), "right": (0, 15)}[kind]
    lp = kind in ("single", "left"); rp = kind in ("single", "right")
    base, lid = [], []
    for (px, on) in ((x0, lp), (x1 - 2, rp)):
        if on:
            for (z0, z1) in ((1, 3), (13, 15)):
                base.append(box(px, 0, z0, px + 2, LID_Y, z1, "bark", "end", "end"))
                lid.append(box(px, LID_Y, z0, px + 2, H, z1, "bark", "end", "end"))
    bx0 = x0 + (1 if lp else 0); bx1 = x1 - (1 if rp else 0)
    base.append(box(bx0, 0.02, 2, bx1, LID_Y, 14, "planks"))
    lid.append(box(bx0, LID_Y, 2, bx1, H - 0.02, 14, "planks"))
    sx0 = x0 + (2 if lp else 0); sx1 = x1 - (2 if rp else 0)
    lid.append(box(sx0, 9, 1.5, sx1, 10.5, 2.3, "bark", "bark", "bark"))
    lid.append(box(sx0, 9, 13.7, sx1, 10.5, 14.5, "bark", "bark", "bark"))
    if lp: lid.append(box(x0 + 0.5, 9, 2, x0 + 1.3, 10.5, 14, "bark", "bark", "bark"))
    if rp: lid.append(box(x1 - 1.3, 9, 2, x1 - 0.5, 10.5, 14, "bark", "bark", "bark"))
    lx = {"single": (7, 9), "left": (15, 16), "right": (0, 1)}[kind]
    lid.append(box(lx[0], 7.5, 14.5, lx[1], 11, 15.5, "end"))
    for e in lid:
        e["rotation"] = {"origin": [8, LID_Y, HINGE_Z], "axis": "x", "angle": -angle}
    return base + lid

def front_north(elements):
    """The engine turns a facing block so that its FRONT (north, -z, in the file) faces the player; the models above were drawn with the
    latch on the south side, so turn the whole thing half a turn about the vertical axis (x -> 16 - x, z -> 16 - z)."""
    swap = {"north": "south", "south": "north", "east": "west", "west": "east", "up": "up", "down": "down"}
    out = []
    for e in elements:
        n = dict(e)
        n["from"] = [16 - e["to"][0], e["from"][1], 16 - e["to"][2]]
        n["to"] = [16 - e["from"][0], e["to"][1], 16 - e["from"][2]]
        n["faces"] = {swap[k]: v for k, v in e["faces"].items()}
        if "rotation" in e:
            r = e["rotation"]
            n["rotation"] = {"origin": [16 - r["origin"][0], r["origin"][1], 16 - r["origin"][2]], "axis": r["axis"], "angle": -r["angle"]}
        out.append(n)
    return out

def write(wood, kind, here, state=None):
    planks, bark, end = WOODS[wood]
    name = "chest_%s%s%s" % (wood, "" if kind == "single" else "_" + kind, "_" + state if state else "")
    m = {"textures": {"planks": planks, "bark": bark, "end": end, "particle": planks}, "elements": front_north(lid_model(kind, STATES[state]) if state else model(kind))}
    with open(os.path.join(here, "models", name + ".json"), "w") as f:
        json.dump(m, f, indent=1)
    return name

if __name__ == "__main__":
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    n = 0
    for w in WOODS:
        for k in ("single", "left", "right"):
            write(w, k, here); n += 1
            for st in STATES:
                write(w, k, here, st); n += 1
    print("wrote", n, "models")
