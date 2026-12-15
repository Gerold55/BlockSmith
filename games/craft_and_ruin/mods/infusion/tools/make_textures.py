# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Draws the Crystal Infusion textures (16x16): limestone, bronze, pool water, glowing essence, the prism crystal and the flasks.
import os, random
from PIL import Image
d = os.path.join(os.path.dirname(__file__), "..", "textures")
random.seed(7)
def save(im, n): im.save(os.path.join(d, n))
# limestone bricks with a runic carving look
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        b = 196 + random.randint(-10, 10)
        im.putpixel((x, y), (b, b - 6, b - 26, 255))
for y in (0, 5, 10, 15):
    for x in range(16): im.putpixel((x, y), (140, 132, 108, 255))
for y0, off in ((0, 4), (5, 10), (10, 4)):
    for y in range(y0, y0 + 5): im.putpixel((off % 16, y), (140, 132, 108, 255))
save(im, "infusion_limestone.png")
# bronze trim
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        e = x in (0, 15) or y in (0, 15)
        c = (120, 74, 36) if e else (176, 112, 52) if (x in (2, 13) or y in (2, 13)) else (198, 134, 70)
        n = random.randint(-8, 8); im.putpixel((x, y), (c[0] + n, c[1] + n, c[2] + n // 2, 255))
save(im, "infusion_bronze.png")
# pool water: translucent blue with a faint swirl
def pool(base, swirl, name, alpha):
    im = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16):
            dd = ((x - 7.5) ** 2 + (y - 7.5) ** 2) ** 0.5
            t = (int(dd * 1.2) % 4 == 0)
            c = swirl if t else base
            im.putpixel((x, y), (c[0], c[1], c[2], alpha))
    save(im, name)
pool((70, 140, 210), (140, 200, 235), "infusion_water.png", 205)
pool((90, 220, 200), (210, 255, 240), "infusion_essence.png", 225)
# prism crystal: faceted, pale rainbow
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        h = (x * 9 + y * 5) % 48
        c = [(190, 235, 255), (230, 200, 255), (200, 255, 225), (255, 230, 205)][h // 12]
        e = x in (0, 15) or y in (0, 15)
        im.putpixel((x, y), (c[0] - (50 if e else 0), c[1] - (50 if e else 0), c[2] - (30 if e else 0), 255))
save(im, "infusion_crystal.png")
# flasks
def flask(col, name):
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    glass, cork = (214, 238, 240, 255), (150, 100, 60, 255)
    for x in range(6, 10):
        for y in (1, 2): im.putpixel((x, y), cork)
    for y in range(3, 6):
        im.putpixel((6, y), glass); im.putpixel((9, y), glass)
    for y in range(6, 14):
        for x in range(3, 13):
            edge = x in (3, 12) or y in (6, 13)
            im.putpixel((x, y), glass if edge else ((col[0], col[1], col[2], 255) if col else (200, 230, 235, 70)))
    if col:
        for x in range(5, 8): im.putpixel((x, 8), (255, 255, 255, 140))
    save(im, name)
flask(None, "infusion_flask_empty.png")
for n, c in (("hearty", (242, 90, 128)), ("cave_glow", (80, 205, 255)), ("ironbark", (216, 152, 52)), ("ember_shield", (255, 128, 40)),
             ("tide_stride", (80, 230, 215)), ("purging", (216, 230, 128))):
    flask(c, "infusion_flask_%s.png" % n)

# ---- redesign: runic limestone side, bronze corner block with a spiral, glowing pool, faceted crystal ----
def put(im, x, y, c): im.putpixel((x, y), c)
# limestone side: two courses of blocks with a carved rune in the middle
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        b = 200 + random.randint(-9, 9); put(im, x, y, (b, b - 7, b - 28, 255))
MORTAR = (146, 138, 112, 255)
for x in range(16): put(im, x, 0, MORTAR); put(im, x, 15, MORTAR)
RUNE = (122, 114, 92, 255)
for (x, y) in [(5,3),(6,3),(7,3),(9,3),(10,3),(5,4),(7,4),(9,4),(5,5),(6,5),(7,5),(9,5),(10,5),(5,6),(7,6),(10,6),(5,7),(7,7),(9,7),(10,7),
               (5,9),(6,9),(7,9),(8,9),(10,9),(5,10),(8,10),(10,10),(5,11),(6,11),(7,11),(8,11),(10,11),(6,12),(8,12),(9,12),(10,12)]:
    put(im, x, y, RUNE)
save(im, "infusion_side.png")
# plain limestone top / rim
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        b = 206 + random.randint(-8, 8); put(im, x, y, (b, b - 7, b - 28, 255))
for x in range(16): put(im, x, 0, MORTAR); put(im, x, 15, MORTAR)
for y in range(16): put(im, 0, y, MORTAR); put(im, 15, y, MORTAR)
save(im, "infusion_top.png")
# bronze corner block: dark frame, light bevel, a square spiral
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        e = min(x, y, 15 - x, 15 - y)
        c = (108, 64, 30) if e == 0 else (214, 150, 80) if e == 1 else (186, 120, 58)
        n = random.randint(-6, 6); put(im, x, y, (c[0] + n, c[1] + n, c[2] + n // 2, 255))
SP = (110, 66, 32, 255)
for (x, y) in [(4,4),(5,4),(6,4),(7,4),(8,4),(9,4),(10,4),(10,5),(10,6),(10,7),(10,8),(10,9),(10,10),(9,10),(8,10),(7,10),(6,10),(5,10),(4,10),(4,9),(4,8),(4,7),(4,6),(6,6),(7,6),(8,6),(8,7),(8,8),(7,8),(6,8),(6,7)]:
    put(im, x, y, SP)
save(im, "infusion_bronze_corner.png")
# glowing pool with a bright centre swirl and sparkles
im = Image.new("RGBA", (16, 16))
import math
for y in range(16):
    for x in range(16):
        dx, dy = x - 7.5, y - 7.5
        r = math.hypot(dx, dy); a = math.atan2(dy, dx)
        t = math.sin(r * 1.1 - a * 2.0)
        base = (110, 215, 235) if t > 0.2 else (80, 175, 225)
        glow = max(0, 1 - r / 9.0)
        c = tuple(min(255, int(base[i] + glow * (255 - base[i]) * 0.55)) for i in range(3))
        put(im, x, y, (c[0], c[1], c[2], 235))
for (x, y) in [(3,4),(12,3),(11,12),(4,11),(8,2),(13,8)]: put(im, x, y, (255, 255, 255, 255))
save(im, "infusion_pool.png")
