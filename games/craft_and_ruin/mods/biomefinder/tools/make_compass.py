# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Draws textures/biome_compass.png (16x16): a brass case, a dark face, a red/white needle. Run: python3 make_compass.py
from PIL import Image
im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
cx = cy = 7.5
for y in range(16):
    for x in range(16):
        d = ((x - cx) ** 2 + (y - cy) ** 2) ** .5
        if d <= 7.2:
            if d > 5.6: c = (196, 150, 58, 255) if (x + y) % 5 else (226, 182, 82, 255)   # brass rim
            else: c = (36, 52, 60, 255) if (x * 3 + y) % 7 else (46, 66, 74, 255)         # face
            im.putpixel((x, y), c)
for i in range(-4, 5):            # needle on the diagonal: red tip (north-east), pale tail
    x, y = int(cx + .5 + i * .7), int(cy + .5 - i * .7)
    im.putpixel((x, y), (214, 54, 46, 255) if i > 0 else (236, 232, 220, 255))
for x, y in ((7, 2), (8, 2), (13, 7), (13, 8), (7, 13), (8, 13), (2, 7), (2, 8)):          # N E S W ticks
    im.putpixel((x, y), (240, 214, 130, 255))
im.putpixel((7, 7), (250, 250, 250, 255)); im.putpixel((8, 8), (250, 250, 250, 255))
im.save(__file__.replace("tools/make_compass.py", "textures/biome_compass.png"))
