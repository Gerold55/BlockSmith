# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
from lib import *

def eyes(base, y, xs, col=(30,24,24), face="north"):
    def fn(f,x,yy,w,h,c):
        if f==face and yy==y and x in xs: return col
    return over(base, fn)

def quad(name, body, head, leg, colour, belly=None, snout=None, ear=None, tail=None, horn=None, extra=None,
         patch=None, hoof=None, neck=None, eye_y=2, headpos=None, bodycol=None, nohead=False):
    m = Model(name)
    head = head or (1,1,1)
    bw, bh, bl = body; lw, lh, ld = leg; hw, hh, hd = head
    by = lh
    bc = bodycol or colour
    bpaint = shaded(bc, seed=2)
    if patch: bpaint = blotch(bpaint, patch[0], patch[1], patch[2], seed=5)
    m.bone("root")
    m.bone("body", "root", (0, by + bh/2, 0))
    m.cube("body", (-bw/2, by, -bl/2), body, bpaint)
    hy = by + bh - hh*0.75 + (headpos[1] if headpos else 0)
    hz = -bl/2 - hd + 1 + (headpos[2] if headpos else 0)
    if not nohead:
        m.bone("head", "body", (0, hy + hh/2, hz + hd))
        hp = shaded(colour, seed=4)
        if patch and patch[3]: hp = blotch(hp, patch[0], patch[1], patch[2], seed=9)
        hp = eyes(hp, eye_y, (1, hw-2))
        m.cube("head", (-hw/2, hy, hz), head, hp)
        if snout:
            sw, sh, sd, sc, sy = snout
            m.cube("head", (-sw/2, hy + sy, hz - sd), (sw, sh, sd), eyes(shaded(sc, seed=6), 1, (1, max(1,int(sw)-2)), mul(sc,0.45)))
        if ear:
            ew, eh, ed, ec = ear
            for sgn, nm in ((1,"ear_l"),(-1,"ear_r")):
                m.bone(nm, "head", (sgn*(hw/2), hy+hh-1, hz+hd/2))
                x0 = hw/2 - 0.5 if sgn > 0 else -hw/2 - ew + 0.5
                m.cube(nm, (x0, hy+hh-1, hz+hd/2-ed/2), (ew, eh, ed), shaded(ec, seed=7))
        if horn:
            for sgn in (1,-1):
                x0 = hw/2 if sgn > 0 else -hw/2 - horn[0]
                m.cube("head", (x0, hy+hh-1, hz+hd/2-1), horn[:3], solid(horn[3], seed=8))
    lx = bw/2 - lw/2 - (0.5 if lw < 4 else 0)
    lzs = {"f": -bl/2 + ld/2 + 0.5, "b": bl/2 - ld/2 - 0.5}
    for fb in "fb":
        for lr, sgn in (("l",1),("r",-1)):
            nm = f"leg_{fb}{lr}"
            cx = sgn*lx; cz = lzs[fb]
            m.bone(nm, "body", (cx, lh, cz))
            lp = shaded(colour, seed=12)
            if patch: lp = blotch(lp, patch[0], patch[1], patch[2], seed=13)
            if hoof: lp = over(lp, lambda f,x,y,w,h,c,hf=hoof: hf if (y >= h-2 and f not in ("up","down")) else None)
            m.cube(nm, (cx-lw/2, 0, cz-ld/2), leg, lp)
    if tail:
        tw, th, td, tc = tail
        m.bone("tail", "body", (0, by+bh-2, bl/2))
        m.cube("tail", (-tw/2, by+bh-2-th+1, bl/2-0.5), (tw, th, td), shaded(tc, seed=14))
    if belly:
        w_, h_, l_, c_, z_ = belly
        m.cube("body", (-w_/2, by-h_+1, z_), (w_, h_, l_), shaded(c_, seed=15))
    if extra: extra(m)
    return m

def make_pig():
    pink = (238,160,168)
    m = quad("pig", (10,8,16), (8,8,8), (4,6,4), pink, snout=(4,3,1,(222,125,138),0.5), ear=(3,2,1,(228,142,152)),
             tail=(1,1,3,(228,142,152)), hoof=(196,112,122), eye_y=3, headpos=(0,-1,0))
    m.save()
    a = quad_anims(32, 0.7)
    a["graze"] = anim(3.0, {"head": rot([(0,[0,0,0]),(.5,[40,0,0]),(.8,[34,0,0]),(1.1,[40,0,0]),(1.4,[34,0,0]),(1.7,[40,0,0]),(3,[0,0,0])])})
    save_anims("pig", a, m)

def cow_model(base, pat, horn_c, hoof, udder, extra=None, name="cow", tailc=None, snoutc=(206,170,158)):
    return quad(name, (12,10,18), (8,8,6), (4,12,4), base, snout=(6,3,1,snoutc,0), ear=(3,2,1,mul(base,0.9)),
                horn=(1,3,1,horn_c), tail=(2,8,1,tailc or pat), patch=(pat,0.38,4,True), hoof=hoof, eye_y=3,
                belly=(4,2,6,udder,3), extra=extra)

def make_cow_full():
    m = cow_model((246,244,240), (46,40,38), (230,224,206), (80,70,66), (238,172,176)); m.save()
    save_anims("cow", quad_anims(28, 0.85, graze=True), m)
    m2 = cow_model((150,98,62), (236,230,220), (230,224,206), (80,70,66), (238,172,176), tailc=(90,56,34)); m2.build()
    m2.im.save(f"{OUT}/textures/cow_brown.png")

def make_golden_cow():
    def extra(m):
        apple = over(shaded((232,192,40), seed=21), lambda f,x,y,w,h,c: (96,150,40) if (f=="up" and x<=1 and y<=1) else None)
        for i,(x,z) in enumerate(((-3,-5),(1,-2),(-2,3),(2,5),(-4,0))):
            m.bone(f"apple{i}", "body", (x+1.5, 22, z+1.5))
            m.cube(f"apple{i}", (x, 21.5, z), (3,3,3), apple)
    m = cow_model((240,208,96), (196,134,34), (255,250,214), (110,90,40), (255,214,150), extra=extra, name="golden_cow", snoutc=(240,222,150))
    m.save()
    m.clear_cubes(m.im, {f"apple{i}" for i in range(5)}).save(f"{OUT}/textures/golden_cow_bare.png")
    save_anims("golden_cow", quad_anims(28, 0.85, graze=True), m)

HORSE = {"chestnut": ((160,92,48),(70,40,22)), "bay": ((128,74,40),(30,24,22)), "black": ((40,38,40),(20,18,20)),
         "white": ((238,236,230),(200,196,190)), "palomino": ((222,176,100),(246,236,214)), "gray": ((140,140,142),(70,70,74))}
def make_horse():
    first = True
    for nm,(c,mane) in HORSE.items():
        def extra(m, mane=mane, c=c):
            m.bone("neck", "body", (0, 18, -9))
            m.cube("neck", (-2.5, 18, -13), (5, 12, 6), shaded(c, seed=31))
            m.cube("neck", (-1, 19, -14), (2, 12, 2), solid(mane, seed=32))
            m.bone("head", "neck", (0, 29, -12))
            m.cube("head", (-3, 27, -19), (6, 5, 9), eyes(shaded(c, seed=33), 2, (0, 5)))
            m.cube("head", (-2.5, 27, -22), (5, 4, 4), eyes(shaded(mul(c,1.05), seed=34), 1, (1,3), (50,40,40)))
            for sgn,nm_ in ((1,"ear_l"),(-1,"ear_r")):
                m.bone(nm_, "head", (sgn*2, 32, -12))
                m.cube(nm_, (2-0.5 if sgn>0 else -3, 32, -13), (1.5,3,1.5), solid(mul(c,0.9), seed=35))
            m.bone("tail", "body", (0, 21, 10))
            m.cube("tail", (-1.5, 10, 10), (3, 11, 2), solid(mane, seed=37))
        mm = quad("horse", (10,10,20), None, (3,14,3), c, hoof=(40,34,32), extra=extra, nohead=True)
        # the body sits on 14-high legs: shift the whole neck up the same amount (legs=14) -- extra() used absolute y
        if first: mm.save(texname="horse_"+nm); first = False
        else: mm.build(); mm.im.save(f"{OUT}/textures/horse_{nm}.png")
    a = quad_anims(32, 0.75)
    a["walk"]["bones"].pop("tail", None)
    a["run"] = anim(0.45, swing4(42, 0.45))
    a["rear"] = anim(1.2, {"body": rot([(0,[0,0,0]),(.3,[-28,0,0]),(.8,[-28,0,0]),(1.2,[0,0,0])]),
                           "leg_fl": rot([(0,[0,0,0]),(.3,[-60,0,0]),(.8,[-60,0,0]),(1.2,[0,0,0])]),
                           "leg_fr": rot([(0,[0,0,0]),(.3,[-60,0,0]),(.8,[-60,0,0]),(1.2,[0,0,0])])})
    a["graze"] = anim(3.0, {"neck": rot([(0,[0,0,0]),(.6,[50,0,0]),(2.2,[50,0,0]),(3,[0,0,0])])})
    a["idle"] = anim(4.0, {"tail": rot([(0,[0,0,0]),(1,[0,12,0]),(2,[0,-12,0]),(3,[0,12,0]),(4,[0,0,0])]),
                           "head": rot([(0,[0,0,0]),(2,[5,0,0]),(4,[0,0,0])])})
    save_anims("horse", a, mm)

def make_polar_bear():
    c = (240,238,230)
    m = quad("polar_bear", (14,10,20), (8,7,7), (5,10,5), c, snout=(4,3,3,(228,224,214),0.5), ear=(2,2,1,(224,220,210)),
             tail=(2,2,1,c), hoof=(70,64,60), eye_y=2, headpos=(0,-1,0))
    for cc in m.cubes:
        if cc["bone"] == "head" and cc["s"] == [4,3,3]:
            cc["paint"] = over(shaded((228,224,214), seed=41), lambda f,x,y,w,h,c: (30,28,30) if (f=="north" and y==0 and 1<=x<=2) else None)
    m.save()
    a = quad_anims(26, 1.0)
    a["stand"] = anim(1.4, {"body": rot([(0,[0,0,0]),(.4,[-30,0,0]),(1.0,[-30,0,0]),(1.4,[0,0,0])]),
                            "leg_fl": rot([(0,[0,0,0]),(.4,[-80,0,0]),(1.0,[-80,0,0]),(1.4,[0,0,0])]),
                            "leg_fr": rot([(0,[0,0,0]),(.4,[-80,0,0]),(1.0,[-80,0,0]),(1.4,[0,0,0])])})
    save_anims("polar_bear", a, m)

def make_all():
    make_pig(); make_cow_full(); make_golden_cow(); make_horse(); make_polar_bear()
if __name__ == "__main__": make_all()
