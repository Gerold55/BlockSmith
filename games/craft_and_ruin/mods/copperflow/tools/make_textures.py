#!/usr/bin/env python3
# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
"""Draws every Copperflow texture (16x16 PNG) into ../textures. Run:  python3 make_textures.py
Palette: copper (orange-brown), verdigris (green patina) for 'on', dark slate for bodies. 16 channel colours."""
import os
from PIL import Image, ImageDraw
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "textures")
os.makedirs(OUT, exist_ok=True)
COPPER = (196, 112, 62); COPPER_D = (140, 76, 40); COPPER_L = (232, 156, 98)
SLATE = (58, 62, 70); SLATE_D = (40, 43, 50); SLATE_L = (82, 88, 98)
GLOW = (120, 240, 200); GLOW_D = (40, 150, 120)
CH = [(230,60,60),(240,140,40),(240,210,50),(150,220,60),(60,200,80),(50,200,170),(60,200,230),(60,130,240),
      (90,80,240),(160,80,230),(220,80,220),(240,100,170),(250,250,250),(180,180,180),(110,110,110),(150,100,60)]
def img(fill=(0,0,0,0)): return Image.new("RGBA", (16, 16), fill)
def save(im, name): im.save(os.path.join(OUT, "copperflow_%s.png" % name))
def lerp(a, b, t): return tuple(int(a[i] + (b[i]-a[i])*t) for i in range(3))
def border(d, c, w=1):
    for i in range(w): d.rectangle([i, i, 15-i, 15-i], outline=c)

# dust: the engine draws a dot plus one arm towards every joined neighbour (like redstone), so the texture is a plain strip of colour:
# dull copper at power 0, brighter and greener as the power rises, with a lighter middle line
for L in range(16):
    im = img(); d = ImageDraw.Draw(im)
    col = lerp((100, 66, 44), (120, 255, 210), L/15.0) if L else (110, 74, 50)
    d.rectangle([0, 0, 15, 15], fill=col + (255,))
    d.rectangle([7, 0, 8, 15], fill=lerp(col, (255, 255, 255), 0.22) + (255,))
    save(im, "dust_%d" % L)
# stone-ish fallback block texture
im = img(SLATE_D + (255,)); d = ImageDraw.Draw(im); border(d, SLATE); save(im, "base")
# switch
for st in ("off", "on"):
    im = img(); d = ImageDraw.Draw(im)
    d.rectangle([2, 2, 13, 13], fill=SLATE + (255,), outline=SLATE_D)
    d.rectangle([7, 4, 8, 11], fill=(COPPER_L if st == "on" else COPPER_D))
    d.ellipse([6, 3 if st == "on" else 9, 9, 6 if st == "on" else 12], fill=GLOW if st == "on" else COPPER)
    save(im, "switch_" + st)
# button
for st in ("off", "on"):
    im = img(); d = ImageDraw.Draw(im); d.rectangle([3, 3, 12, 12], fill=(COPPER if st == "off" else COPPER_L) + (255,), outline=COPPER_D)
    if st == "on": d.rectangle([5, 5, 10, 10], fill=GLOW)
    save(im, "button_" + st)
save(img(SLATE + (255,)), "switch_base")
# torch
for st in ("on", "off"):
    im = img(); d = ImageDraw.Draw(im)
    d.rectangle([7, 5, 8, 15], fill=COPPER_D + (255,))
    d.rectangle([6, 1, 9, 5], fill=(GLOW if st == "on" else SLATE_L) + (255,))
    save(im, "torch_" + st)
# lamp (cube): copper frame around a cloudy glass pane
for st in ("off", "on"):
    im = img((GLOW if st == "on" else SLATE_D) + (255,)); d = ImageDraw.Draw(im)
    border(d, COPPER, 2); d.line([8, 2, 8, 13], fill=COPPER_D); d.line([2, 8, 13, 8], fill=COPPER_D)
    if st == "on":
        for p in ((4,4),(11,4),(4,11),(11,11)): d.rectangle([p[0], p[1], p[0]+1, p[1]+1], fill=(255,255,255))
    save(im, "lamp_" + st)
# relay / inverter tops and side
def gate_top(name, col, arrow):
    for st in ("off", "on"):
        im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, SLATE_L)
        d.rectangle([6, 3, 9, 12], fill=(col if st == "on" else COPPER_D) + (255,))
        d.polygon([(8, 1), (5, 5), (11, 5)] if arrow else [(8, 1), (6, 3), (10, 3)], fill=(GLOW if st == "on" else COPPER) + (255,))
        save(im, "%s_%s" % (name, st))
gate_top("relay", GLOW, True); gate_top("inverter", (255, 190, 80), True); gate_top("booster", (110, 235, 200), True)
save(img(SLATE + (255,)), "relay_side")
# relay coil: copper windings, verdigris glow while the relay is on
for st in ("off", "on"):
    im = img(COPPER_D + (255,)); d = ImageDraw.Draw(im)
    for y in range(1, 16, 3): d.line([0, y, 15, y], fill=(GLOW if st == "on" else COPPER_L) + (255,)); d.line([0, y+1, 15, y+1], fill=(GLOW_D if st == "on" else COPPER) + (255,))
    save(im, "relay_coil_" + st)
# resonance (observer): front with an eye, back with a lamp, side
im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D); d.ellipse([4, 5, 11, 10], fill=(230, 230, 230), outline=COPPER); d.ellipse([6, 6, 9, 9], fill=(30, 30, 40)); save(im, "resonance_front")
for st in ("off", "on"):
    im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D); d.ellipse([5, 5, 10, 10], fill=(GLOW if st == "on" else SLATE_D)); save(im, "resonance_back_" + st)
im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D); save(im, "resonance_side")
# actuators
im = img(COPPER_D + (255,)); d = ImageDraw.Draw(im); border(d, COPPER); d.rectangle([4, 4, 11, 11], outline=COPPER_L); save(im, "actuator_front")
im2 = im.copy(); d = ImageDraw.Draw(im2)
for x in range(4, 12, 2):
    for y in range(4, 12, 2): d.point((x, y), fill=GLOW_D)
save(im2, "gripper_front")
im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, SLATE_L); d.line([0, 4, 15, 4], fill=COPPER); d.line([0, 11, 15, 11], fill=COPPER); save(im, "actuator_side")
im = img(SLATE_D + (255,)); d = ImageDraw.Draw(im); border(d, SLATE); save(im, "actuator_back")
save(img(SLATE_D + (255,)), "actuator_inner")
im = img(COPPER_D + (255,)); d = ImageDraw.Draw(im); d.line([0, 8, 15, 8], fill=COPPER_L); save(im, "actuator_shaft")
# pressure plate
for st in ("off", "on"):
    im = img(); d = ImageDraw.Draw(im); d.rectangle([1, 1, 14, 14], fill=(COPPER if st == "off" else COPPER_D) + (255,), outline=COPPER_L)
    d.rectangle([5, 5, 10, 10], outline=GLOW if st == "on" else COPPER_D); save(im, "plate_" + st)
# sensors (cubes): proximity eye, and door sensor
for name, col in (("sensor", (90, 170, 255)), ("doorsense", (255, 190, 80))):
    for st in ("off", "on"):
        im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D, 2)
        d.ellipse([4, 4, 11, 11], fill=(col if st == "on" else SLATE_D) + (255,), outline=COPPER)
        if name == "doorsense": d.line([4, 8, 11, 8], fill=COPPER_L)
        save(im, "%s_%s" % (name, st))
# charged block: a copper block with glowing seams
im = img(COPPER + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D); d.line([0, 8, 15, 8], fill=GLOW); d.line([8, 0, 8, 15], fill=GLOW); save(im, "charged")
# wireless parts: channel colours
for ch in range(1, 17):
    c = CH[ch - 1]
    for st in ("off", "on"):
        # transmitter / receiver: a slate pad with an antenna cap in the channel colour
        for kind in ("tx", "rx"):
            im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D)
            d.rectangle([5, 5, 10, 10], fill=(c if st == "on" else lerp(c, SLATE, 0.6)) + (255,), outline=COPPER_L)
            if kind == "tx": d.line([8, 1, 8, 4], fill=COPPER_L); d.line([8, 11, 8, 14], fill=COPPER_L)
            else: d.line([1, 8, 4, 8], fill=COPPER_L); d.line([11, 8, 14, 8], fill=COPPER_L)
            save(im, "%s_%d_%s" % (kind, ch, st))
        # wireless lamp (cube): frame in the channel colour
        base = lerp(c, (255, 255, 255), 0.55) if st == "on" else lerp(c, SLATE_D, 0.75)
        im = img(base + (255,)); d = ImageDraw.Draw(im); border(d, c if st == "on" else lerp(c, SLATE_D, 0.4), 2)
        d.rectangle([6, 6, 9, 9], fill=(255, 255, 255) if st == "on" else SLATE_D)
        save(im, "lantern_%d_%s" % (ch, st))

# ---- Stage 1 lineup additions -------------------------------------------------------------------------------------------------
# copper conduit: a thick copper pipe (dot + arms like dust, but wider and taller); greener as power rises (0..15)
for L in range(16):
    im = img(); d = ImageDraw.Draw(im)
    col = lerp(COPPER_D, (120, 255, 210), L/15.0) if L else COPPER_D
    d.rectangle([0, 0, 15, 15], fill=col + (255,))
    d.rectangle([0, 0, 15, 2], fill=lerp(col, (255, 255, 255), 0.3) + (255,)); d.rectangle([0, 13, 15, 15], fill=lerp(col, (0, 0, 0), 0.25) + (255,))
    d.point((7, 7), fill=(255, 230, 190, 255)); d.point((8, 8), fill=(255, 230, 190, 255))
    save(im, "conduit_%d" % L)
# analyzer: two input marks and a bar; lit when it outputs
for m, c in (("c", (120, 200, 255)), ("s", (255, 160, 90))):
    for lvl in ("0", "1"):
        im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, SLATE_L)
        d.rectangle([2, 7, 5, 8], fill=COPPER); d.rectangle([10, 7, 13, 8], fill=COPPER); d.rectangle([7, 9, 8, 14], fill=COPPER_D)
        d.rectangle([6, 2, 9, 5], fill=(c if lvl == "1" else SLATE_D) + (255,), outline=COPPER_L)
        if m == "s": d.rectangle([6, 3, 9, 4], fill=SLATE_D + (255,) if lvl == "0" else (255, 255, 255, 255))
        save(im, "analyzer_%s_%s" % (m, lvl))
# router: arrows to front/left/right; the selected output is bright in rotate mode, all bright in split mode
for mode in (1, 2):
    for sel in range(3):
        for st in ("off", "on"):
            im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, SLATE_L)
            d.rectangle([7, 8, 8, 15], fill=COPPER_D + (255,))
            bright = GLOW if st == "on" else COPPER
            def arm(i): return bright if (mode == 1 or i == sel) else SLATE_L
            d.polygon([(8, 1), (5, 6), (11, 6)], fill=arm(0) + (255,))
            d.polygon([(1, 8), (6, 5), (6, 11)], fill=arm(1) + (255,))
            d.polygon([(14, 8), (10, 5), (10, 11)], fill=arm(2) + (255,))
            save(im, "router_%d_%d_%s" % (mode, sel, st))
# signal plate (latch), tripline hook, echo sensor
for st in ("off", "on"):
    im = img(); d = ImageDraw.Draw(im); d.rectangle([1, 1, 14, 14], fill=(COPPER_D if st == "off" else COPPER) + (255,), outline=COPPER_L)
    d.polygon([(8, 3), (13, 8), (8, 13), (3, 8)], outline=(GLOW if st == "on" else COPPER_D), fill=(GLOW_D if st == "on" else SLATE_D) + (255,)); save(im, "signalplate_" + st)
    im = img(); d = ImageDraw.Draw(im); d.rectangle([6, 0, 9, 15], fill=COPPER + (255,)); d.rectangle([3, 6, 12, 9], fill=COPPER_L + (255,))
    d.ellipse([6, 6, 9, 9], fill=(GLOW if st == "on" else SLATE_D) + (255,)); save(im, "tripline_" + st)
    im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D, 2)
    for r, a in ((2, 1), (4, 0.7), (6, 0.4)):
        d.arc([8 - r, 8 - r, 8 + r, 8 + r], 200, 340, fill=(lerp(SLATE_L, GLOW, a) if st == "on" else SLATE_L) + (255,))
    d.rectangle([7, 9, 8, 12], fill=COPPER_L + (255,)); save(im, "echo_" + st)
# heavy actuator: thicker plates and bolts; rotary actuator: a ring of arrows
im = img(COPPER_D + (255,)); d = ImageDraw.Draw(im); border(d, SLATE_D, 2); d.rectangle([4, 4, 11, 11], fill=SLATE + (255,), outline=COPPER_L)
for p in ((2, 2), (13, 2), (2, 13), (13, 13)): d.rectangle([p[0], p[1], p[0] + 1, p[1] + 1], fill=COPPER_L + (255,))
save(im, "heavy_front")
im = img(SLATE_D + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D, 2); d.line([0, 8, 15, 8], fill=COPPER); save(im, "heavy_side")
for st in ("off", "on"):
    im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D)
    d.ellipse([3, 3, 12, 12], outline=(GLOW if st == "on" else COPPER) + (255,)); d.ellipse([6, 6, 9, 9], fill=COPPER_L + (255,))
    d.polygon([(11, 2), (14, 5), (10, 5)] if st == "off" else [(13, 8), (10, 6), (10, 10)], fill=(GLOW if st == "on" else COPPER) + (255,))
    save(im, "rotary_front_" + st)
im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_D); d.arc([3, 3, 12, 12], 30, 300, fill=COPPER); save(im, "rotary_side")
# beacon lamp (slow flash) and warning lamp (fast, red)
for k, lit, dim, off in (("beacon", (255, 230, 140), (150, 120, 60), SLATE_D), ("warning", (255, 70, 60), (140, 40, 36), SLATE_D)):
    for st, c in (("lit", lit), ("dim", dim), ("off", off)):
        im = img(c + (255,)); d = ImageDraw.Draw(im); border(d, COPPER, 2)
        if k == "beacon": d.rectangle([6, 3, 9, 12], fill=lerp(c, (255, 255, 255), 0.4 if st == "lit" else 0) + (255,)); d.rectangle([3, 6, 12, 9], fill=lerp(c, (255, 255, 255), 0.4 if st == "lit" else 0) + (255,))
        else:
            d.polygon([(8, 3), (13, 12), (3, 12)], fill=lerp(c, (255, 255, 255), 0.35 if st == "lit" else 0) + (255,)); d.rectangle([7, 6, 8, 9], fill=SLATE_D + (255,)); d.point((7, 10), fill=SLATE_D + (255,)); d.point((8, 10), fill=SLATE_D + (255,))
        save(im, "%s_%s" % (k, st))
# hand controller (item icon): a copper handset with an antenna
im = img(); d = ImageDraw.Draw(im); d.rectangle([5, 5, 10, 14], fill=COPPER + (255,), outline=COPPER_D); d.rectangle([6, 7, 9, 9], fill=GLOW_D + (255,))
d.rectangle([6, 11, 6, 11], fill=COPPER_L + (255,)); d.rectangle([9, 11, 9, 11], fill=COPPER_L + (255,)); d.line([8, 1, 8, 5], fill=COPPER_L + (255,)); d.point((8, 0), fill=GLOW + (255,))
save(im, "hand_controller")

print("textures:", len(os.listdir(OUT)))

# ---- note block: a slate cube banded with copper, a glowing music note on top (lit green when it has just sounded) -----------------
def note_tex(on):
    top = img(); d = ImageDraw.Draw(top)
    d.rectangle([0, 0, 15, 15], fill=SLATE + (255,)); border(d, COPPER_D, 1); border(d, COPPER, 1) if False else None
    d.rectangle([1, 1, 14, 14], outline=COPPER + (255,))
    c = GLOW if on else COPPER_L
    d.ellipse([4, 9, 8, 13], fill=c + (255,)); d.rectangle([8, 3, 9, 11], fill=c + (255,)); d.polygon([(9, 3), (13, 5), (13, 7), (9, 6)], fill=c + (255,))
    return top
save(note_tex(False), "note_off"); save(note_tex(True), "note_on")

# ---- later stages: wireless extensions ---------------------------------------------------------------------------------------
# Dimensional Beacon (cross-dimension sender), Rift Receiver (cross-dimension receiver), World Signal Nexus (unlimited-range sender):
# each a pad with a channel-coloured gem; the mark in the middle tells them apart
RIFT = (170, 90, 240)
for ch in range(1, 17):
    c = CH[ch - 1]
    for st in ("off", "on"):
        gem = (c if st == "on" else lerp(c, SLATE, 0.6)) + (255,)
        im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, RIFT, 1)
        d.polygon([(8, 2), (13, 8), (8, 13), (3, 8)], fill=gem, outline=COPPER_L)          # a diamond: it sends through the rift
        save(im, "dimbeacon_%d_%s" % (ch, st))
        im = img(SLATE + (255,)); d = ImageDraw.Draw(im); border(d, RIFT, 1)
        d.ellipse([3, 3, 12, 12], outline=COPPER_L, fill=SLATE_D + (255,))
        d.ellipse([5, 5, 10, 10], fill=gem)                                               # a ring with a gem: the rift it listens to
        save(im, "rift_%d_%s" % (ch, st))
        im = img(COPPER_D + (255,)); d = ImageDraw.Draw(im); border(d, COPPER_L, 1)
        d.rectangle([4, 4, 11, 11], fill=SLATE_D + (255,), outline=COPPER_L)
        d.rectangle([6, 6, 9, 9], fill=gem)
        d.line([0, 8, 3, 8], fill=gem); d.line([12, 8, 15, 8], fill=gem); d.line([8, 0, 8, 3], fill=gem); d.line([8, 12, 8, 15], fill=gem)
        save(im, "nexus_%d_%s" % (ch, st))
# Relay Tower: a copper lattice
im = img(SLATE_D + (255,)); d = ImageDraw.Draw(im); border(d, COPPER, 1)
for i in range(0, 16, 4): d.line([0, i, 15, i + 3], fill=COPPER_L); d.line([15, i, 0, i + 3], fill=COPPER_D)
save(im, "tower")
# Resonance Crystal: pale cyan facets
im = img((90, 200, 220, 255)); d = ImageDraw.Draw(im)
for i in range(0, 16, 3): d.line([i, 0, 15, 15 - i], fill=(170, 240, 250, 255)); d.line([0, i, 15 - i, 15], fill=(50, 140, 170, 255))
border(d, (40, 110, 140)); save(im, "crystal")
# Ancient Network Core: dark stone with a glowing eye
im = img((46, 40, 58, 255)); d = ImageDraw.Draw(im); border(d, RIFT, 1)
d.ellipse([3, 3, 12, 12], outline=GLOW, fill=(20, 16, 30, 255)); d.ellipse([6, 6, 9, 9], fill=GLOW)
for x, y in ((1, 1), (14, 1), (1, 14), (14, 14)): d.point((x, y), fill=COPPER_L)
save(im, "netcore")

# hand controllers 2..16: the same handset with its channel colour on the screen and antenna tip
for ch in range(2, 17):
    c = CH[ch - 1]
    im = img(); d = ImageDraw.Draw(im); d.rectangle([5, 5, 10, 14], fill=COPPER + (255,), outline=COPPER_D); d.rectangle([6, 7, 9, 9], fill=c + (255,))
    d.rectangle([6, 11, 6, 11], fill=COPPER_L + (255,)); d.rectangle([9, 11, 9, 11], fill=COPPER_L + (255,)); d.line([8, 1, 8, 5], fill=COPPER_L + (255,)); d.point((8, 0), fill=c + (255,))
    save(im, "hand_controller_%d" % ch)

# ---- machines ----------------------------------------------------------------------------------------------------------------------
def tex(name, fn):
    im = img(SLATE + (255,)); d = ImageDraw.Draw(im); fn(im, d); save(im, name)
def pipe(im, d):
    d.rectangle([0, 0, 15, 15], fill=COPPER + (255,)); border(d, COPPER_D); d.line([2, 5, 13, 5], fill=COPPER_L); d.line([2, 10, 13, 10], fill=COPPER_D)
tex("pipe", pipe)
for st, c in (("open", GLOW), ("shut", SLATE_L)):
    def intake(im, d, c=c, st=st):
        border(d, COPPER_D, 2); d.polygon([(3, 3), (12, 3), (8, 12)], fill=(20, 20, 26, 255), outline=COPPER_L)
        d.rectangle([7, 12, 8, 14], fill=c + (255,))
    tex("intake_" + st, intake)
tex("sorter_front", lambda im, d: (border(d, COPPER_D, 2), d.polygon([(8, 2), (13, 8), (10, 8), (10, 13), (6, 13), (6, 8), (3, 8)], fill=GLOW + (255,))))
tex("sorter_side", lambda im, d: (border(d, COPPER_D, 1), d.line([3, 8, 12, 8], fill=COPPER_L)))
tex("sorter_back", lambda im, d: (border(d, COPPER_D, 2), d.ellipse([4, 4, 11, 11], outline=COPPER_L, fill=SLATE_D + (255,))))
def belt_top(im, d):
    d.rectangle([0, 0, 15, 15], fill=(36, 38, 44, 255))
    for y in (2, 7, 12): d.polygon([(8, y), (12, y + 3), (4, y + 3)], fill=COPPER_L + (255,))
    d.line([0, 0, 0, 15], fill=COPPER_D + (255,)); d.line([15, 0, 15, 15], fill=COPPER_D + (255,))
tex("belt_top", belt_top)
tex("belt_side", lambda im, d: (d.rectangle([0, 0, 15, 15], fill=SLATE_D + (255,)), d.line([0, 1, 15, 1], fill=COPPER_D + (255,))))
def bridge(im, d):
    d.rectangle([0, 0, 15, 15], fill=(150, 105, 62, 255))
    for y in range(0, 16, 4): d.line([0, y, 15, y], fill=(110, 76, 44, 255))
    border(d, COPPER_D)
tex("bridge", bridge)
def lift(im, d):
    d.rectangle([0, 0, 15, 15], fill=SLATE_L + (255,)); border(d, COPPER, 2); d.line([2, 2, 13, 13], fill=COPPER_L + (255,)); d.line([13, 2, 2, 13], fill=COPPER_L + (255,))
tex("lift", lift)
for st in ("off", "on"):
    c = GLOW if st == "on" else SLATE_D
    tex("drawbridge_front_" + st, lambda im, d, c=c: (border(d, COPPER_D, 2), d.rectangle([4, 7, 11, 9], fill=c + (255,)), d.rectangle([4, 10, 11, 12], fill=COPPER + (255,))))
    def elev(im, d, c=c):
        border(d, COPPER_D, 2); d.polygon([(8, 3), (12, 8), (4, 8)], fill=c + (255,)); d.polygon([(8, 13), (12, 8), (4, 8)], fill=lerp(c, SLATE, 0.5) + (255,))
    tex("elevator_" + st, elev)
    def quarry(im, d, c=c):
        border(d, COPPER_D, 2); d.ellipse([3, 3, 12, 12], fill=(20, 20, 26, 255), outline=COPPER_L); d.polygon([(8, 14), (5, 7), (11, 7)], fill=c + (255,))
    tex("quarry_" + st, quarry)
tex("drawbridge_side", lambda im, d: (border(d, COPPER_D, 1), d.line([2, 4, 13, 4], fill=COPPER_L), d.line([2, 11, 13, 11], fill=COPPER_L)))

# ---- logistics: funnel (hopper), dropper, dispenser ---------------------------------------------------------------------------------
def funnel_top(im, d):
    d.rectangle([0, 0, 15, 15], fill=COPPER + (255,)); border(d, COPPER_D, 1)
    d.rectangle([3, 3, 12, 12], fill=(24, 24, 30, 255), outline=COPPER_L); d.rectangle([5, 5, 10, 10], fill=(12, 12, 16, 255))
tex("funnel_top", funnel_top)
def funnel_side(im, d):
    d.rectangle([0, 0, 15, 15], fill=COPPER + (255,)); border(d, COPPER_D, 1); d.line([1, 4, 14, 4], fill=COPPER_L); d.line([1, 11, 14, 11], fill=COPPER_D)
    for p in ((2, 2), (13, 2), (2, 13), (13, 13)): d.point(p, fill=COPPER_L + (255,))
tex("funnel_side", funnel_side)
tex("funnel_spout", lambda im, d: (d.rectangle([0, 0, 15, 15], fill=COPPER_D + (255,)), border(d, SLATE_D, 1), d.line([3, 8, 12, 8], fill=COPPER_L + (255,))))
def machine_side(im, d):
    d.rectangle([0, 0, 15, 15], fill=SLATE + (255,)); border(d, SLATE_L, 1); border(d, SLATE_D, 1)
    for p in ((3, 3), (12, 3), (3, 12), (12, 12)): d.rectangle([p[0], p[1], p[0], p[1]], fill=COPPER + (255,))
tex("machine_side", machine_side)
def dropper_front(on):
    def f(im, d):
        d.rectangle([0, 0, 15, 15], fill=SLATE + (255,)); border(d, COPPER_D, 2)
        d.rectangle([5, 5, 10, 10], fill=(12, 12, 16, 255), outline=COPPER_L)
        d.rectangle([7, 7, 8, 8], fill=(GLOW if on else SLATE_L) + (255,))
    return f
def dispenser_front(on):
    def f(im, d):
        d.rectangle([0, 0, 15, 15], fill=SLATE + (255,)); border(d, COPPER_D, 2)
        d.polygon([(3, 3), (12, 3), (8, 7)], fill=COPPER_L + (255,)); d.polygon([(3, 12), (12, 12), (8, 8)], fill=COPPER_L + (255,))
        d.ellipse([6, 6, 9, 9], fill=(GLOW if on else (12, 12, 16)) + (255,), outline=COPPER_D)
    return f
for st in ("off", "on"):
    tex("dropper_front_" + st, dropper_front(st == "on"))
    tex("dispenser_front_" + st, dispenser_front(st == "on"))
