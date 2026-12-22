# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
from lib import *
from land import eyes

def stripes(c1, c2, period=3, seed=1, axis="z"):
    r = random.Random(seed)
    def p(f,x,y,w,h):
        k = x if axis == "x" else y
        c = c1 if (k // period) % 2 == 0 else c2
        return mul(c, 1 + r.uniform(-.04,.04))
    return p
def dot(base, pts, col, face="north"):
    def fn(f,x,y,w,h,c):
        if f == face and (x,y) in pts: return col
    return over(base, fn)

# ---------- bee: rebuilt from the supplied .glb (6x6x10 body, 2x2x2 stinger, flat wings, flat leg planes)
def make_bee():
    m = Model("bee", 64)
    m.bone("root"); m.bone("body", "root", (0, 6, 0))
    ys = stripes((250,200,40), (36,28,24), 3, 1, "y")
    def bpaint(f,x,y,w,h):
        base = (250,200,40) if ((x if f in ("up","down") else x) // 3) % 2 == 0 else (40,30,26)
        if f in ("north","south"): base = (250,200,40)
        if f == "north":
            if y == 2 and x in (1,4): base = (20,16,16)       # eyes
        return base
    m.cube("body", (-3, 3.8, -5), (6,6,10), bpaint)
    m.cube("body", (-1, 5.5, 5), (2,2,2), solid((30,24,22)))                                # stinger
    m.cube("body", (-2.5, 9.6, -6.5), (0.5,2,0.5), solid((30,24,22)))                         # antennae
    m.cube("body", (2, 9.6, -6.5), (0.5,2,0.5), solid((30,24,22)))
    for sgn, nm in ((1,"wing_l"),(-1,"wing_r")):
        m.bone(nm, "body", (sgn*3, 9.9, -1))
        m.cube(nm, (3 if sgn > 0 else -9, 9.7, -3), (6,0.5,4), solid((236,244,250), .02))
    m.bone("legs", "body", (0, 3.8, 0))
    for sgn in (1, -1):
        m.cube("legs", (sgn*2.2-0.25, 0, -3.8), (0.5,3.85,8.5), stripes((60,48,40),(60,48,40),1))
    m.save()
    flap = {"wing_l": rot([(0,[0,0,25]),(0.06,[0,0,-35]),(0.12,[0,0,25])]),
            "wing_r": rot([(0,[0,0,-25]),(0.06,[0,0,35]),(0.12,[0,0,-25])]),
            "body": rot([(0,[0,0,0]),(0.4,[3,0,0]),(0.8,[0,0,0])])}
    rest = {"wing_l": rot([(0,[0,0,-50]),(2,[0,0,-50])]), "wing_r": rot([(0,[0,0,50]),(2,[0,0,50])])}
    save_anims("bee", {"fly": anim(0.12, flap), "idle": anim(2.0, rest)}, m)

# ---------- butterfly (4 kinds), firefly
BUTTER = {"monarch": ((240,140,30),(30,24,24)), "azure": ((90,150,235),(24,32,70)),
          "cabbage": ((246,246,236),(60,60,56)), "sulphur": ((248,226,70),(120,90,20))}
def make_butterfly():
    for i,(nm,(c1,c2)) in enumerate(BUTTER.items()):
        m = Model("butterfly", 64)
        m.bone("root"); m.bone("body", "root", (0, 2, 0))
        m.cube("body", (-0.5, 1.5, -2), (1,1,4), solid((34,28,26)))
        m.cube("body", (-1, 1.0, -3), (2,2,2), solid((34,28,26)))
        m.cube("body", (-1.5, 3, -4), (0.5,2,0.5), solid((34,28,26))); m.cube("body", (1, 3, -4), (0.5,2,0.5), solid((34,28,26)))
        def wing(f,x,y,w,h,c1=c1,c2=c2):
            edge = x == 0 or y == 0 or y == h-1 or x == w-1
            if f in ("up","down"):
                if edge: return c2
                if (x+y) % 5 == 0: return mul(c2, 1.3)
                return c1
            return c2
        for sgn, nm_ in ((1,"wing_l"),(-1,"wing_r")):
            m.bone(nm_, "body", (sgn*0.5, 2, 0))
            m.cube(nm_, (0.5 if sgn>0 else -6.5, 1.8, -3), (6,0.4,6), wing)
        if i == 0: m.save(texname="butterfly_"+nm)
        else: m.build(); m.im.save(f"{OUT}/textures/butterfly_{nm}.png")
    flap = {"wing_l": rot([(0,[0,0,40]),(0.12,[0,0,-30]),(0.24,[0,0,40])]), "wing_r": rot([(0,[0,0,-40]),(0.12,[0,0,30]),(0.24,[0,0,-40])])}
    rest = {"wing_l": rot([(0,[0,0,-70]),(1,[0,0,-62]),(2,[0,0,-70])]), "wing_r": rot([(0,[0,0,70]),(1,[0,0,62]),(2,[0,0,70])])}
    save_anims("butterfly", {"fly": anim(0.24, flap), "idle": anim(2.0, rest)}, m)

def make_firefly():
    m = Model("firefly", 32)
    m.bone("root"); m.bone("body", "root", (0, 1, 0))
    m.cube("body", (-1, 0, -1.5), (2,1.5,3), lambda f,x,y,w,h: (60,50,40) if (f != "south" and f != "down") else (255,240,90))
    m.cube("body", (-1, -1, 0.6), (2,1,2), solid((255,248,120), 0.02))       # the glowing tail
    for sgn, nm_ in ((1,"wing_l"),(-1,"wing_r")):
        m.bone(nm_, "body", (sgn*0.8, 1.5, 0))
        m.cube(nm_, (0.8 if sgn>0 else -2.8, 1.4, -1), (2,0.3,3), lambda f,x,y,w,h: (200,210,200,150))
    m.save()
    f = {"wing_l": rot([(0,[0,0,40]),(0.05,[0,0,-30]),(0.1,[0,0,40])]), "wing_r": rot([(0,[0,0,-40]),(0.05,[0,0,30]),(0.1,[0,0,-40])])}
    save_anims("firefly", {"fly": anim(0.1, f), "idle": anim(1.0, {})}, m)

# ---------- bat
def make_bat():
    m = Model("bat", 64)
    c = (74,56,44)
    m.bone("root"); m.bone("body", "root", (0, 4, 0))
    m.cube("body", (-1.5, 1, -1.5), (3,5,3), shaded(c, seed=2))
    m.bone("head", "body", (0, 6, 0))
    m.cube("head", (-2, 6, -2), (4,3,4), eyes(shaded(mul(c,1.1), seed=3), 1, (0,3), (230,60,40)))
    for sgn, nm in ((1,"ear_l"),(-1,"ear_r")):
        m.bone(nm, "head", (sgn*1.5, 9, 0))
        m.cube(nm, (1 if sgn>0 else -2, 9, -0.5), (1,2,1), solid(mul(c,0.85)))
    for sgn in (1,-1):
        wn, tn = ("wing_l","tip_l") if sgn>0 else ("wing_r","tip_r")
        m.bone(wn, "body", (sgn*1.5, 5, 0))
        m.cube(wn, (1.5 if sgn>0 else -7.5, 1.5, -0.5), (6,5,1), shaded(mul(c,0.8), seed=4))
        m.bone(tn, wn, (sgn*7.5, 5, 0))
        m.cube(tn, (7.5 if sgn>0 else -13.5, 1.5, -0.5), (6,4,1), shaded(mul(c,0.7), seed=5))
    m.save()
    f = {"wing_l": rot([(0,[0,0,35]),(0.15,[0,0,-45]),(0.3,[0,0,35])]), "tip_l": rot([(0,[0,0,25]),(0.15,[0,0,-30]),(0.3,[0,0,25])]),
         "wing_r": rot([(0,[0,0,-35]),(0.15,[0,0,45]),(0.3,[0,0,-35])]), "tip_r": rot([(0,[0,0,-25]),(0.15,[0,0,30]),(0.3,[0,0,-25])])}
    hang = {"wing_l": rot([(0,[0,0,-75]),(1,[0,0,-75])]), "wing_r": rot([(0,[0,0,75]),(1,[0,0,75])]),
            "tip_l": rot([(0,[0,0,-30]),(1,[0,0,-30])]), "tip_r": rot([(0,[0,0,30]),(1,[0,0,30])])}
    save_anims("bat", {"fly": anim(0.3, f), "idle": anim(1.0, hang)}, m)

# ---------- parrot (4 colours)
PARROT = {"scarlet": ((214,40,36),(40,100,220),(250,210,40)), "blue": ((46,92,206),(30,60,150),(250,210,40)),
          "green": ((60,170,60),(30,110,40),(250,210,40)), "grey": ((150,150,156),(110,110,118),(220,60,50))}
def make_parrot():
    for i,(nm,(body,wing,tail)) in enumerate(PARROT.items()):
        m = Model("parrot", 64)
        m.bone("root"); m.bone("body", "root", (0, 5, 0))
        m.cube("body", (-1.5, 4, -1.5), (3,6,3), shaded(body, seed=2))
        m.cube("body", (-1, 0, 1), (2,6,1), solid(tail, seed=3))                               # tail feathers
        m.bone("head", "body", (0, 10, 0))
        m.cube("head", (-1.5, 10, -2), (3,3,3), eyes(shaded(body, seed=4), 1, (0,2), (250,250,250)))
        m.cube("head", (-0.5, 10.5, -3.5), (1,2,1.5), solid((60,56,54)))                       # beak
        for sgn, wn in ((1,"wing_l"),(-1,"wing_r")):
            m.bone(wn, "body", (sgn*1.5, 9, 0))
            m.cube(wn, (1.5 if sgn>0 else -2.5, 4, -1), (1,5,3), shaded(wing, seed=5))
        m.cube("body", (-1.5, 0, -0.5), (1,1,1), solid((200,160,60))); m.cube("body", (0.5, 0, -0.5), (1,1,1), solid((200,160,60)))
        if i == 0: m.save(texname="parrot_"+nm)
        else: m.build(); m.im.save(f"{OUT}/textures/parrot_{nm}.png")
    f = {"wing_l": rot([(0,[0,0,50]),(0.1,[0,0,-50]),(0.2,[0,0,50])]), "wing_r": rot([(0,[0,0,-50]),(0.1,[0,0,50]),(0.2,[0,0,-50])])}
    idle = {"head": rot([(0,[0,0,0]),(1,[0,0,12]),(2,[0,0,-12]),(3,[0,0,0])])}
    save_anims("parrot", {"fly": anim(0.2, f), "idle": anim(3.0, idle)}, m)

# ---------- frog
FROG = {"temperate": ((196,120,56),(240,224,190)), "cold": ((70,150,76),(220,236,210)), "warm": ((190,190,176),(240,240,230))}
def make_frog():
    for i,(nm,(c,belly)) in enumerate(FROG.items()):
        m = Model("frog", 64)
        m.bone("root"); m.bone("body", "root", (0, 3, 0))
        m.cube("body", (-3, 2, -3), (6,3,7), shaded(c, seed=2))
        m.bone("head", "body", (0, 4, -3))
        m.cube("head", (-3, 3, -7), (6,3,4), eyes(shaded(c, seed=3), 1, (0,5), (250,250,250)) if False else shaded(c, seed=3))
        for sgn in (1,-1):
            m.cube("head", (sgn*2-0.5 if sgn>0 else -3.5+0, 6, -6.5), (1.5,1.5,1.5), over(solid((250,240,150)), lambda f,x,y,w,h,cc: (20,16,16) if f=="north" else None))
        m.cube("head", (-2, 2.8, -7.2), (4,0.5,0.5), solid(mul(c,0.6)))
        for fb, z in (("f",-2),("b",2.5)):
            for lr, sgn in (("l",1),("r",-1)):
                nm_ = f"leg_{fb}{lr}"
                m.bone(nm_, "body", (sgn*3, 3, z))
                big = fb == "b"
                m.cube(nm_, (sgn*3 - (0 if sgn>0 else 2.5) if big else (sgn*3 - (0 if sgn>0 else 1.5)), 0, z-1), (2.5 if big else 1.5, 3, 3 if big else 2), shaded(mul(c,0.9), seed=6))
        if i == 0: m.save(texname="frog_"+nm)
        else: m.build(); m.im.save(f"{OUT}/textures/frog_{nm}.png")
    hop = {"body": rot([(0,[0,0,0]),(0.15,[-20,0,0]),(0.4,[10,0,0]),(0.6,[0,0,0])]),
           "leg_bl": rot([(0,[0,0,0]),(0.15,[50,0,0]),(0.3,[-45,0,0]),(0.6,[0,0,0])]), "leg_br": rot([(0,[0,0,0]),(0.15,[50,0,0]),(0.3,[-45,0,0]),(0.6,[0,0,0])]),
           "leg_fl": rot([(0,[0,0,0]),(0.15,[-30,0,0]),(0.4,[20,0,0]),(0.6,[0,0,0])]), "leg_fr": rot([(0,[0,0,0]),(0.15,[-30,0,0]),(0.4,[20,0,0]),(0.6,[0,0,0])])}
    idle = {"head": pos([(0,[0,0,0]),(0.6,[0,0.5,0]),(1.2,[0,0,0])])}
    save_anims("frog", {"hop": anim(0.6, hop, False), "idle": anim(1.2, idle)}, m)

# ---------- crab: claws on the -x side, walks along -z (so it walks sideways, like a crab)
def make_crab():
    m = Model("crab", 128)
    blue = (74,102,184); orange = (214,130,70); dark = (44,26,16)
    r = random.Random(7); cells = {}
    def shell(f,x,y,w,h):
        if f == "down": return (176,140,110)
        k = (f, x//3, y//3)
        if k not in cells: cells[k] = r.choice([0.8, 0.9, 1.0, 1.0, 1.15, 1.3])
        return mul(blue, cells[k])
    def orng(f,x,y,w,h):
        k = ("o", f, x//3, y//3)
        if k not in cells: cells[k] = r.choice([0.8, 0.9, 1.0, 1.1])
        return mul(orange, cells[k] * (1.15 if f == "up" else 1.0))
    m.bone("root"); m.bone("body", "root", (0, 3, 0))
    m.cube("body", (-5, 2, -7), (10,5,14), shell)                           # wide low shell, long side along the walking axis
    for sgn in (1, -1):                                                      # eye stalks up at the front (-x)
        m.cube("body", (-4.5, 6, sgn*3-0.5), (1,3,1), solid(dark, 0.03))
    for sgn, nm in ((1, "claw_r"), (-1, "claw_l")):
        z = sgn*6
        m.bone(nm, "body", (-5, 3.5, z))
        m.cube(nm, (-7, 2, z-(0 if sgn > 0 else 0)-2), (2,2,4), orng)        # arm
        m.cube(nm, (-13, 1.5, z-3.5), (6,5,7), orng)                            # big palm
        m.cube(nm, (-13, 0, z-(3.5 if sgn > 0 else 1.5)), (5,1.5,2), orng)        # lower pincer
    for i in range(3):
        for sgn, side in ((1, "a"), (-1, "b")):
            nm = f"leg_{i}{side}"
            zx = -3 + i*3
            m.bone(nm, "body", (zx, 4, sgn*7))
            zo = sgn*7 if sgn > 0 else sgn*7 - 3
            m.cube(nm, (zx-0.5, 3, zo), (1,1,3), orng)                        # upper leg out sideways
            zl = sgn*10 - (0 if sgn > 0 else 1)
            m.cube(nm, (zx-0.5, 0, zl), (1,3.5,1), orng)                      # lower leg down
    m.save()
    def legs(amp):
        d = {}
        for i in range(3):
            for s_ in "ab":
                ph = (i + (0 if s_ == "a" else 1)) % 2
                sg = 1 if ph else -1
                d[f"leg_{i}{s_}"] = rot([(0,[0,0,amp*sg]),(0.2,[0,0,-amp*sg]),(0.4,[0,0,amp*sg])])
        return d
    walk = legs(14)
    walk["claw_l"] = rot([(0,[0,0,0]),(0.2,[0,0,8]),(0.4,[0,0,0])]); walk["claw_r"] = rot([(0,[0,0,0]),(0.2,[0,0,-8]),(0.4,[0,0,0])])
    idle = {"claw_l": rot([(0,[0,0,0]),(1,[0,15,0]),(2,[0,0,0])]), "claw_r": rot([(0,[0,0,0]),(1.5,[0,-15,0]),(3,[0,0,0])])}
    save_anims("crab", {"walk": anim(0.4, walk), "idle": anim(3.0, idle)}, m)

def make_all():
    make_bee(); make_butterfly(); make_firefly(); make_bat(); make_parrot(); make_frog(); make_crab()
if __name__ == "__main__": make_all()
