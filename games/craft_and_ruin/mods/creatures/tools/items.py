# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
from lib import *
import random
def canvas(): return Image.new("RGBA", (16,16), (0,0,0,0))
def P(im, pts, c):
    for x,y in pts:
        if 0 <= x < 16 and 0 <= y < 16: im.putpixel((x,y), tuple(c)+(255,) if len(c)==3 else c)
def blob(im, cx, cy, rx, ry, c, noise=0.06, seed=1, shade=True):
    r = random.Random(seed)
    for y in range(16):
        for x in range(16):
            d = ((x-cx)/rx)**2 + ((y-cy)/ry)**2
            if d <= 1:
                k = 1 + r.uniform(-noise, noise) + ((-(x-cx)-(y-cy))*0.012 if shade else 0)
                im.putpixel((x,y), mul(c, k)+(255,))
def outline(im, c=(40,30,28)):
    src = im.copy()
    for y in range(16):
        for x in range(16):
            if src.getpixel((x,y))[3] == 0:
                for dx,dy in ((1,0),(-1,0),(0,1),(0,-1)):
                    nx,ny = x+dx,y+dy
                    if 0<=nx<16 and 0<=ny<16 and src.getpixel((nx,ny))[3] > 0: im.putpixel((x,y), tuple(c)+(255,)); break
    return im
def save(im, name): outline(im).save(f"{OUT}/textures/{name}.png")

def meat(name, body, edge, bone=None, seed=1):
    im = canvas(); blob(im, 7.5, 8, 5.5, 4.2, body, seed=seed)
    blob(im, 7.5, 8, 5.2, 3.9, mul(body,1.12), noise=.04, seed=seed+1) if False else None
    for x,y in ((4,6),(5,5),(6,5),(7,5)): P(im, [(x,y)], edge)
    if bone: blob(im, 12.5, 11, 1.8, 1.8, bone, noise=.02, seed=3); P(im, [(13,12),(14,13)], mul(bone,0.9))
    save(im, name)
def icons():
    meat("creatures_raw_porkchop", (236,150,150), (250,200,200), (240,230,210), 1)
    meat("creatures_cooked_porkchop", (176,104,64), (214,150,96), (240,230,210), 2)
    meat("creatures_raw_beef", (190,50,52), (224,100,100), (240,230,210), 3)
    meat("creatures_cooked_beef", (128,66,40), (170,100,64), (240,230,210), 4)
    meat("creatures_raw_mutton", (214,100,96), (240,160,150), (240,230,210), 5)
    meat("creatures_cooked_mutton", (150,84,56), (190,120,84), (240,230,210), 6)
    meat("creatures_raw_crab", (236,120,90), (250,170,140), None, 7)
    # leather
    im = canvas(); blob(im, 7.5, 8, 5.5, 5, (150,92,56), seed=8)
    for y in range(3,13): P(im, [(7,y)] if y%2 else [(8,y)], (116,68,40))
    P(im, [(3,5),(4,4),(11,4),(12,5),(3,11),(12,11)], (0,0,0,0)); save(im, "creatures_leather")
    # feather
    im = canvas()
    for i in range(11):
        P(im, [(3+i, 12-i), (4+i, 12-i)], (238,238,240) if i % 3 else (206,210,220))
        if 2 < i < 9: P(im, [(5+i, 12-i),(3+i,11-i)], (224,226,232))
    P(im, [(2,13),(3,13),(2,12)], (150,150,160)); save(im, "creatures_feather")
    # fish
    def fish(name, c, belly, tailc, seed):
        im = canvas(); blob(im, 7, 8, 5.5, 3.2, c, seed=seed)
        blob(im, 7, 9.5, 4.5, 1.4, belly, noise=.02, seed=seed+1)
        P(im, [(12,6),(13,5),(14,4),(13,8),(14,9),(12,7),(13,6),(13,7)], tailc)
        P(im, [(3,7)], (20,20,20)); save(im, name)
    fish("creatures_raw_fish", (150,130,92), (214,200,164), (130,110,76), 1)
    fish("creatures_raw_salmon", (160,70,64), (236,176,152), (130,50,48), 3)
    fish("creatures_cooked_fish", (190,150,96), (230,200,150), (160,120,70), 5)
    # golden apple
    im = canvas(); blob(im, 7.5, 9, 5, 4.7, (240,196,40), seed=9)
    P(im, [(5,6),(6,6),(5,7)], (255,246,170)); P(im, [(8,3),(8,4),(9,2),(10,2)], (96,150,40)); P(im, [(7,4)], (110,80,40))
    save(im, "creatures_golden_apple")
    # shears
    im = canvas()
    for i in range(9):
        P(im, [(3+i, 4+i), (4+i, 4+i)], (190,196,204)); P(im, [(12-i, 4+i), (11-i, 4+i)], (160,166,174))
    P(im, [(2,13),(3,13),(2,14),(3,14),(12,13),(13,13),(12,14),(13,14)], (200,60,50)); save(im, "creatures_shears")
    # ink sac
    im = canvas(); blob(im, 7.5, 9, 4.2, 4.6, (30,34,52), seed=10); P(im, [(6,7),(5,8)], (80,90,120)); P(im, [(7,3),(8,3),(7,4),(8,4)], (60,60,70)); save(im, "creatures_ink_sac")
    # thorn shard & ray barb & arrow
    im = canvas()
    for i in range(10): P(im, [(3+i, 12-i), (4+i, 12-i)], (214,204,156)); 
    P(im, [(2,13),(3,13),(2,12)], (110,76,44)); P(im, [(11,3),(12,3),(12,4)], (150,200,90)); save(im, "creatures_thorn_shard")
    im = canvas()
    for i in range(11): P(im, [(2+i, 13-i)], (96,80,60)); P(im, [(3+i, 13-i)], (130,108,80))
    P(im, [(13,2),(14,2),(14,3)], (70,60,50)); save(im, "creatures_ray_barb")
    im = canvas()
    for i in range(11): P(im, [(3+i, 12-i)], (150,110,70))
    P(im, [(13,2),(14,1),(14,2),(13,1),(12,2),(13,3)], (206,196,150)); P(im, [(2,13),(3,13),(2,14),(3,14),(1,12),(2,12)], (240,240,240)); save(im, "creatures_thorn_arrow")
    # spawn eggs: shell colour + spots
    for sp, (a, b) in EGGS.items():
        im = canvas(); r = random.Random(hash(sp) & 0xffff)
        blob(im, 7.5, 8.5, 4.4, 5.6, a, noise=.02, seed=1)
        for _ in range(7):
            x, y = r.randrange(4,12), r.randrange(4,13)
            if im.getpixel((x,y))[3]: P(im, [(x,y),(x+1,y)], b)
        save(im, f"creatures_egg_{sp}")

EGGS = {"pig": ((240,160,170),(200,100,110)), "cow": ((246,244,240),(46,40,38)), "golden_cow": ((240,208,96),(196,134,34)),
        "sheep": ((236,236,230),(150,140,130)), "horse": ((160,92,48),(70,40,22)), "polar_bear": ((240,238,230),(150,160,170)),
        "bee": ((250,200,40),(40,30,26)), "bat": ((74,56,44),(40,30,24)), "butterfly": ((240,140,30),(30,24,24)),
        "firefly": ((60,50,40),(255,240,90)), "parrot": ((214,40,36),(40,100,220)), "frog": ((70,150,76),(220,236,210)),
        "crab": ((214,76,48),(250,200,180)), "fish": ((150,126,86),(214,200,164)), "squid": ((40,62,92),(230,230,230)),
        "dolphin": ((110,128,150),(226,232,238)), "stingray": ((150,128,92),(234,226,208)), "penguin": ((28,34,48),(240,240,240)),
        "thornling": ((88,62,40),(70,110,44)), "villager": ((140,100,70),(90,150,60))}
if __name__ == "__main__": icons()
