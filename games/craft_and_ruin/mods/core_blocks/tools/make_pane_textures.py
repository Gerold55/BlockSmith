# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Writes the glass pane side pictures: a 1px frame (top, bottom, left column), a faint translucent sheet and (glint version) one small glint.
from PIL import Image
import os
d = os.path.join(os.path.dirname(__file__), "..", "textures")
FR = (225, 242, 241, 120); FR2 = (236, 252, 251, 120)   # (a see-through frame: opaque bars made a heavy lattice on a wall of panes)
def make(glint):
    im = Image.new("RGBA", (16, 16), (214, 238, 237, 46))
    for x in range(16):
        im.putpixel((x, 0), FR); im.putpixel((x, 15), FR)
    for y in range(16):
        im.putpixel((0, y), FR); im.putpixel((15, y), FR)
    if glint:
        for (x, y) in ((2, 3), (3, 2), (2, 4), (3, 3)):
            im.putpixel((x, y), (240, 255, 255, 150))
    return im
make(True).save(os.path.join(d, "cw_glass_pane_side.png"))
make(False).save(os.path.join(d, "cw_glass_pane_side_plain.png"))
