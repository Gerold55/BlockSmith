# Textures for the saltpeter and sulfur flats (core_blocks): two crusts, two ores, two items. Deterministic.
import random, os
from PIL import Image
OUT = "textures"
def rnd(seed): return random.Random(seed)
def crust(name, base, light, dark, spot, seed):
    r = rnd(seed); im = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16):
            v = r.random()
            c = light if v > 0.82 else dark if v < 0.2 else base
            if r.random() < 0.05: c = spot
            im.putpixel((x, y), c + (255,))
    im.save(f"{OUT}/{name}.png")
def stone(seed):
    r = rnd(seed); im = Image.new("RGBA", (16, 16))
    for y in range(16):
        for x in range(16):
            g = 118 + int(r.random() * 26) - 13
            im.putpixel((x, y), (g, g, g + 2, 255))
    return im
def ore(name, cols, seed, count):
    r = rnd(seed); im = stone(seed + 1)
    for _ in range(count):
        cx, cy = r.randrange(1, 15), r.randrange(1, 15)
        for dx, dy in [(0, 0), (1, 0), (0, 1), (-1, 0), (0, -1)]:
            if r.random() < 0.75 and 0 <= cx + dx < 16 and 0 <= cy + dy < 16:
                im.putpixel((cx + dx, cy + dy), r.choice(cols) + (255,))
    im.save(f"{OUT}/{name}.png")
SULF = [(235, 215, 50), (250, 240, 110), (200, 175, 30)]
SALT = [(240, 240, 235), (210, 215, 225), (255, 255, 255)]
crust("sulfur_crust", (225, 205, 55), (250, 238, 120), (185, 160, 30), (230, 140, 40), 11)
crust("saltpeter_crust", (222, 222, 214), (250, 250, 248), (176, 186, 198), (150, 170, 190), 12)
ore("sulfur_ore", SULF, 21, 9)
ore("saltpeter_ore", SALT, 22, 9)
def item(name, cols, seed, lumps):
    r = rnd(seed); im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    for _ in range(lumps):
        cx, cy = r.randrange(4, 12), r.randrange(6, 13)
        for dx, dy in [(0, 0), (1, 0), (0, 1), (1, 1), (-1, 0)]:
            im.putpixel((cx + dx, cy + dy), r.choice(cols) + (255,))
    im.save(f"{OUT}/{name}.png")
item("sulfur", SULF, 31, 6)
item("saltpeter", SALT, 32, 9)
