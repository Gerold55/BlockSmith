# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
import random, json, math, os
from PIL import Image
OUT = "/tmp/bs/games/craft_and_ruin/mods/creatures"
os.makedirs(OUT+"/models", exist_ok=True); os.makedirs(OUT+"/textures", exist_ok=True)

def mul(c, f): return tuple(max(0, min(255, int(v*f))) for v in c)
def mix(a, b, t): return tuple(int(a[i]*(1-t)+b[i]*t) for i in range(3))

def solid(c, var=0.05, seed=1):
    r = random.Random(seed)
    return lambda f,x,y,w,h: mul(c, 1+r.uniform(-var,var))
def shaded(c, var=0.05, seed=1):
    """top lighter, bottom darker"""
    r = random.Random(seed)
    k = {"up":1.08,"down":0.78,"north":1.0,"south":0.92,"east":0.9,"west":0.9}
    return lambda f,x,y,w,h: mul(c, k[f]*(1+r.uniform(-var,var)))
def over(base, fn):
    """fn(f,x,y,w,h,col)->colour or None to keep"""
    def p(f,x,y,w,h):
        c = base(f,x,y,w,h); r = fn(f,x,y,w,h,c); return c if r is None else r
    return p
def blotch(base, c2, amount=0.35, scale=3, seed=3):
    """patches of a second colour (cow / horse markings)"""
    r = random.Random(seed); cells = {}
    def p(f,x,y,w,h):
        c = base(f,x,y,w,h)
        key = (f, x//scale, y//scale)
        if key not in cells: cells[key] = r.random() < amount
        return c2 if cells[key] else c
    return p

class Model:
    def __init__(s, name, W=128):
        s.name, s.W = name, W; s.bones = []; s.cubes = []; s.pivots = {}
    def bone(s, name, parent=None, pivot=(0,0,0), rot=None):
        s.bones.append({"name": name, "parent": parent, "pivot": list(pivot), "rot": rot, "cubes": []}); s.pivots[name]=pivot
    def cube(s, bone, origin, size, paint, inflate=None, mirror=False):
        s.cubes.append(dict(bone=bone, o=list(origin), s=list(size), paint=paint, inf=inflate, mir=mirror))
    def build(s, tex_name=None, geo=True):
        W = s.W; x = y = 0; rowh = 0; rects = []
        for c in s.cubes:
            w, h, d = [max(1, math.ceil(v)) for v in (c["s"][0], c["s"][1], c["s"][2])]
            c["dim"] = (w, h, d)
            rw, rh = 2*d + 2*w, d + h
            if x + rw > W: x = 0; y += rowh; rowh = 0
            c["uv"] = [x, y]; x += rw; rowh = max(rowh, rh)
        H = y + rowh; H = (H + 7)//8*8
        s.H = H
        im = Image.new("RGBA", (W, H), (0,0,0,0))
        for c in s.cubes:
            w, h, d = c["dim"]; u, v = c["uv"]
            faces = {"up":(u+d,v,w,d),"down":(u+d+w,v,w,d),"east":(u,v+d,d,h),"north":(u+d,v+d,w,h),
                     "west":(u+d+w,v+d,d,h),"south":(u+2*d+w,v+d,w,h)}
            for f,(x0,y0,fw,fh) in faces.items():
                for yy in range(fh):
                    for xx in range(fw):
                        col = c["paint"](f,xx,yy,fw,fh)
                        if col is None: continue
                        if len(col)==3: col = tuple(col)+(255,)
                        im.putpixel((x0+xx,y0+yy), col)
        s.im = im
        for b in s.bones:
            b["cubes"] = []
        for c in s.cubes:
            bb = next(b for b in s.bones if b["name"] == c["bone"])
            e = {"origin": c["o"], "size": c["s"], "uv": c["uv"]}
            if c["inf"]: e["inflate"] = c["inf"]
            if c["mir"]: e["mirror"] = True
            bb["cubes"].append(e)
        return im
    def save(s, tex=None, texname=None):
        s.build()
        bones = []
        for b in s.bones:
            e = {"name": b["name"], "pivot": b["pivot"]}
            if b["parent"]: e["parent"] = b["parent"]
            if b["rot"]: e["rotation"] = b["rot"]
            if b["cubes"]: e["cubes"] = b["cubes"]
            bones.append(e)
        geo = {"format_version":"1.12.0","minecraft:geometry":[{"description":{"identifier":"geometry."+s.name,
              "texture_width":s.W,"texture_height":s.H,"visible_bounds_width":4,"visible_bounds_height":3,"visible_bounds_offset":[0,1,0]},"bones":bones}]}
        json.dump(geo, open(f"{OUT}/models/{s.name}.geo.json","w"), indent=1)
        s.im.save(f"{OUT}/textures/{texname or s.name}.png")
    def clear_cubes(s, im, bonenames):
        """transparent out the rectangles of all cubes in these bones (for a 'bare' texture)"""
        im = im.copy()
        for c in s.cubes:
            if c["bone"] in bonenames:
                w,h,d = c["dim"]; u,v = c["uv"]
                for yy in range(v, v+d+h):
                    for xx in range(u, u+2*d+2*w): im.putpixel((xx,yy),(0,0,0,0))
        return im

# ---------------- animations
def rot(frames): return {"rotation": {("%.2f" % t): list(v) for t, v in frames}}
def pos(frames): return {"position": {("%.2f" % t): list(v) for t, v in frames}}
def merge(*ds):
    o = {}
    for d in ds:
        for k, v in d.items(): o.setdefault(k, {}).update(v) if isinstance(v, dict) else None
    return o
def anim(length, bones, loop=True):
    return {"animation_length": length, "loop": loop, "bones": bones}
def save_anims(name, anims, model=None):
    if model is not None:
        have = {b["name"] for b in model.bones}
        for a in anims.values(): a["bones"] = {k: v for k, v in a["bones"].items() if k in have}
    json.dump({"format_version":"1.8.0","animations":{f"animation.{name}.{k}": v for k, v in anims.items()}},
              open(f"{OUT}/models/{name}.animation.json","w"), indent=1)

def swing4(amp=30, T=0.8, legs=("leg_fr","leg_bl","leg_fl","leg_br")):
    a, b, c, d = legs
    def sw(s): return rot([(0,[s*amp,0,0]),(T/2,[-s*amp,0,0]),(T,[s*amp,0,0])])
    return {a: sw(1), b: sw(1), c: sw(-1), d: sw(-1)}
def quad_anims(amp=30, T=0.8, head_bob=3, body_roll=1.5, extra_idle=None, graze=False, tail=False):
    walk = swing4(amp, T)
    walk["head"] = rot([(0,[head_bob,0,0]),(T/2,[-head_bob,0,0]),(T,[head_bob,0,0])])
    walk["body"] = rot([(0,[0,0,body_roll]),(T/2,[0,0,-body_roll]),(T,[0,0,body_roll])])
    if tail: walk["tail"] = rot([(0,[0,10,0]),(T/2,[0,-10,0]),(T,[0,10,0])])
    idle = {"head": rot([(0,[0,0,0]),(2,[4,0,0]),(4,[0,0,0])]),
            "ear_l": rot([(0,[0,0,0]),(3.0,[0,0,0]),(3.2,[0,0,-22]),(3.4,[0,0,0]),(4,[0,0,0])]),
            "ear_r": rot([(0,[0,0,0]),(1.0,[0,0,0]),(1.2,[0,0,22]),(1.4,[0,0,0]),(4,[0,0,0])])}
    if tail: idle["tail"] = rot([(0,[0,0,0]),(1,[0,14,0]),(2,[0,-14,0]),(3,[0,14,0]),(4,[0,0,0])])
    out = {"walk": anim(T, walk), "idle": anim(4.0, idle)}
    out["run"] = anim(T*0.6, {k: v for k, v in swing4(amp*1.3, T*0.6).items()})
    if graze:
        out["graze"] = anim(3.0, {"head": rot([(0,[0,0,0]),(.6,[58,0,0]),(.8,[52,0,0]),(1,[58,0,0]),(1.2,[52,0,0]),(1.4,[58,0,0]),(2.2,[58,0,0]),(3,[0,0,0])])})
    return out
