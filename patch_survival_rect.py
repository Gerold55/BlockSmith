# Adds survival.inventory.get_rect(W,H) to games/craft_and_ruin/mods/survival/inventory.lua (lets the JEI list sit next to the window).
# Run from the repo root. Optional: JEI works without it (it then uses a strip at the screen's right edge).
import sys,shutil
p="games/craft_and_ruin/mods/survival/inventory.lua"
b=open(p,"rb").read()
nl=b"\r\n" if b"\r\n" in b else b"\n"
a=b"local function draw_stack(s, x, y, size)"
if b.count(a)!=1 or b"function inv.get_rect" in b:
    print("Nothing changed (anchor not found, or already patched)."); sys.exit(1)
shutil.copy(p,p+".bak_jei")
add=b"function inv.get_rect(W, H) local L = layout(W, H); return L.x, L.y, L.w, L.h end"+nl+nl
open(p,"wb").write(b.replace(a,add+a,1))
print("Done.")
