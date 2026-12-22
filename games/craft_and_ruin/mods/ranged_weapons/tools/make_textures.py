# Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
# Draws the little pictures of the crossbow, trident and ender pearl: python3 tools/make_textures.py (needs Pillow). Run from this folder.
from PIL import Image
def img(rows, pal):
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    for y, row in enumerate(rows):
        for x, c in enumerate(row):
            if c in pal: im.putpixel((x, y), pal[c])
    return im
wood, dark, iron, light, str_ = (150, 105, 55, 255), (95, 65, 35, 255), (150, 150, 160, 255), (200, 200, 210, 255), (225, 225, 225, 255)
crossbow = img([
 "................",
 "...........dd...",
 "..........dwwd..",
 "...dd....dw.sd..",
 "..dwwd..dw..s...",
 "..dwswwwd..s....",
 "...dsiiw..s.....",
 "....diwwwd......",
 "....dwwwswd.....",
 "...dww.diwwd....",
 "..dw...d.dwwd...",
 "..d....d..dwwd..",
 "...........dd...",
 "................",
 "................",
 "................"], {"d": dark, "w": wood, "s": str_, "i": iron})
crossbow.save("textures/crossbow.png")
teal, tealdark = (80, 190, 175, 255), (40, 120, 120, 255)
trident = img([
 "..t...tt...t....",
 "..tt..tt..tt....",
 "..ttttttttt.....",
 "...tttttttt.....",
 ".....tdd........",
 ".....tdd........",
 "......dw........",
 "......dw........",
 "......dw........",
 "......dw........",
 "......dw........",
 "......dw........",
 "......dw........",
 "......dw........",
 "......dd........",
 "................"], {"t": teal, "d": tealdark, "w": wood})
trident.save("textures/trident.png")
trident_entity = img([
 "................",
 "................",
 "................",
 "................",
 "................",
 "................",
 "...tt.tt.tt.....",
 "..tttttttttt....",
 "dwwwwwwwwwwttt..",
 "dwwwwwwwwwwttt..",
 "..tttttttttt....",
 "...tt.tt.tt.....",
 "................",
 "................",
 "................",
 "................"], {"t": teal, "d": tealdark, "w": wood})
trident_entity.save("textures/trident_entity.png")
g1, g2, g3 = (20, 120, 100, 255), (40, 190, 150, 255), (170, 255, 220, 255)
pearl = img([
 "................",
 "................",
 "......gggg......",
 "....ggHHHHgg....",
 "...gHHHHHHHHg...",
 "..gHHHHLLHHHHg..",
 "..gHHHLLLHHHHg..",
 "..gHHHHLHHHHHg..",
 "..gHHHHHHHHHHg..",
 "..gHHHHHHHHHHg..",
 "...gHHHHHHHHg...",
 "....ggHHHHgg....",
 "......gggg......",
 "................",
 "................",
 "................"], {"g": g1, "H": g2, "L": g3})
pearl.save("textures/ender_pearl.png")
pearl.save("textures/ender_pearl_entity.png")
print("done")
