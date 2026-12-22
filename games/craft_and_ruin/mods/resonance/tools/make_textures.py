# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Draws the Resonance Forge textures (16x16): dark stone base, glowing hearth, bronze trim, shards and motes.
import os, random
from PIL import Image
d = os.path.join(os.path.dirname(__file__), "..", "textures")
random.seed(11)
def save(im, n): im.save(os.path.join(d, n))
def noise(c, a, w=16):
    im = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16):
            n = random.randint(-a, a); im.putpixel((x, y), (c[0] + n, c[1] + n, c[2] + n, 255))
    return im
# dark runic stone
im = noise((70, 66, 74), 8)
for y in (0, 8, 15):
    for x in range(16): im.putpixel((x, y), (38, 36, 42, 255))
for x in (0, 7, 15):
    for y in range(16): im.putpixel((x, y), (38, 36, 42, 255))
for (x, y) in ((3, 3), (4, 3), (3, 4), (11, 11), (12, 11), (12, 12), (11, 4)):
    im.putpixel((x, y), (110, 190, 230, 255))
save(im, "resonance_stone.png")
# hearth: glowing ember bed in a ring
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        dd = ((x - 7.5) ** 2 + (y - 7.5) ** 2) ** 0.5
        if dd > 6.5: c = (46, 44, 52)
        elif dd > 5.2: c = (170, 106, 52)
        else:
            t = 1 - dd / 5.2; c = (int(210 + 40 * t), int(110 + 90 * t), int(40 + 60 * t * t))
        n = random.randint(-8, 8); im.putpixel((x, y), (min(255, max(0, c[0] + n)), min(255, max(0, c[1] + n)), min(255, max(0, c[2] + n)), 255))
save(im, "resonance_hearth.png")
# bronze
im = Image.new("RGBA", (16, 16))
for y in range(16):
    for x in range(16):
        e = x in (0, 15) or y in (0, 15)
        c = (118, 72, 34) if e else (196, 130, 66)
        n = random.randint(-8, 8); im.putpixel((x, y), (c[0] + n, c[1] + n, c[2] + n // 2, 255))
save(im, "resonance_bronze.png")
# shards (item pictures) and the matching pedestal glints
def shard(col, hi, name):
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    pts = [(8, 1), (9, 2), (10, 4), (11, 6), (11, 9), (10, 12), (9, 14), (8, 15), (7, 14), (6, 12), (5, 9), (5, 6), (6, 4), (7, 2)]
    for y in range(16):
        for x in range(16):
            w = 1 + int(4.5 * (1 - abs(y - 8) / 8.0)) if 1 <= y <= 15 else 0
            if abs(x - 8) < w:
                lit = x < 8
                c = hi if lit else col
                edge = abs(x - 8) >= w - 1
                im.putpixel((x, y), (max(0, c[0] - (60 if edge else 0)), max(0, c[1] - (60 if edge else 0)), max(0, c[2] - (60 if edge else 0)), 255))
    for y in (4, 5): im.putpixel((7, y), (255, 255, 255, 255))
    save(im, name)
shard((255, 170, 40), (255, 230, 120), "resonance_shard_sun_fused.png")
shard((40, 200, 220), (160, 250, 255), "resonance_shard_cyan_lantern.png")
shard((70, 170, 140), (170, 235, 200), "resonance_shard_verdigris_pearl.png")
shard((110, 50, 190), (190, 130, 250), "resonance_shard_void_rift.png")
# resonance mote: a small bright spark orb
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
for y in range(16):
    for x in range(16):
        dd = ((x - 7.5) ** 2 + (y - 7.5) ** 2) ** 0.5
        if dd < 5: t = 1 - dd / 5; im.putpixel((x, y), (int(150 + 100 * t), int(210 + 45 * t), 255, 255))
        elif dd < 6.2: im.putpixel((x, y), (120, 170, 235, 255))
save(im, "resonance_mote.png")
