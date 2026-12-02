#!/usr/bin/env python3
"""Paints detailed, Minecraft-layout armour pictures (64 x 32) - ORIGINAL art in the style of Minecraft's armour:
      <material>_layer_1.png   helmet (face open), chestplate (collar, belt, shoulder plates, bare forearms), boots (cuffs, soles)
      <material>_layer_2.png   leggings (belt, thigh plates, knee bands)
      <material>_gloves_layer.png   gloves (cuff, knuckles; the lower arm of layer 1's layout)
plus 16 x 16 item pictures (<material>_helmet.png ...). The layout is Minecraft's, so any Minecraft armour pictures can replace these.
Run:  python gen_armor_textures.py [out_folder]"""
import os, random, sys
from PIL import Image
# dark, mid, base, light, accent
PAL = {
    "netherite": ((26, 22, 30), (58, 52, 64), (82, 76, 90), (122, 114, 132), (150, 118, 160)),
    "iron":      ((88, 90, 98), (138, 140, 150), (184, 187, 194), (232, 234, 240), (215, 215, 222)),
    "gold":      ((128, 88, 20), (190, 148, 40), (236, 196, 62), (255, 240, 135), (255, 250, 195)),
    "diamond":   ((24, 108, 114), (44, 162, 168), (70, 204, 200), (152, 246, 240), (214, 255, 250)),
    "leather":   ((78, 48, 28), (120, 76, 44), (152, 96, 56), (192, 132, 82), (205, 165, 62)),
}
KEYS = ("dark", "mid", "base", "light", "accent")
def hnoise(x, y, s): return ((x * 73856093) ^ (y * 19349663) ^ (s * 83492791)) % 17 - 8
def faces(u, v, w, h, d):
    return {"up": (u + d, v, w, d), "down": (u + d + w, v, w, d), "east": (u, v + d, d, h), "north": (u + d, v + d, w, h),
            "west": (u + d + w, v + d, d, h), "south": (u + d + w + d, v + d, w, h)}
class Canvas:
    def __init__(self, mat):
        self.img = Image.new("RGBA", (64, 32), (0, 0, 0, 0)); self.px = self.img.load(); self.pal = dict(zip(KEYS, PAL[mat])); self.mat = mat
    def face(self, box, name, fn):
        x, y, fw, fh = faces(*box)[name]
        for j in range(fh):
            for i in range(fw):
                k = fn(i, j, fw, fh)
                if not k: continue
                base = self.pal[k]; n = hnoise(x + i, y + j, 3) if k in ("base", "mid") else 0
                self.px[x + i, y + j] = tuple(max(0, min(255, c + n)) for c in base) + (255,)

HEAD = (0, 0, 8, 8, 8); BODY = (16, 16, 8, 12, 4); ARM = (40, 16, 4, 12, 4); LEG = (0, 16, 4, 12, 4)

def helmet(c):
    def front(i, j, w, h):
        if j == 0: return "light"
        if j == 1: return "mid" if i not in (3, 4) else "base"
        if j == 2: return "dark" if i not in (3, 4) else "mid"             # the brow, with the nose guard coming down between the eyes
        if i in (3, 4) and j <= 5: return "base" if j < 5 else "light"       # nose guard
        if i in (0, 7) and j <= 6: return "mid"                              # cheek plates
        if i in (1, 6) and j in (3, 4): return "mid"
        if i in (0, 7) and j == 7: return "dark"
        return None                                                          # the face shows through
    def side(i, j, w, h):
        if j == 0: return "light"
        if j <= 2: return "base" if j == 1 else "dark"
        if j == 3: return "mid" if i >= 2 else None
        if i >= 4 and j <= 6: return "mid" if (i + j) % 3 else "base"       # the ear and neck guard
        if i >= 5 and j == 7: return "dark"
        return None
    def top(i, j, w, h): return "light" if i in (3, 4) else ("base" if (i + j) % 2 else "mid")
    def back(i, j, w, h):
        if j == 0: return "light"
        if j == 2: return "dark"
        if j >= 6 and i in (0, 7): return None
        return "base" if (i + j) % 2 else "mid"
    c.face(HEAD, "north", front); c.face(HEAD, "east", side); c.face(HEAD, "west", side); c.face(HEAD, "up", top); c.face(HEAD, "south", back)

def chest(c):
    def front(i, j, w, h):
        if j <= 1:
            if i in (2, 3, 4, 5): return None if (j == 0 or i in (3, 4)) else "dark"        # the collar: the shirt shows at the neck
            return "light" if j == 0 else "mid"
        if j == 2: return "light"
        if j in (3, 4): return "base" if i not in (3, 4) else "mid"
        if j == 5: return "dark"
        if j in (6, 7): return "mid" if 1 < i < 6 else "base"
        if j == 8: return "dark"
        if j == 9: return "mid" if i not in (3, 4) else "light"                         # the belt and its buckle
        if j == 10: return "dark" if i not in (3, 4) else "accent"
        return "dark" if i % 2 == 0 else "mid"
    def side(i, j, w, h):
        if j == 0: return "light"
        if j in (5, 8): return "dark"
        if j == 10: return "dark"
        return "base" if (i + j) % 2 else "mid"
    def back(i, j, w, h):
        if j == 0: return "mid"
        if j == 1: return "light"
        if j in (5, 8, 10): return "dark"
        if i in (3, 4) and j < 9: return "mid"                                          # the spine plate
        return "base" if (i + j) % 2 else "mid"
    def top(i, j, w, h): return None if (i in (2, 3, 4, 5) and j in (1, 2)) else "light"
    def bottom(i, j, w, h): return "dark"
    c.face(BODY, "north", front); c.face(BODY, "east", side); c.face(BODY, "west", side); c.face(BODY, "south", back)
    c.face(BODY, "up", top); c.face(BODY, "down", bottom)
    def sleeve(i, j, w, h):                       # the shoulder plate: jagged at its lower edge, the forearm stays bare
        if j == 0: return "light"
        if j == 1: return "base"
        if j in (2, 3): return "mid" if (i + j) % 2 else "base"
        if j == 4: return "dark"
        if j == 5: return "dark" if (i + (w if j else 0)) % 2 == 0 else None
        return None
    for f in ("north", "south", "east", "west"): c.face(ARM, f, sleeve)
    c.face(ARM, "up", lambda i, j, w, h: "light" if 0 < i < w - 1 and 0 < j < h - 1 else "base")

def boots(c):
    def leg(i, j, w, h):
        if j < 7: return None                                                            # only the lower part of the leg
        if j == 7: return "light"                                                        # the cuff
        if j == 8: return "dark"
        if j in (9, 10): return "mid" if (i + j) % 2 else "base"
        return "dark"                                                                    # the sole
    for f in ("north", "south", "east", "west"): c.face(LEG, f, leg)
    c.face(LEG, "down", lambda i, j, w, h: "dark")

def leggings(c):
    def body(i, j, w, h):
        if j < 8: return None
        if j == 8: return "dark"
        if j == 9: return "light" if i in (3, 4) else "mid"
        if j == 10: return "base" if (i + j) % 2 else "mid"
        return "dark" if i % 2 == 0 else "mid"                                           # the jagged edge of the hips
    for f in ("north", "south", "east", "west"): c.face(BODY, f, body)
    def leg(i, j, w, h):
        if j == 0: return "dark"
        if j == 1: return "light"
        if j <= 4: return "base" if (i + j) % 2 else "mid"                               # the thigh plates
        if j == 5: return "dark"
        if j in (6, 7): return "light" if i in (1, 2) and w == 4 else "mid"              # the knee
        if j == 8: return "dark"
        return "base" if (i + j) % 2 else "mid"                                          # the shin
    for f in ("north", "south", "east", "west"): c.face(LEG, f, leg)
    c.face(LEG, "up", lambda i, j, w, h: "mid")

def gloves(c):                                    # the forearm and the hand: the lower 6 rows of the arm
    def arm(i, j, w, h):
        if j < 6: return None
        if j == 6: return "light"                                                        # the cuff
        if j == 7: return "dark"
        if j in (8, 9): return "mid" if (i + j) % 2 else "base"
        if j == 10: return "base" if i in (1, 2) else "mid"                              # the knuckles
        return "dark"                                                                    # the fingertips
    for f in ("north", "south", "east", "west"): c.face(ARM, f, arm)
    c.face(ARM, "down", lambda i, j, w, h: "dark")

SHAPES = {
 "gloves": ["................","................","................","...##.##.##.....","...##.##.##.....","..############..","..############..","..############..","...##########...","....########....","....########....",".....######.....","................","................","................","................"],
 "helmet": ["................","................","....########....","...##########...","..############..","..############..","..###......###..","..##........##..","..##........##..","................","................","................","................","................","................","................"],
 "chestplate": ["................","..###......###..",".####......####.",".#####....#####.",".##############.",".##############.",".##############.","..############..","..############..","..############..","..############..","..############..","...##########...","................","................","................"],
 "leggings": ["................","..############..","..############..","..############..","..###......###..","..###......###..","..###......###..","..###......###..","..###......###..","..###......###..","..###......###..","..###......###..","..####....####..","................","................","................"],
 "boots": ["................","................","................","................","................","..####....####..","..####....####..","..####....####..","..####....####..","..####....####..","..#####..#####..",".######..######.",".######..######.","................","................","................"],
}
def icon(piece, mat):
    dark, mid, base, light, accent = PAL[mat]
    img = Image.new("RGBA", (16, 16), (0, 0, 0, 0)); px = img.load(); rows = SHAPES[piece]
    for y in range(16):
        for x in range(16):
            if rows[y][x] != "#": continue
            solid = lambda a, b: 0 <= a < 16 and 0 <= b < 16 and rows[b][a] == "#"
            edge = not (solid(x - 1, y) and solid(x + 1, y) and solid(x, y - 1) and solid(x, y + 1))
            c = dark if edge else (light if (x + y) % 6 == 0 else (mid if (x * 3 + y) % 5 == 0 else base))
            px[x, y] = c + (255,)
    return img

out = sys.argv[1] if len(sys.argv) > 1 else "textures"
os.makedirs(out, exist_ok=True)
for mat in PAL:
    c1 = Canvas(mat); helmet(c1); chest(c1); boots(c1); c1.img.save(os.path.join(out, f"{mat}_layer_1.png"))
    c2 = Canvas(mat); leggings(c2); c2.img.save(os.path.join(out, f"{mat}_layer_2.png"))
    c3 = Canvas(mat); gloves(c3); c3.img.save(os.path.join(out, f"{mat}_gloves_layer.png"))
    for piece in SHAPES: icon(piece, mat).save(os.path.join(out, f"{mat}_{piece}.png"))
print("wrote", len(os.listdir(out)), "pictures to", out)
