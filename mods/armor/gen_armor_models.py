#!/usr/bin/env python3
"""Makes the armour models for a player model, in MINECRAFT'S armour layout (the standard 64 x 32 armour pictures).

    python gen_armor_models.py player_model.json  [out_folder]

Reads your player model (a Bedrock geometry .json with the usual bones: head, upper_body, lower_body, upper_arm_right,
lower_arm_right, upper_arm_left, lower_arm_left, upper_right_leg, lower_right_leg, upper_left_leg, lower_left_leg) and writes
    armor_outer.json    the shell for helmet, chestplate and boots: 1 pixel bigger than the body (Minecraft's "layer 1")
    armor_inner.json    the shell for leggings: half a pixel bigger (Minecraft's "layer 2")
Both have the SAME bones (names, parents, pivots) as your player model, so they follow every animation. Each bone's box is cut out of
Minecraft's armour boxes (head 8x8x8, body 8x12x4, arms 4x12x4, legs 4x12x4), so a part that your model splits at a joint
(upper_body / lower_body, upper_arm / lower_arm, upper_leg / lower_leg) gets exactly its piece of the Minecraft picture. That is what
lets any Minecraft armour picture (iron_layer_1.png, iron_layer_2.png ...) work on your player unchanged.

Minecraft's armour picture layout (64 x 32):
    head  (0, 0)   8x8x8  |  body (16, 16)  8x12x4  |  right arm (40, 16)  4x12x4  |  right leg (0, 16)  4x12x4
    the left arm and leg use the right one's picture, mirrored."""
import json, sys, os

# Minecraft's armour boxes, in the player model's coordinates (pixels): origin, size, uv, mirrored, which bones are pieces of it
PARTS = [
    dict(name="head",  origin=(-4, 24, -4), size=(8, 8, 8),  uv=(0, 0),   mirror=False, bones=["head"]),
    dict(name="body",  origin=(-4, 12, -2), size=(8, 12, 4), uv=(16, 16), mirror=False, bones=["upper_body", "lower_body"]),
    dict(name="rarm",  origin=(-8, 12, -2), size=(4, 12, 4), uv=(40, 16), mirror=False, bones=["upper_arm_right", "lower_arm_right"]),
    dict(name="larm",  origin=(4, 12, -2),  size=(4, 12, 4), uv=(40, 16), mirror=True,  bones=["upper_arm_left", "lower_arm_left"]),
    dict(name="rleg",  origin=(-4, 0, -2),  size=(4, 12, 4), uv=(0, 16),  mirror=False, bones=["upper_right_leg", "lower_right_leg"]),
    dict(name="lleg",  origin=(0, 0, -2),   size=(4, 12, 4), uv=(0, 16),  mirror=True,  bones=["upper_left_leg", "lower_left_leg"]),
]
TEX_W, TEX_H = 64, 32

def part_of(bone):
    for p in PARTS:
        if bone in p["bones"]: return p
    return None

def armor_cube(part, y0, y1, inflate, geo_x=None):
    """The slice of Minecraft's armour box between heights y0..y1 (pixels), with the right piece of its picture on every face.
    geo_x = (x, width): the cube takes THIS x range instead of Minecraft's (arms of another width than Minecraft's 4: a slim arm is
    3), while the picture is still Minecraft's 4-wide arm, squeezed onto it."""
    ox, oy, oz = part["origin"]; w, h, d = part["size"]; u, v = part["uv"]
    top = oy + h
    sy = y1 - y0
    skip = top - y1                           # how far the slice starts below the top of the whole box
    faces = {}
    # side faces of the box in the picture: east (u, v+d) d x h | north (u+d, v+d) w x h | west (u+d+w, v+d) d x h | south (u+d+w+d, v+d) w x h
    side = {"east": (u, d), "north": (u + d, w), "west": (u + d + w, d), "south": (u + d + w + d, w)}
    for name, (fu, fw) in side.items():
        faces[name] = [fu, v + d + skip, fw, sy]                  # [u, v, width, height]
    if abs(y1 - top) < 1e-6:                                      # the top of the whole box: the "up" face (u+d, v) w x d
        faces["up"] = [u + d, v, w, d]
    if abs(y0 - oy) < 1e-6:                                       # the bottom of the whole box: "down" (u+d+w, v+d) w x -d (stored upside down)
        faces["down"] = [u + d + w, v + d, w, -d]
    out = {}
    for name, (fu, fv, fw, fh) in faces.items():
        out[name] = (fu, fv, fw, fh)
    if part["mirror"]:                                            # the left limb is the right one's picture, mirrored: east and west swap, every U flips
        m = {}
        for name, (fu, fv, fw, fh) in out.items():
            n = {"east": "west", "west": "east"}.get(name, name)
            m[n] = (fu + fw, fv, -fw, fh)
        out = m
    uv = {name: {"uv": [fu, fv], "uv_size": [fw, fh]} for name, (fu, fv, fw, fh) in out.items()}
    gx, gw = geo_x if geo_x else (ox, w)
    # Where this slice meets another one of the same box (a joint: the elbow, the knee, the waist), its shell must stop AT the joint:
    # cube + inflate would run a whole inflate past it and the two shells would overlap in the same plane and flicker. So the cube is
    # pulled in by `inflate` on that side, and its inflated face lands exactly on the joint. (Only the outer ends keep their inflate.)
    cy0, cy1 = y0, y1
    if y0 > oy + 1e-6: cy0 = y0 + inflate
    if y1 < top - 1e-6: cy1 = y1 - inflate
    return {"origin": [gx, cy0, oz], "size": [gw, cy1 - cy0, d], "inflate": inflate, "uv": uv}

# A hair of extra room so no two layers lie in exactly the same plane (they would flicker against each other):
# the arms against the body at the shoulder, and the left leg against the right one in the middle (pixels)
EXTRA = {"upper_arm_right": 0.02, "lower_arm_right": 0.02, "upper_arm_left": 0.02, "lower_arm_left": 0.02,
         "upper_left_leg": 0.02, "lower_left_leg": 0.02}

def build(src, inflate):
    geo = src["minecraft:geometry"][0]
    desc = dict(geo["description"]); desc["texture_width"] = TEX_W; desc["texture_height"] = TEX_H
    desc["identifier"] = "geometry.armor"
    bones = []
    for b in geo["bones"]:
        nb = {k: v for k, v in b.items() if k != "cubes"}
        part = part_of(b["name"])
        if part and b.get("cubes"):
            c = b["cubes"][0]                                      # the bone's own box gives the height range this bone covers
            y0, y1 = c["origin"][1], c["origin"][1] + c["size"][1]
            # the arms keep the width of the player's own arm (a slim 3 instead of Minecraft's 4), so the sleeve and the glove fit it
            geo_x = (c["origin"][0], c["size"][0]) if "arm" in b["name"] else None
            nb["cubes"] = [armor_cube(part, y0, y1, inflate + EXTRA.get(b["name"], 0.0), geo_x)]
        bones.append(nb)
    return {"format_version": src.get("format_version", "1.12.0"), "minecraft:geometry": [{"description": desc, "bones": bones}]}

def main():
    if len(sys.argv) < 2: sys.exit(__doc__)
    src = json.load(open(sys.argv[1]))
    out = sys.argv[2] if len(sys.argv) > 2 else "."
    os.makedirs(out, exist_ok=True)
    for name, inflate in (("armor_outer", 1.0), ("armor_inner", 0.5)):
        json.dump(build(src, inflate), open(os.path.join(out, name + ".json"), "w"), indent=1)
        print("wrote", os.path.join(out, name + ".json"))

if __name__ == "__main__": main()
