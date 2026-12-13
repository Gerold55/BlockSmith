# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Makes transport's pictures and models: boats (6 woods), the minecart, rails and their item pictures.
Run from this mod's folder: python3 tools/make_assets.py   (needs Pillow; reuses creatures/tools/lib.py for the model writer)"""
import sys, os, random
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "creatures", "tools"))
import lib
from lib import *
MOD = os.path.abspath(os.path.join(HERE, ".."))
lib.OUT = MOD
os.makedirs(MOD + "/models", exist_ok=True); os.makedirs(MOD + "/textures", exist_ok=True)
r = random.Random(11)

def canvas(): return Image.new("RGBA", (16, 16), (0, 0, 0, 0))
def put(im, x, y, c):
    if 0 <= x < 16 and 0 <= y < 16: im.putpixel((x, y), tuple(c) + (255,) if len(c) == 3 else tuple(c))
def outline(im, c=(40, 30, 28)):
    src = im.copy()
    for y in range(16):
        for x in range(16):
            if src.getpixel((x, y))[3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < 16 and 0 <= ny < 16 and src.getpixel((nx, ny))[3] > 0: im.putpixel((x, y), tuple(c) + (255,)); break
    return im
def save(im, name): outline(im).save(f"{MOD}/textures/{name}.png")
def flat(name, base, var=.06):
    im = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16): im.putpixel((x, y), mul(base, 1 + r.uniform(-var, var)) + (255,))
    im.save(f"{MOD}/textures/{name}.png")

WOODS = {"oak": (162, 130, 78), "spruce": (114, 84, 48), "birch": (216, 200, 140), "jungle": (160, 115, 80),
         "acacia": (186, 99, 55), "dark_oak": (66, 43, 20)}

# ---- boats: a hull of the game's own planks, with a seat and two paddles, 64x64 texture
CORE = os.path.join(HERE, "..", "..", "core_blocks", "textures")
PLANKS = {"oak": "planks_oak", "spruce": "cw_spruce_planks", "birch": "planks_birch", "jungle": "planks_jungle",
          "acacia": "acacia_planks", "dark_oak": "planks_dark_oak"}
def load_png(path):
    """Some of the game's block pictures carry a damaged colour-profile chunk Pillow refuses; ImageMagick -strip drops it."""
    try: return Image.open(path).convert("RGBA")
    except Exception:
        import subprocess, tempfile
        tmp = tempfile.mktemp(suffix=".png"); subprocess.run(["convert", path, "-strip", tmp], capture_output=True)
        return Image.open(tmp).convert("RGBA")
def planks(wood, shade=1.0):
    tex = load_png(f"{CORE}/{PLANKS[wood]}.png")
    k = {"up": 1.08, "down": 0.75, "north": 0.95, "south": 0.88, "east": 0.85, "west": 0.85}
    def paint(f, x, y, w, h):
        c = tex.getpixel((x % 16, (y + (5 if f in ("up", "down") else 0)) % 16))
        return mul(c[:3], k[f] * shade)
    return paint
boat_anims = None
for wood, col in WOODS.items():
    m = Model("boat_" + wood, 64)
    m.bone("root")
    m.cube("root", (-7, 1, -9), (14, 1, 18), planks(wood))                          # floor
    m.cube("root", (-8, 1, -9), (1, 5, 18), planks(wood, .92))                      # left side
    m.cube("root", (7, 1, -9), (1, 5, 18), planks(wood, .92))                       # right side
    m.cube("root", (-7, 1, -10), (14, 5, 1), planks(wood, .88))                     # bow
    m.cube("root", (-7, 1, 9), (14, 5, 1), planks(wood, .88))                       # stern
    m.cube("root", (-6, 2, -2), (12, 1, 4), planks(wood, 1.12))                     # seat (under the rider)
    # oars: a post on each gunwale (the rowlock), a rod through it with a grip inside (where the rider's hands are)
    # and a flat blade outside. Hinged at the rowlock so the rider's stroke swings the blade.
    for side, sgn in (("l", -1), ("r", 1)):
        m.bone("oar_" + side, "root", pivot=(sgn * 8, 10.5, -6))
        px = 7.25 if sgn > 0 else -8.75
        m.cube("root", (px, 6, -6.75), (1.5, 4, 1.5), planks(wood, .75))                # rowlock post (fixed)
        ox0 = 8 if sgn > 0 else -22
        m.cube("oar_" + side, (ox0, 10, -6.5), (14, 1, 1), planks(wood, .8))              # outer shaft
        bx = 22 if sgn > 0 else -28
        m.cube("oar_" + side, (bx, 10, -8), (6, 1, 4), planks(wood, 1.0))                 # blade
        gx = 3.5 if sgn > 0 else -8
        m.cube("oar_" + side, (gx, 10, -6.5), (4.5, 1, 1), planks(wood, .8))              # inner handle
        gk = 3 if sgn > 0 else -5
        m.cube("oar_" + side, (gk, 9.5, -7), (2, 2, 2), planks(wood, .65))                # grip
    m.save(texname="boat_" + wood)
    boat_anims = m
    # the item picture: a little boat seen from the side, in the same planks
    pl = load_png(f"{CORE}/{PLANKS[wood]}.png")
    im = canvas()
    for x in range(2, 14):
        for y in (9, 10): put(im, x, y, pl.getpixel((x, y))[:3])
    for x in range(3, 13): put(im, x, 11, mul(pl.getpixel((x, 12))[:3], .8))
    for y in (6, 7, 8): put(im, 2, y, mul(pl.getpixel((2, y))[:3], .9)); put(im, 13, y, mul(pl.getpixel((13, y))[:3], .9))
    for x in range(5, 11): put(im, x, 8, mul(pl.getpixel((x, 3))[:3], 1.15))
    put(im, 14, 5, mul(pl.getpixel((4, 4))[:3], .8)); put(im, 13, 6, mul(pl.getpixel((4, 4))[:3], .8)); put(im, 15, 4, mul(pl.getpixel((6, 6))[:3], .9))
    save(im, "tr_boat_" + wood)
# oars: rowing strokes, both sides together (the blades swing fore and aft; z lifts a blade out of the water on the way back)
def row(sgn):
    # catch (blade forward, dipped) -> drive (blade aft, dipped) -> recovery (lifted) -> catch
    return {"rotation": {"0.00": [0, -24, -8], "0.45": [0, 22, -8], "0.55": [0, 22, 10],
                         "0.95": [0, -24, 10], "1.20": [0, -24, -8]}}
save_anims("boat", {
    "idle": anim(4.0, {"oar_l": {"rotation": {"0.00": [0, 0, -4], "2.00": [0, 2, -4], "4.00": [0, 0, -4]}},
                       "oar_r": {"rotation": {"0.00": [0, 0, -4], "2.00": [0, 2, -4], "4.00": [0, 0, -4]}}}),
    "paddle": anim(1.2, {"oar_l": row(-1), "oar_r": row(1)}),
}, boat_anims)

# ---- minecart
iron = (112, 114, 120)
m = Model("minecart", 64)
m.bone("root")
m.cube("root", (-6, 2, -8), (12, 1, 16), shaded(mul(iron, .9), seed=1))
m.cube("root", (-7, 2, -8), (1, 6, 16), shaded(iron, seed=2)); m.cube("root", (6, 2, -8), (1, 6, 16), shaded(iron, seed=3))
m.cube("root", (-6, 2, -9), (12, 6, 1), shaded(mul(iron, 1.05), seed=4)); m.cube("root", (-6, 2, 8), (12, 6, 1), shaded(mul(iron, 1.05), seed=5))
m.cube("root", (-7, 8, -9), (14, 1, 1), solid((70, 70, 76))); m.cube("root", (-7, 8, 8), (14, 1, 1), solid((70, 70, 76)))   # rims
m.save(texname="minecart")
im = canvas()
for y in range(5, 11):
    for x in range(2, 14): put(im, x, y, mul(iron, 1 + r.uniform(-.06, .06)))
for x in range(1, 15): put(im, x, 5, (160, 162, 170))
for x in (4, 5, 10, 11):
    for y in (11, 12): put(im, x, y, (50, 50, 54))
save(im, "tr_minecart")

# ---- rails: solid pictures for the model's boxes, plus the item pictures
flat("tr_sleeper", (118, 88, 52)); flat("tr_iron", (150, 152, 160)); flat("tr_gold", (226, 190, 70))
def rail_icon(name, rail):
    im = canvas()
    for y in range(0, 16):
        put(im, 3, y, rail); put(im, 12, y, rail); put(im, 4, y, mul(rail, .8)); put(im, 11, y, mul(rail, .8))
    for y in (2, 6, 10, 14):
        for x in range(2, 14):
            if x not in (3, 4, 11, 12): put(im, x, y, (118, 88, 52)); put(im, x, y + 1, (96, 70, 40))
    save(im, name)
rail_icon("tr_rail", (170, 172, 180)); rail_icon("tr_booster_rail", (232, 196, 74))
print("ok")
