# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
from lib import *
from land import eyes
from small import stripes

def tail_wave(names, amp, T=0.9, axis=1, phase=0.35):
    d = {}
    for i, n in enumerate(names):
        a = amp*(1+i*0.4)
        k = [0,0,0]; k1 = [0,0,0]; k2 = [0,0,0]
        k1[axis] = a; k2[axis] = -a
        d[n] = rot([(0,k1),(T/2,k2),(T,k1)])
    return d

# ---------- fish: cod, salmon, tropical (clownfish), pufferless
FISH = {"cod": ((150,126,86),(214,200,164),(110,92,60)), "salmon": ((150,60,56),(232,170,150),(120,40,40)),
        "clownfish": ((240,110,20),(250,140,50),(250,250,250)), "tang": ((40,90,210),(60,120,235),(250,220,40))}
def make_fish():
    for i,(nm,(c,belly,acc)) in enumerate(FISH.items()):
        m = Model("fish", 64)
        m.bone("root"); m.bone("body", "root", (0, 2.5, 0))
        def bp(f,x,y,w,h,c=c,belly=belly,acc=acc,nm=nm):
            col = belly if (f=="down" or (f in ("east","west") and y >= h-2)) else c
            if nm == "clownfish" and f in ("east","west","up","down") and x % 5 in (1,2): col = acc
            if nm == "tang" and f in ("east","west") and y in (1,2) and x > 1: col = acc
            return mul(col, 1+((x*7+y*3)%5-2)*0.02)
        m.cube("body", (-1, 0, -3), (2,5,8), bp)
        m.cube("body", (-0.5, 5, -1), (1,2,5), solid(mul(acc if nm!="cod" else c,0.9)))      # dorsal fin
        m.bone("head", "body", (0, 2.5, -3))
        m.cube("head", (-1, 0.5, -5), (2,4,2), eyes(shaded(c, seed=3), 1, (0,1), (14,14,14)))
        m.bone("tail", "body", (0, 2.5, 5))
        m.cube("tail", (-0.5, 0, 5), (1,5,3), solid(mul(acc if nm!="cod" else c,0.85)))
        for sgn, fn in ((1,"fin_l"),(-1,"fin_r")):
            m.bone(fn, "body", (sgn*1, 1.5, -1))
            m.cube(fn, (1 if sgn>0 else -3, 0.5, -1), (2,0.5,2), solid(mul(c,0.9)))
        if i == 0: m.save(texname="fish_"+nm)
        else: m.build(); m.im.save(f"{OUT}/textures/fish_{nm}.png")
    sw = tail_wave(["body","head","tail"], 8, 0.5)
    sw["fin_l"] = rot([(0,[0,0,20]),(0.25,[0,0,-10]),(0.5,[0,0,20])]); sw["fin_r"] = rot([(0,[0,0,-20]),(0.25,[0,0,10]),(0.5,[0,0,-20])])
    slow = tail_wave(["tail"], 10, 1.4)
    flop = {"body": rot([(0,[0,0,60]),(0.2,[0,0,-60]),(0.4,[0,0,60])]), "tail": rot([(0,[0,25,0]),(0.2,[0,-25,0]),(0.4,[0,25,0])])}
    save_anims("fish", {"swim": anim(0.5, sw), "idle": anim(1.4, slow), "flop": anim(0.4, flop)}, m)

# ---------- squid: mantle at the back, eight arms trailing; faces north, arms toward +z
def make_squid():
    m = Model("squid", 64)
    c = (46,70,104); belly = (110,140,170); pale = (190,205,220)
    def mant(f,x,y,w,h):
        col = mul(c, 1+(((x*5+y*3)%7)-3)*0.02)
        if f == "north" and y in (h-6,h-5) and x in (0,1,w-2,w-1): col = (250,250,250) if y == h-6 else (10,10,16)   # eyes
        if f == "down": col = belly
        return col
    m.bone("root"); m.bone("body", "root", (0, 8, 0))
    m.cube("body", (-4, 8, -4), (8,12,8), mant)
    m.cube("body", (-3, 20, -3), (6,3,6), solid(mul(c,1.1), seed=2))                     # the pointed tip
    m.bone("fins", "body", (0, 17, 0))
    m.cube("fins", (-7, 15, -0.5), (3,5,1), solid(mul(c,1.2), seed=3)); m.cube("fins", (4, 15, -0.5), (3,5,1), solid(mul(c,1.2), seed=4))
    m.cube("body", (-4.5, 6.5, -4.5), (9,2,9), solid(belly, seed=5))                      # collar
    for i in range(8):
        a = i*math.pi/4; x = round(math.cos(a)*3.0-0.5, 1); z = round(math.sin(a)*3.0-0.5, 1)
        nm = f"arm{i}"
        m.bone(nm, "body", (x+0.5, 7, z+0.5))
        m.cube(nm, (x, -2, z), (1, 9, 1), solid(mul(pale,0.85), seed=i))
        m.cube(nm, (x-0.25, -3, z-0.25), (1.5, 2, 1.5), solid(pale, seed=i+9))
    m.save()
    arms = {f"arm{i}": rot([(0,[-10+i%3*5,0,6]),(0.8,[10,0,-6]),(1.6,[-10+i%3*5,0,6])]) for i in range(8)}
    swim = dict(arms); swim["fins"] = rot([(0,[0,0,10]),(0.4,[0,0,-10]),(0.8,[0,0,10])])
    swim["body"] = rot([(0,[0,0,0]),(0.8,[0,0,0]),(1.6,[0,0,0])])
    for i in range(8): swim[f"arm{i}"] = rot([(0,[-25,0,0]),(0.5,[0,0,0]),(1.0,[-25,0,0])]) if False else arms[f"arm{i}"]
    idle = {k: rot([(0,[-6,0,0]),(1.5,[6,0,0]),(3,[-6,0,0])]) for k in arms}
    save_anims("squid", {"swim": anim(1.6, swim), "idle": anim(3.0, idle)}, m)

# ---------- dolphin
def make_dolphin():
    m = Model("dolphin", 128)
    c = (110,128,150); belly = (226,232,238)
    def bp(f,x,y,w,h):
        col = belly if (f=="down" or (f in ("east","west") and y >= h*0.55)) else c
        return mul(col, 1+(((x+y)%5)-2)*0.012)
    m.bone("root"); m.bone("body", "root", (0, 6, 0))
    m.cube("body", (-3.5, 2, -6), (7,8,14), bp)
    m.bone("head", "body", (0, 7, -6))
    m.cube("head", (-3, 3, -11), (6,6,5), eyes(over(bp, lambda *a: None), 2, (0,5), (14,14,18)))
    m.cube("head", (-1.5, 3, -15), (3,2.5,4), solid(mul(c,1.05)))                                 # beak
    m.cube("body", (-0.5, 10, -2), (1,4,6), solid(mul(c,0.85)))                                   # dorsal fin
    for sgn, fn in ((1,"fin_l"),(-1,"fin_r")):
        m.bone(fn, "body", (sgn*3.5, 4, -3))
        m.cube(fn, (3.5 if sgn>0 else -8.5, 3, -4), (5,1,4), solid(mul(c,0.85)))
    m.bone("tail1", "body", (0, 6, 8))
    m.cube("tail1", (-2.5, 3.5, 8), (5,5,7), bp)
    m.bone("tail2", "tail1", (0, 6, 15))
    m.cube("tail2", (-1.5, 4.5, 15), (3,3,4), solid(mul(c,0.95)))
    m.cube("tail2", (-5, 5.2, 18), (10,1,4), solid(mul(c,0.8)))                                    # fluke
    m.save()
    sw = {"tail1": rot([(0,[14,0,0]),(0.5,[-14,0,0]),(1,[14,0,0])]), "tail2": rot([(0,[22,0,0]),(0.5,[-22,0,0]),(1,[22,0,0])]),
          "body": rot([(0,[-4,0,0]),(0.5,[4,0,0]),(1,[-4,0,0])]), "fin_l": rot([(0,[0,0,15]),(0.5,[0,0,-5]),(1,[0,0,15])]), "fin_r": rot([(0,[0,0,-15]),(0.5,[0,0,5]),(1,[0,0,-15])])}
    idle = {"tail2": rot([(0,[8,0,0]),(1.5,[-8,0,0]),(3,[8,0,0])]), "fin_l": rot([(0,[0,0,10]),(1.5,[0,0,0]),(3,[0,0,10])])}
    save_anims("dolphin", {"swim": anim(1.0, sw), "idle": anim(3.0, idle)}, m)

# ---------- stingray: flat wing disc, long tail with a barb
def make_stingray():
    m = Model("stingray", 128)
    top = (150,128,92); under = (234,226,208)
    def bp(f,x,y,w,h):
        col = under if f == "down" else top
        if f == "up" and ((x*3+y*5) % 11 == 0): col = (110,92,64)
        return mul(col, 1+(((x+y)%4)-1.5)*0.015)
    m.bone("root"); m.bone("body", "root", (0, 2, 0))
    m.cube("body", (-3, 1, -5), (6,2,10), bp)
    m.cube("body", (-2.5, 3, -4.5), (1,0.6,1), solid((20,16,16))); m.cube("body", (1.5, 3, -4.5), (1,0.6,1), solid((20,16,16)))
    m.cube("body", (-1.5, 1.5, -7), (3,1.5,2), bp)
    for sgn, wn in ((1,"wing_l"),(-1,"wing_r")):
        m.bone(wn, "body", (sgn*3, 2, 0))
        m.cube(wn, (3 if sgn>0 else -9, 1.2, -4.5), (6,1,9), bp)
        m.bone("tip_"+wn[-1], wn, (sgn*9, 2, 0))
        m.cube("tip_"+wn[-1], (9 if sgn>0 else -13, 1.4, -3), (4,0.8,6), bp)
    m.bone("tail", "body", (0, 2, 5))
    m.cube("tail", (-0.5, 1.6, 5), (1,1,12), solid(mul(top,0.8)))
    m.cube("tail", (-0.4, 2.4, 9), (0.8,0.8,3), solid((70,56,40)))                            # the barb
    m.save()
    fl = {"wing_l": rot([(0,[0,0,22]),(0.6,[0,0,-22]),(1.2,[0,0,22])]), "wing_r": rot([(0,[0,0,-22]),(0.6,[0,0,22]),(1.2,[0,0,-22])]),
          "tip_l": rot([(0,[0,0,26]),(0.6,[0,0,-26]),(1.2,[0,0,26])]), "tip_r": rot([(0,[0,0,-26]),(0.6,[0,0,26]),(1.2,[0,0,-26])]),
          "tail": rot([(0,[0,10,0]),(0.6,[0,-10,0]),(1.2,[0,10,0])])}
    sl = {k: rot([(0,[0,0,v*0.3]),(1.5,[0,0,-v*0.3]),(3,[0,0,v*0.3])]) for k, v in (("wing_l",22),("wing_r",-22))}
    save_anims("stingray", {"swim": anim(1.2, fl), "idle": anim(3.0, sl)}, m)

# ---------- humanoids: penguin, thornling (archer), villager
def humanoid(name, W=64):
    m = Model(name, W); m.bone("root"); return m

def make_penguin():
    m = Model("penguin", 64)
    dark = (28,34,48); white = (240,240,240); orange = (240,150,30)
    def bp(f,x,y,w,h):
        if f == "north" and 1 <= x <= w-2 and y >= 2: return mul(white, 1+((x+y)%3-1)*0.02)
        if f == "up": return mul(dark, 1.05)
        return mul(dark, 1+((x+y)%3-1)*0.03)
    m.bone("root"); m.bone("body", "root", (0, 8, 0))
    m.cube("body", (-4, 2, -3), (8,12,6), bp)
    m.bone("head", "body", (0, 14, 0))
    m.cube("head", (-3, 14, -3), (6,5,6), over(solid(dark, seed=3), lambda f,x,y,w,h,c: (250,250,250) if (f=="north" and y==2 and x in (1,4)) else ((20,16,16) if (f=="north" and y==2 and x in (2,3)) and False else None)))
    m.cube("head", (-1, 14.5, -5), (2,1,2), solid(orange))                                       # beak
    for sgn, fn in ((1,"wing_l"),(-1,"wing_r")):
        m.bone(fn, "body", (sgn*4, 13, 0))
        m.cube(fn, (4 if sgn>0 else -5, 5, -2), (1,8,4), solid(mul(dark,1.2), seed=4))
    for sgn, ln in ((1,"leg_l"),(-1,"leg_r")):
        m.bone(ln, "body", (sgn*2, 2, 0))
        m.cube(ln, (sgn*2-1.5, 0, -3), (3,2,5), solid(orange, seed=5))
    m.save()
    walk = {"leg_l": rot([(0,[25,0,0]),(0.3,[-25,0,0]),(0.6,[25,0,0])]), "leg_r": rot([(0,[-25,0,0]),(0.3,[25,0,0]),(0.6,[-25,0,0])]),
            "body": rot([(0,[0,0,8]),(0.3,[0,0,-8]),(0.6,[0,0,8])]),
            "wing_l": rot([(0,[0,0,-14]),(0.3,[0,0,-4]),(0.6,[0,0,-14])]), "wing_r": rot([(0,[0,0,14]),(0.3,[0,0,4]),(0.6,[0,0,14])])}
    slide = {"body": rot([(0,[88,0,0]),(1,[88,0,0])]), "wing_l": rot([(0,[0,0,-70]),(1,[0,0,-70])]), "wing_r": rot([(0,[0,0,70]),(1,[0,0,70])]),
             "leg_l": rot([(0,[-10,0,0]),(1,[-10,0,0])]), "leg_r": rot([(0,[-10,0,0]),(1,[-10,0,0])])}
    swim = {"wing_l": rot([(0,[0,0,-60]),(0.3,[0,0,-10]),(0.6,[0,0,-60])]), "wing_r": rot([(0,[0,0,60]),(0.3,[0,0,10]),(0.6,[0,0,60])]),
            "body": rot([(0,[70,0,0]),(1,[70,0,0])])}
    idle = {"head": rot([(0,[0,0,0]),(1.5,[0,25,0]),(3,[0,0,0])])}
    save_anims("penguin", {"walk": anim(0.6, walk), "idle": anim(3.0, idle), "slide": anim(1.0, slide), "swim": anim(0.6, swim)}, m)

def person(m, skin, shirt, pants, hair=None, shoes=(60,44,34), robe=False):
    m.bone("root"); m.bone("body", "root", (0, 12, 0))
    m.cube("body", (-4, 12, -2), (8,12,4), shaded(shirt, seed=2))
    m.bone("head", "body", (0, 24, 0))
    def hp(f,x,y,w,h):
        if f == "north":
            if y in (3,4) and x in (1,2,5,6): return (250,250,250) if x in (1,6) else (60,90,50)
            if y == 6 and 2 <= x <= 5: return mul(skin,0.8)
            if y in (0,1): return hair or mul(skin,0.9)
            return mul(skin, 1+((x+y)%3-1)*0.02)
        if f == "up": return hair or mul(skin,0.9)
        if f in ("east","west","south") and y <= 1: return hair or mul(skin, 0.9)
        return shaded(skin, seed=3)(f,x,y,w,h)
    m.cube("head", (-4, 24, -4), (8,8,8), hp)
    for sgn, an in ((1,"arm_l"),(-1,"arm_r")):
        m.bone(an, "body", (sgn*5, 22, 0))
        m.cube(an, (4 if sgn>0 else -7, 12, -1.5), (3,12,3), shaded(shirt, seed=4))
    for sgn, ln in ((1,"leg_l"),(-1,"leg_r")):
        m.bone(ln, "body", (sgn*2, 12, 0))
        m.cube(ln, (sgn*2-2 if sgn>0 else -4, 0, -2), (4,12,4), over(shaded(pants, seed=5), lambda f,x,y,w,h,c: shoes if (y>=h-2 and f not in ("up","down")) else None))

def person_anims(arm_swing=40, T=0.8):
    walk = {"leg_l": rot([(0,[30,0,0]),(T/2,[-30,0,0]),(T,[30,0,0])]), "leg_r": rot([(0,[-30,0,0]),(T/2,[30,0,0]),(T,[-30,0,0])]),
            "arm_l": rot([(0,[-arm_swing,0,0]),(T/2,[arm_swing,0,0]),(T,[-arm_swing,0,0])]), "arm_r": rot([(0,[arm_swing,0,0]),(T/2,[-arm_swing,0,0]),(T,[arm_swing,0,0])])}
    idle = {"head": rot([(0,[0,0,0]),(2,[2,8,0]),(4,[0,0,0]),(6,[2,-8,0]),(8,[0,0,0])])}
    return walk, idle

def make_thornling():
    m = Model("thornling", 128)
    bark = (88,62,40); moss = (70,110,44); thorn = (206,196,150); eye = (255,176,40)
    m.bone("root"); m.bone("body", "root", (0, 12, 0))
    m.cube("body", (-4, 12, -2), (8,12,4), over(shaded(bark, seed=2), lambda f,x,y,w,h,c: moss if ((x*7+y*3)%9<2) else None))
    m.cube("body", (-4.2, 18, -2.2), (8.4,3,4.4), solid(moss, seed=3))                                       # mossy shoulders
    m.bone("head", "body", (0, 24, 0))
    def hp(f,x,y,w,h):
        if f == "north":
            if y == 3 and x in (1,2,5,6): return eye
            if y == 5 and 2 <= x <= 5: return (30,20,14)
            return mul(bark, 1+((x*5+y*3)%7-3)*0.03)
        return shaded(bark, seed=4)(f,x,y,w,h) if not (f=="up" and (x+y)%3==0) else moss
    m.cube("head", (-4, 24, -4), (8,8,8), hp)
    for sx in (-3, 0, 3):
        m.cube("head", (sx-0.5, 32, -0.5), (1,4,1), solid(thorn, seed=sx+9))                                  # head thorns
    m.cube("head", (-5, 27, 0), (1,3,1), solid(thorn)); m.cube("head", (4, 27, 0), (1,3,1), solid(thorn))
    for sgn, an in ((1,"arm_l"),(-1,"arm_r")):
        m.bone(an, "body", (sgn*5, 22, 0))
        m.cube(an, (4 if sgn>0 else -7, 12, -1.5), (3,12,3), shaded(bark, seed=6))
        m.cube(an, (4.5 if sgn>0 else -7.5, 20, -0.5), (1,3,1), solid(thorn))                                 # elbow thorn
    # the bow: held in the left (+x) hand, drawn by the right
    m.bone("bow", "arm_l", (6, 13, -2))
    m.cube("bow", (5.5, 9, -4.5), (1,10,1), solid((120,84,50), seed=7))
    m.cube("bow", (5.5, 18, -4), (1,2,1.5), solid((120,84,50))); m.cube("bow", (5.5, 8, -4), (1,2,1.5), solid((120,84,50)))
    m.cube("bow", (5.6, 8.5, -3.2), (0.3,12,0.3), solid((230,226,210)))                                      # string
    for sgn, ln in ((1,"leg_l"),(-1,"leg_r")):
        m.bone(ln, "body", (sgn*2, 12, 0))
        m.cube(ln, (sgn*2-2 if sgn>0 else -4, 0, -2), (4,12,4), over(shaded(bark, seed=8), lambda f,x,y,w,h,c: moss if (y>=h-3 and f not in("up","down")) else None))
    # thorns down the back
    for i in range(4): m.cube("body", (-0.5, 13+i*3, 2), (1,2,2), solid(thorn, seed=i))
    m.save()
    walk, idle = person_anims(35, 0.8)
    walk.pop("arm_l"); walk.pop("arm_r")
    aim = {"arm_l": rot([(0,[-90,0,0]),(1,[-90,0,0])]), "arm_r": rot([(0,[-90,25,0]),(0.6,[-60,10,0]),(1.2,[-90,25,0])]),
           "leg_l": rot([(0,[0,0,0]),(1,[0,0,0])])}
    shoot = {"arm_l": rot([(0,[-90,0,0]),(0.3,[-90,0,0])]), "arm_r": rot([(0,[-60,10,0]),(0.1,[-95,10,0]),(0.3,[-90,25,0])]), "body": rot([(0,[-4,0,0]),(0.3,[0,0,0])])}
    run = {k: v for k, v in walk.items()}
    run["arm_l"] = rot([(0,[-50,0,0]),(0.25,[50,0,0]),(0.5,[-50,0,0])]); run["arm_r"] = rot([(0,[50,0,0]),(0.25,[-50,0,0]),(0.5,[50,0,0])])
    for k in ("leg_l","leg_r"): run[k] = rot([(0,[40*(1 if k=="leg_l" else -1),0,0]),(0.25,[-40*(1 if k=="leg_l" else -1),0,0]),(0.5,[40*(1 if k=="leg_l" else -1),0,0])])
    save_anims("thornling", {"walk": anim(0.8, walk), "idle": anim(8.0, idle), "aim": anim(1.2, aim), "shoot": anim(0.3, shoot, False), "run": anim(0.5, run)}, m)

VILLAGER = {"farmer": ((90,150,60),(110,84,52)), "builder": ((226,150,50),(80,64,54)), "forager": ((60,110,70),(70,56,44)),
            "elder": ((140,130,170),(90,84,100)), "guard": ((100,110,130),(60,64,72)), "child": ((200,100,100),(70,60,60))}
SKINS = [(236,194,160),(214,164,126),(176,124,88),(120,80,56)]
def make_villager():
    # one texture per profession (skin tone varies by id using colour tint of the same model: 4 tones x professions would be 24 files; use 2 tones)
    first = True
    for prof, (robe, pants) in VILLAGER.items():
        for si, skin in enumerate(SKINS[:2]):
            m = Model("villager", 64)
            person(m, skin, robe, pants, hair=(70,50,34) if prof != "elder" else (230,230,230))
            # nose
            m.cube("head", (-1, 26, -6), (2,3,2), solid(mul(skin,0.92), seed=3))
            if prof == "builder": m.cube("head", (-4.5, 31, -4.5), (9,2,9), solid((230,200,60)))              # hard hat
            if prof == "guard":   m.cube("head", (-4.5, 30.5, -4.5), (9,2.5,9), solid((130,134,140)))
            if prof == "farmer":  m.cube("head", (-6, 31, -6), (12,1,12), solid((226,200,110))); m.cube("head", (-4, 32, -4), (8,2,8), solid((226,200,110)))
            if prof == "forager": m.cube("body", (-4.3, 16, -2.3), (8.6,2,4.6), solid((110,70,40)))             # belt
            if prof == "elder":   m.cube("head", (-3, 22, -4.4), (6,3,1), solid((238,238,238)))                  # beard
            if prof == "child": m.cubes = m.cubes                                                           # children are scaled in Lua
            if first: m.save(texname=f"villager_{prof}_{si}"); first = False
            else: m.build(); m.im.save(f"{OUT}/textures/villager_{prof}_{si}.png")
    walk, idle = person_anims(35, 0.8)
    work = {"arm_l": rot([(0,[-60,0,0]),(0.4,[-20,0,0]),(0.8,[-60,0,0])]), "arm_r": rot([(0,[-20,0,0]),(0.4,[-60,0,0]),(0.8,[-20,0,0])])}
    sleep = {"body": rot([(0,[-90,0,0]),(1,[-90,0,0])])}
    save_anims("villager", {"walk": anim(0.8, walk), "idle": anim(8.0, idle), "work": anim(0.8, work), "sleep": anim(1.0, sleep)}, m)

def make_all():
    make_fish(); make_squid(); make_dolphin(); make_stingray(); make_penguin(); make_thornling(); make_villager()
if __name__ == "__main__": make_all()

def make_arrow():
    m = Model("thorn_arrow", 32)
    m.bone("root"); m.bone("body", "root", (0, 0, 0))
    m.cube("body", (-0.5, -0.5, -6), (1,1,12), solid((150,110,70)))
    m.cube("body", (-1, -1, -8), (2,2,2), solid((206,196,150)))            # thorn head (front = -z)
    m.cube("body", (-1.5, -0.2, 4), (3,0.4,3), solid((90,140,60))); m.cube("body", (-0.2, -1.5, 4), (0.4,3,3), solid((90,140,60)))   # leaf fletching
    m.save()
    save_anims("thorn_arrow", {"fly": anim(1.0, {})}, m)
make_arrow()
