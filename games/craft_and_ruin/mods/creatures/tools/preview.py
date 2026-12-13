# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
import json, math, sys, numpy as np
from PIL import Image, ImageDraw
OUT="/tmp/bs/games/craft_and_ruin/mods/creatures"
def faces_of(o, s):
    x0,y0,z0 = o; x1,y1,z1 = x0+s[0], y0+s[1], z0+s[2]
    # name: corners in order (tl, tr, br, bl) as seen from outside
    return {
     "north": [(x1,y1,z0),(x0,y1,z0),(x0,y0,z0),(x1,y0,z0)],
     "south": [(x0,y1,z1),(x1,y1,z1),(x1,y0,z1),(x0,y0,z1)],
     "east":  [(x1,y1,z1),(x1,y1,z0),(x1,y0,z0),(x1,y0,z1)],
     "west":  [(x0,y1,z0),(x0,y1,z1),(x0,y0,z1),(x0,y0,z0)],
     "up":    [(x0,y1,z0),(x1,y1,z0),(x1,y1,z1),(x0,y1,z1)],
     "down":  [(x0,y0,z1),(x1,y0,z1),(x1,y0,z0),(x0,y0,z0)]}
def render(name, tex, size=300, yaw=215, pitch=22):
    g = json.load(open(f"{OUT}/models/{name}.geo.json"))["minecraft:geometry"][0]
    im = Image.open(f"{OUT}/textures/{tex}.png").convert("RGBA"); T = np.array(im)
    tw, th = g["description"]["texture_width"], g["description"]["texture_height"]
    polys = []
    ya, pa = math.radians(yaw), math.radians(pitch)
    for b in g["bones"]:
        for c in b.get("cubes", []):
            o, s = c["origin"], c["size"]; inf = c.get("inflate", 0) or 0
            o = [o[0]-inf, o[1]-inf, o[2]-inf]; s2 = [s[0]+2*inf, s[1]+2*inf, s[2]+2*inf]
            u, v = c["uv"]; w, h, d = [max(1, math.ceil(k)) for k in s]
            uvr = {"up":(u+d,v,w,d),"down":(u+d+w,v,w,d),"east":(u,v+d,d,h),"north":(u+d,v+d,w,h),"west":(u+d+w,v+d,d,h),"south":(u+2*d+w,v+d,w,h)}
            for fn, corners in faces_of(o, s2).items():
                pts = []
                for (x,y,z) in corners:
                    x2 = x*math.cos(ya) - z*math.sin(ya); z2 = x*math.sin(ya) + z*math.cos(ya)
                    y2 = y*math.cos(pa) - z2*math.sin(pa); z3 = y*math.sin(pa) + z2*math.cos(pa)
                    pts.append((x2, y2, z3))
                # backface: normal z
                ax,ay,_ = pts[0]; bx,by,_ = pts[1]; cx,cy,_ = pts[2]
                cross = (bx-ax)*(cy-by) - (by-ay)*(cx-bx)
                if cross > 0: continue
                depth = sum(p[2] for p in pts)/4
                polys.append((depth, pts, uvr[fn]))
    polys.sort(key=lambda p: p[0])
    allp = [p for _, pts, _ in polys for p in pts]
    minx, maxx = min(p[0] for p in allp), max(p[0] for p in allp); miny, maxy = min(p[1] for p in allp), max(p[1] for p in allp)
    sc = (size-20)/max(maxx-minx, maxy-miny, 1)
    S = 3
    canvas = np.zeros((size*S, size*S, 4), np.uint8)
    for depth, pts, (ux,uy,uw,uh) in polys:
        P = [(((x-minx)*sc+10)*S, ((maxy-y)*sc+10)*S) for x,y,_ in pts]
        xs = [p[0] for p in P]; ys = [p[1] for p in P]
        X0,X1 = int(max(0,min(xs))), int(min(size*S-1,max(xs))); Y0,Y1 = int(max(0,min(ys))), int(min(size*S-1,max(ys)))
        if X1 <= X0 or Y1 <= Y0: continue
        # affine map: P0->(0,0) P1->(1,0) P3->(0,1)
        (x0_,y0_),(x1_,y1_),(x3_,y3_) = P[0], P[1], P[3]
        M = np.array([[x1_-x0_, x3_-x0_],[y1_-y0_, y3_-y0_]])
        if abs(np.linalg.det(M)) < 1e-6: continue
        Mi = np.linalg.inv(M)
        gx, gy = np.meshgrid(np.arange(X0,X1+1)+.5, np.arange(Y0,Y1+1)+.5)
        a = Mi[0,0]*(gx-x0_) + Mi[0,1]*(gy-y0_); b_ = Mi[1,0]*(gx-x0_) + Mi[1,1]*(gy-y0_)
        mask = (a>=0)&(a<1)&(b_>=0)&(b_<1)
        tx = np.clip((ux + a*uw).astype(int), 0, T.shape[1]-1); ty = np.clip((uy + b_*uh).astype(int), 0, T.shape[0]-1)
        col = T[ty, tx]
        ok = mask & (col[...,3] > 128)
        sub = canvas[Y0:Y1+1, X0:X1+1]
        sub[ok] = col[ok]
    out = Image.fromarray(canvas).resize((size,size), Image.LANCZOS)
    bg = Image.new("RGBA", (size,size), (150,190,150,255)); bg.alpha_composite(out)
    return bg
if __name__ == "__main__":
    items = [a.split(":") for a in sys.argv[2:]]
    sheet = Image.new("RGBA", (300*min(4,len(items)), 300*((len(items)+3)//4)), (255,255,255,255))
    for i,(m,t) in enumerate(items):
        r = render(m, t); d = ImageDraw.Draw(r); d.text((6,6), t, fill=(0,0,0,255))
        sheet.paste(r, ((i%4)*300, (i//4)*300))
    sheet.save(sys.argv[1])
