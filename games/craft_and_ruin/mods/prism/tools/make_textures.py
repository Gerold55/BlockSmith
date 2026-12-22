# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Prism Chasm textures (16x16 unless noted). Run: python3 make_textures.py   (Pillow). All procedural, seeded: re-running gives the same files."""
import random, math, os
from PIL import Image
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")
os.makedirs(OUT, exist_ok=True)
def mix(a, b, t): return tuple(int(a[i] * (1 - t) + b[i] * t) for i in range(3))
def mul(c, f): return tuple(max(0, min(255, int(v * f))) for v in c[:3])
def save(im, name): im.save(os.path.join(OUT, "prism_" + name + ".png"))
def tile(fn, seed=1, size=16, alpha=False):
    r = random.Random(seed); im = Image.new("RGBA", (size, size)); px = im.load()
    for y in range(size):
        for x in range(size):
            c = fn(x, y, r)
            px[x, y] = tuple(c) + ((255,) if len(c) == 3 else ())
    return im
def noisy(base, var=0.07):
    return lambda x, y, r: mul(base, 1 + r.uniform(-var, var))
def bricks(base, mortar, var=0.06, rows=4, spot=None, spot_p=0.0):
    def f(x, y, r):
        row = y // (16 // rows); off = (row % 2) * 4
        if y % (16 // rows) == 0 or (x + off) % 8 == 0: return mortar
        c = mul(base, 1 + r.uniform(-var, var))
        if spot and r.random() < spot_p: return spot
        return c
    return f
def rainbow(t, s=0.55, v=1.0):
    import colorsys
    r, g, b = colorsys.hsv_to_rgb(t % 1, s, v); return (int(r * 255), int(g * 255), int(b * 255))

# ---- stones
save(tile(lambda x, y, r: mix(mul((222, 205, 170), 1 + r.uniform(-.05, .05)), rainbow(x * 0.05 + y * 0.04, .5), 0.10) if r.random() < .9 else (200, 184, 150)), "stone")      # Prism-Stone: warm pale stone with a faint rainbow glint
save(tile(bricks((226, 214, 188), (170, 156, 128), .05)), "limestone")                                                                       # Carved Limestone (bricks)
save(tile(lambda x, y, r: (lambda c: c)(mul((208, 196, 164), 1 + r.uniform(-.04, .04)) if (y % 5) else mul((186, 172, 140), 1))), "travertine")
save(tile(lambda x, y, r: mul((236, 230, 208), 1 + r.uniform(-.03, .03))), "pearl_sand")
save(tile(lambda x, y, r: mul((238, 240, 244), 1 + r.uniform(-.03, .03)) if (x * 3 + y * 5) % 17 else (200, 204, 214)), "marble")
save(tile(lambda x, y, r: mul((46, 50, 62), 1 + r.uniform(-.1, .1)) if r.random() > .06 else (90, 100, 120)), "slate")
save(tile(lambda x, y, r: mul((54, 34, 64), 1 + r.uniform(-.12, .12)) if r.random() > .1 else (150, 90, 210)), "bio_root_stone")
save(tile(lambda x, y, r: mul((22, 14, 36), 1 + r.uniform(-.1, .1)) if r.random() > .08 else (130, 70, 220)), "void_quartz")
# Refracting Prism-Stone: translucent, colour-shifting
def refr(x, y, r):
    t = (x + y) / 32.0 + r.uniform(-.04, .04); c = rainbow(t, .35, 1.0)
    edge = x in (0, 15) or y in (0, 15)
    return c + ((235 if edge else 150 + int(40 * math.sin((x - y) / 2.0)),))
save(tile(refr, 3), "refracting")
# ---- bronze trim, gilded glass, solar glass, aqua glass
def trim(x, y, r):
    edge = min(x, y, 15 - x, 15 - y)
    if edge == 0: return (110, 62, 30)
    if edge == 1: return (214, 140, 70)
    if edge < 4: return mul((178, 104, 52), 1 + r.uniform(-.06, .06))
    return mul((150, 86, 44), 1 + r.uniform(-.05, .05)) if (x + y) % 6 else (96, 140, 130)
save(tile(trim), "bronze")
def glass(frame, fill, alpha, streak):
    def f(x, y, r):
        edge = min(x, y, 15 - x, 15 - y)
        if edge == 0: return frame + (255,)
        if edge == 1: return mul(frame, 1.25) + (240,)
        a = alpha + (60 if (x + y) % 9 == 0 else 0)
        return mix(fill, streak, 0.5 if (x - y) % 7 == 0 else 0.0) + (a,)
    return f
save(tile(glass((196, 142, 60), (200, 230, 236), 80, (255, 255, 255))), "gilded_glass")
save(tile(glass((222, 168, 60), (255, 220, 130), 120, (255, 245, 200))), "solar_glass")
save(tile(glass((70, 150, 190), (110, 200, 235), 130, (200, 240, 255))), "aqua_glass")
# ---- living things
def moss_top(x, y, r):
    c = mul((70, 170, 96), 1 + r.uniform(-.12, .12))
    if r.random() < .08: c = (120, 255, 190)
    if r.random() < .03: c = (240, 90, 200)
    return c
save(tile(moss_top), "moss")
def moss_side(x, y, r):
    if y < 4 + (x * 7 % 3): return moss_top(x, y, r)
    return mul((110, 86, 62), 1 + r.uniform(-.08, .08))
save(tile(moss_side), "moss_side")
def moss_brick(x, y, r):
    f = bricks((140, 150, 130), (86, 96, 86), .06)(x, y, r)
    if r.random() < .3: f = mix(f, (90, 220, 170), .6)
    if r.random() < .06: f = (235, 80, 200)
    return f
save(tile(moss_brick), "moss_brick")
def heart_side(x, y, r):
    c = mul((120, 72, 36), 1 + r.uniform(-.06, .06))
    if x % 5 == 2: c = mul(c, .8)
    if r.random() < .05: c = (255, 190, 70)
    return c
save(tile(heart_side), "heartwood")
def heart_top(x, y, r):
    d = math.hypot(x - 7.5, y - 7.5)
    if int(d) % 3 == 0 and d < 7: return (255, 196, 80) if int(d) == 3 else (64, 200, 190)
    return mul((130, 82, 44), 1 + r.uniform(-.05, .05))
save(tile(heart_top), "heartwood_top")
save(tile(lambda x, y, r: mul((226, 150, 40), 1 + r.uniform(-.1, .1)) + (255,) if r.random() > .07 else (255, 230, 120, 255)), "gilded_canopy")
def amber(x, y, r):
    c = mul((255, 170, 30), 0.85 + 0.3 * math.sin(x * .6 + y * .4)) ; return c + (210,)
save(tile(amber), "amber_sap")
def pod(x, y, r):
    d = math.hypot((x - 7.5) / 5, (y - 8.5) / 6.5)
    if d < 1: return mix((255, 210, 80), (255, 250, 200), 1 - d)
    return (0, 0, 0, 0)
save(tile(lambda x, y, r: pod(x, y, r) if len(pod(x, y, r)) == 3 else (0, 0, 0, 0)), "lantern_pod")
def cap(base, spot):
    def f(x, y, r):
        c = mul(base, 1 + r.uniform(-.08, .08))
        if r.random() < .08: c = spot
        return c
    return f
save(tile(cap((200, 70, 190), (255, 190, 240))), "cap_magenta")
save(tile(cap((240, 130, 40), (255, 220, 120))), "cap_orange")
save(tile(cap((60, 190, 210), (200, 255, 255))), "cap_cyan")
save(tile(lambda x, y, r: mul((196, 190, 170), 1 + r.uniform(-.06, .06)) if x % 4 else (150, 144, 126)), "stem")
# vines (cross model, alpha)
def vine(x, y, r):
    if x in (7, 8) or (x in (6, 9) and (y * 3) % 5 == 0): return (50, 140, 70, 255)
    if y % 4 == 1 and x in (5, 10): return (90, 200, 100, 255)
    if r.random() < .03 and x in (4, 11): return (255, 120, 210, 255)
    return (0, 0, 0, 0)
save(tile(vine, 5), "vine")
def roots(x, y, r):
    if (x in (7, 8)) or (x in (3, 12) and y % 3): return (90, 60, 120, 255) if r.random() > .15 else (90, 255, 230, 255)
    return (0, 0, 0, 0)
save(tile(roots, 6), "roots")
# crystals: cluster (alpha) and the item
def crystal(spec):
    def f(x, y, r):
        for (cx, w, h) in spec:
            if y >= 16 - h and abs(x - cx) <= w * (1 - max(0, (y - (16 - h))) / (h * 2.2)) + (0.5 if y > 16 - h + 2 else 0):
                t = (x + y) / 28.0
                c = rainbow(t, .45, 1.0)
                if abs(x - cx) < 0.6 and y > 16 - h + 1: c = (255, 255, 255)
                return c + (255,)
        return (0, 0, 0, 0)
    return f
save(tile(crystal([(8, 2, 13), (4, 1.5, 8), (12, 1.5, 9)])), "cluster")
def gem(x, y, r):
    d = abs(x - 7.5) / 5 + abs(y - 7.5) / 7
    if d < 1: return rainbow(((x + y) / 30.0), .45, 1.0) + (255,) if d > .15 else (255, 255, 255, 255)
    return (0, 0, 0, 0)
save(tile(gem), "sun_crystal")
save(tile(lambda x, y, r: (0, 0, 0, 0) if math.hypot(x - 7.5, y - 7.5) > 6.5 or math.hypot(x - 7.5, y - 7.5) < 2.5 else (rainbow(math.atan2(y - 7.5, x - 7.5) / 6.28, .4, 1.0) + (230,))), "focus_lens")
# the beam of sunlight (thin column)
save(tile(lambda x, y, r: (255, 246, 200, 90 + int(60 * math.sin(y * .6 + x))) if 5 <= x <= 10 else (0, 0, 0, 0)), "beam")
# lens socket / pedestal side + top
save(tile(lambda x, y, r: mul((214, 200, 170), 1 + r.uniform(-.05, .05)) if min(x, y, 15 - x, 15 - y) > 0 else (120, 104, 80)), "pedestal")
def socket_top(x, y, r):
    d = math.hypot(x - 7.5, y - 7.5)
    if d < 4.5: return rainbow(d / 5.0 + r.uniform(0, .05), .3, .9) if d > 2 else (255, 255, 255)
    return mul((214, 200, 170), 1 + r.uniform(-.04, .04))
save(tile(socket_top), "socket_top")
# water-ish items / misc
save(tile(lambda x, y, r: mul((96, 214, 206), 1 + r.uniform(-.08, .08)) + (150,)), "water_pool")
# ---- the portal: 8 frames, a swirling light pool (flat sheet), 16 x 128; charging: 6 frames 16 x 96
def portal(frames, name):
    im = Image.new("RGBA", (16, 16 * frames)); px = im.load()
    for f in range(frames):
        ph = f / frames * 2 * math.pi
        for y in range(16):
            for x in range(16):
                dx, dy = x - 7.5, y - 7.5; d = math.hypot(dx, dy); a = math.atan2(dy, dx)
                t = (a / (2 * math.pi) + d * 0.08 - f / frames) % 1
                swirl = 0.5 + 0.5 * math.sin(a * 2 + d * 0.9 - ph * 2)
                c = rainbow(t, .4 + .2 * swirl, 0.9 + .1 * swirl)
                core = max(0, 1 - d / 9.0)
                c = mix(c, (255, 252, 230), core * .7)
                px[x, f * 16 + y] = c + (int(150 + 80 * swirl),)
    im.save(os.path.join(OUT, name))
portal(8, "prism_portal.png"); portal(6, "prism_portal_charging.png")
# the aperture's sun beam block's animated picture is not needed: the beam is a model block.
print("prism textures written:", len(os.listdir(OUT)))

# ---- giant crystals (translucent, faceted, pastel) and the sun shaft (a full see-through cube of drifting light)
def crystal(base, hi):
    def f(x, y, r):
        facet = ((x * 3 + y * 5) // 8) % 3
        c = mix(base, hi, [0.15, 0.5, 0.85][facet] + r.uniform(-.06, .06))
        edge = x in (0, 15) or y in (0, 15)
        return tuple(int(v) for v in c) + ((225 if edge else 150 + facet * 25),)
    return f
save(tile(crystal((150, 110, 230), (235, 200, 255)), 11), "crystal_amethyst")
save(tile(crystal((70, 190, 215), (200, 250, 255)), 12), "crystal_aqua")
save(tile(crystal((235, 120, 190), (255, 215, 240)), 13), "crystal_rose")
def shaft(x, y, r):
    band = rainbow((y + x * .3) / 24.0, .25, 1.0)
    return band + (34 + int(18 * math.sin((y + x) * .5)),)
save(tile(shaft, 14), "shaft")

# ---- soft light (v2): beams, rays and shafts are SOFT: a bright core with a glow that fades to nothing at the edges, so a beam reads as light
# in the air and not as a glass tube. Everything here is periodic in the direction it tiles, so blocks join with no seam.
def gauss(d, w): return math.exp(-(d / w) ** 2)
def soft_beam(tier):
    # the vertical sunbeam over the portal: one picture per height tier (0 strongest, at the pool; 3 faintest, high in the sky)
    k = (1.0, 0.72, 0.46, 0.22)[tier]
    def f(x, y, r):
        d = abs(x - 7.5)
        a = 0.85 * gauss(d, 2.4) + 0.40 * gauss(d, 6.0)
        a *= 0.86 + 0.14 * math.sin(2 * math.pi * (y / 16.0) * 2 + x * 0.55)          # slow drifting streaks (repeat every 16 rows: no seam)
        core = gauss(d, 2.0)
        col = mix(rainbow(0.08 + x * 0.045, .35, 1.0), (255, 250, 225), 0.55 + 0.45 * core)
        return tuple(col) + (int(max(0, min(255, 230 * a * k))),)
    return f
for t in range(4): save(tile(soft_beam(t), 40 + t), "beam" if t == 0 else "beam%d" % t)
def soft_ray(transposed):
    # a ray of light along a block: the glow runs ACROSS the picture (rows, or columns when transposed) and pulses gently along it
    def f(x, y, r):
        a_, b_ = (x, y) if not transposed else (y, x)       # b_ = across, a_ = along
        d = abs(b_ - 7.5)
        a = 0.95 * gauss(d, 1.9) + 0.45 * gauss(d, 5.2)
        a *= 0.88 + 0.12 * math.sin(2 * math.pi * a_ / 16.0)
        core = gauss(d, 1.6)
        col = mix(rainbow(a_ / 16.0 + b_ * 0.02, .45, 1.0), (255, 246, 210), 0.5 + 0.5 * core)
        return tuple(col) + (int(max(0, min(255, 235 * a))),)
    return f
save(tile(soft_ray(False), 50), "ray"); save(tile(soft_ray(True), 51), "ray_t")
def shaft_soft(hue, seed):
    # a sun shaft wall: vertical striations (a wall of light, brighter in streaks), pastel; vertical period 16 so stacked blocks have no seam
    def f(x, y, r):
        st = 0.55 + 0.25 * math.sin(2 * math.pi * x / 16.0 * 2 + seed) + 0.2 * math.sin(2 * math.pi * x / 16.0 * 3 + seed * 2.3)
        st *= 0.9 + 0.1 * math.sin(2 * math.pi * y / 16.0 + x * 0.3)
        col = mix(rainbow(hue, .38, 1.0), (255, 250, 230), 0.45)
        return tuple(col) + (int(max(10, min(255, 62 * st))),)
    return f
SHAFT_HUES = { "": 0.12, "_rose": 0.93, "_violet": 0.76, "_blue": 0.60, "_cyan": 0.48, "_green": 0.33 }
for i, (suf, hue) in enumerate(SHAFT_HUES.items()): save(tile(shaft_soft(hue, 1.7 * i + 0.4), 60 + i), "shaft" + suf)
def pylon_crystal(x, y, r):
    facet = ((x // 4) + (y // 4)) % 3
    col = mix(rainbow(x / 22.0 + y / 40.0, .35, 1.0), (255, 252, 235), [0.35, 0.6, 0.8][facet])
    edge = x in (0, 15) or y in (0, 15)
    return tuple(mul(col, 0.8 if edge else 1.0)) + (255,)
save(tile(pylon_crystal, 70), "pylon_crystal")

# the skylight plug: clear glass-like pane with a faint pastel sparkle; light passes, nothing else does
save(tile(lambda x, y, r: tuple(rainbow(r.random(), .3, 1.0)) + ((70,) if r.random() < .06 else (6,))), "skylight")

# ---- the Gilded Orchard's second canopy (cyan), dark striped bark with glowing cracks
save(tile(lambda x, y, r: mul((24, 150, 150), 1 + r.uniform(-.12, .12)) + (255,) if r.random() > .09 else (110, 230, 215, 255), 21), "cyan_canopy")
def bark(x, y, r):
    c = mul((62, 40, 28), 0.75 + 0.5 * ((x * 5 + (x // 3)) % 4) / 3.0 + r.uniform(-.05, .05))
    if x % 5 == 2 and (y * 3 + x) % 11 < 3: return (240, 170, 50)          # a glowing amber crack
    return c
save(tile(bark, 22), "dark_bark")
def bark_top(x, y, r):
    d = max(abs(x - 7.5), abs(y - 7.5))
    return mul((120, 80, 44), 0.8 + 0.2 * (int(d) % 2)) if d < 7 else (50, 32, 22)
save(tile(bark_top, 23), "dark_bark_top")

# ---- v4: stained-glass lens panes and purple foliage (the ceiling lenses; the third tree colour of the concept art)
save(tile(lambda x, y, r: mul((150, 40, 190), 1 + r.uniform(-.12, .12)) + (255,) if r.random() > .09 else (230, 130, 250, 255), 24), "violet_canopy")
def stained(fill, glow):
    def f(x, y, r):
        lead = (x in (0, 15)) or (y in (0, 15)) or (x == 7 and y > 1 and y < 14 and False)
        if lead: return (92, 66, 34, 255)                       # bronze/lead came round each pane
        d = math.hypot(x - 7.5, y - 7.5) / 10.6
        c = mix(glow, fill, min(1.0, d * 1.05))                # brighter in the middle of every pane, like light through glass
        c = mul(c, 1 + r.uniform(-.05, .05) + (0.1 if (x + y) % 6 == 0 else 0))
        return c + (255,)
    return f
for hue, fill, glow in [("rose", (225, 70, 150), (255, 190, 220)), ("violet", (130, 70, 220), (215, 180, 255)),
                        ("blue", (50, 120, 230), (170, 215, 255)), ("cyan", (40, 200, 195), (190, 255, 245)),
                        ("green", (70, 200, 110), (200, 255, 200)), ("gold", (235, 170, 40), (255, 240, 170))]:
    save(tile(stained(fill, glow), 30), "lens_" + hue)

# ---- v4: the cascade (the white-blue curtain of the waterfalls that pour off the floating islands)
def cascade(x, y, r):
    streak = (math.sin(x * 2.1) + math.sin(x * 5.3 + 1.7) * 0.6) * 0.5
    v = 0.5 + 0.35 * streak + 0.12 * math.sin(y * 1.3 + x * 0.9)
    base = mix((170, 225, 242), (250, 254, 255), max(0.0, min(1.0, v)))
    return base + (int(215 + 40 * max(0.0, min(1.0, v))),)
save(tile(cascade, 40), "cascade")
