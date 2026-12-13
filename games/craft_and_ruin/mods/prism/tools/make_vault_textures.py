# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Sunken Prism Vault textures (16x16). Run: python3 make_vault_textures.py   (Pillow). Procedural and seeded: same files every run."""
import random, math, os
from PIL import Image
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")
os.makedirs(OUT, exist_ok=True)
def mul(c, f): return tuple(max(0, min(255, int(v * f))) for v in c[:3])
def tile(fn, seed=1, size=16):
    r = random.Random(seed); im = Image.new("RGBA", (size, size)); px = im.load()
    for y in range(size):
        for x in range(size):
            c = fn(x, y, r); px[x, y] = tuple(c) + ((255,) if len(c) == 3 else ())
    return im
def save(im, name): im.save(os.path.join(OUT, "prism_" + name + ".png"))
BRONZE = (176, 122, 58); LIME = (214, 200, 160); GLOW = (255, 236, 150)
# the ray: a warm soft beam, bright core, translucent edges
save(tile(lambda x, y, r: (255, 240, 170, 200) if 6 <= x <= 9 else ((255, 220, 120, 110) if 4 <= x <= 11 else (255, 200, 90, 40))), "ray")
# mirror: polished silver-cyan glass in a bronze rim
def mirror(x, y, r):
    if x in (0, 15) or y in (0, 15): return mul(BRONZE, 1 + r.uniform(-.08, .08))
    g = 190 + int(45 * math.sin((x + y) * .5)); return (g - 40, g, 255, 235)
save(tile(mirror, 2), "mirror")
# sun lens (the ray source): bronze ring around a glowing gold lens
def sun(x, y, r):
    d = math.hypot(x - 7.5, y - 7.5)
    if d < 3.5: return GLOW
    if d < 6.5: return mul(BRONZE, 1 + r.uniform(-.1, .1))
    return mul(LIME, .6 + r.uniform(-.05, .05))
save(tile(sun, 3), "sun_lens")
# splitter: a clear prism with a rainbow edge
def split(x, y, r):
    import colorsys
    if abs(x - 7.5) + abs(y - 7.5) < 7:
        rr, g, b = colorsys.hsv_to_rgb(((x + y) % 16) / 16, .45, 1.0); return (int(rr * 255), int(g * 255), int(b * 255), 215)
    return mul(BRONZE, 1 + r.uniform(-.08, .08))
save(tile(split, 4), "splitter")
# seal (ray receiver): carved limestone with an eye; off = dull, on = golden
def seal(on):
    def f(x, y, r):
        d = math.hypot(x - 7.5, y - 7.5)
        if d < 3: return GLOW if on else (70, 64, 50)
        if d < 5: return mul(BRONZE, 1.1 if on else .7)
        return mul(LIME, .8 + r.uniform(-.06, .06))
    return f
save(tile(seal(False), 5), "seal_off"); save(tile(seal(True), 5), "seal_on")
# vault gate: heavy slab with a rune column
def gate(x, y, r):
    if x in (7, 8) and 2 <= y <= 13: return mul(GLOW, .75 + .1 * ((y // 2) % 2))
    return mul((120, 112, 96), 1 + r.uniform(-.09, .09)) if (y % 5) else (60, 56, 46)
save(tile(gate, 6), "vault_gate")
# items
def item(fn, name, seed):
    im = Image.new("RGBA", (16, 16)); px = im.load(); r = random.Random(seed)
    for y in range(16):
        for x in range(16):
            c = fn(x, y, r)
            if c: px[x, y] = tuple(c) + ((255,) if len(c) == 3 else ())
    save(im, name)
item(lambda x, y, r: (mul(BRONZE, 1 + r.uniform(-.15, .15)) if 3 < math.hypot(x - 7.5, y - 7.5) < 7 and (math.hypot(x - 7.5, y - 7.5) > 5 or (math.atan2(y - 7.5, x - 7.5) * 4 % 6.28) < 3.1) else ((60, 40, 20) if math.hypot(x - 7.5, y - 7.5) < 2 else None)), "ancient_gear", 7)
item(lambda x, y, r: mul(LIME, .9 + r.uniform(-.06, .06)) if 2 <= x <= 13 and 5 <= y <= 11 and (x + (y % 2) * 3) % 6 else (mul(LIME, .5) if 2 <= x <= 13 and 5 <= y <= 11 else None), "limestone_brick", 8)
item(lambda x, y, r: ((90, 140, 200) if (3 <= x <= 12 and 2 <= y <= 13 and (x in (3, 12) or y in (2, 13) or (x + y) % 5 == 0)) else ((40, 70, 120) if 3 <= x <= 12 and 2 <= y <= 13 else None)), "runic_blueprint", 9)
# the golem: Vault Watcher skin 64x64 would need the model's uv map; a flat 16x16 limestone/bronze skin with glowing eyes is used
def watcher(x, y, r):
    pass
    if (x + y) % 7 == 0: return mul(BRONZE, 1 + r.uniform(-.1, .1))
    return mul((150, 140, 112), 1 + r.uniform(-.12, .12))
save(tile(watcher, 10), "watcher")
