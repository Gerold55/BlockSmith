# Furnishings: flower pots, saddles, armor stands, paintings, gunpowder

Mod folder: `games/craft_and_ruin/mods/furnishings`. Pictures and the armor stand model are made by `tools/make_assets.py`
(run it from the mod folder; it needs Python with Pillow).

## What the player does

| Thing | How |
|---|---|
| **Flower pot** | Craft: 3 clay in a V (`clay _ clay / _ clay _`). Place it. Right-click it with a flower to plant it; right-click a planted pot with an empty hand to take the plant back. Breaking a planted pot gives you the pot and the plant. |
| **Saddle** | Craft: 3 leather over string, iron, string. Also found in the Rift's castle, tower and abyss chests. Right-click a horse or a pig holding a saddle (one is used up), then right-click it with an empty hand to get on. W/A/S/D move, the mouse steers, Ctrl gallops, Space jumps, Shift gets off. Babies can't be saddled. |
| **Armor stand** | Craft: 6 sticks and a stone. Place it on the ground. Right-click: turn it 45 degrees. Sneak + right-click: next pose (arms down, out, waving, marching). Punch: pick it up. |
| **Painting** | Craft: 8 sticks around a white wool. Right-click the side of a wall: it hangs a random picture that fits the free wall (1x1, 2x1, 1x2 or 2x2; the bigger ones need that much free wall to the right of and above the spot you clicked). Right-click a painting: next picture of the same size. Punch it: take it down. 11 pictures. |
| **Gunpowder** | Craft: coal + bone meal + sand makes 2 (there are no creepers). Also in the Rift's ruin chests. Nothing uses it yet except being a crafting item: TNT and fireworks are not made. |

## What it is NOT yet (honest list)

* **Armor stands do not show armor.** Armor is drawn by the player model only; mobs have no equipment slots in the engine. The
  stand is a posable figure for now. Showing worn armor needs an engine feature (equipment layers on entities).
* **A saddled horse does not look saddled.** The riding library supports a `saddle_model`/`saddle_texture`; no saddled picture
  has been drawn yet, so the only sign is that you can ride it.
* **Fern and grass can't go in pots**: their pictures are grey until the biome tints them and a model can't be tinted.
* Using up items (the plant, the saddle, the stand) works in singleplayer and when hosting, where the hotbar lives. On a dedicated
  server the engine has no way yet to take an item out of a joined player's hand, so pots would not use up the plant: that is
  why `consume` returns false there and nothing is placed.

## Paintings, for modders

A painting is an entity (one kind per size: `furnishings:painting_1x1`, `_2x1`, `_1x2`, `_2x2`): a flat panel one pixel thick. Its picture is
the instance's texture and is kept in `self.data.art` (saved with the world). Add a picture: make a texture the way
`tools/make_assets.py` does (`painting_texture`: width = 2 x pixels + 2, height = pixels + 1, the front art at (1,1), 16 pixels per block) and call
`furnishings.register_painting("mymod_dawn", 2, 1, "my_picture.png")`. `furnishings.place_painting({ under = {x,y,z}, above = {x,y,z} }[, art])`
hangs one from code. Only the middle block of a wide painting is aimed at (the hit box is one block wide).

## For modders

```lua
furnishings.register_pot_plant("mymod:violet", "violet.png")   -- the plant item and a 16x16 picture with a see-through background
furnishings.consume("mymod:thing")                             -- take one from the held stack (true if it worked / creative)
furnishings.POSES                                              -- armor stand animations, in the order sneak-click cycles them
```

* `furnishings:pot` is the empty pot; every plant has its own block `furnishings:pot_<name>` (a model block: the pot plus two
  crossed planes). It drops the empty pot; the plant is given back by a `block_broken` listener.
* Make anything rideable: `entities.register("mymod:donkey", riding.apply(def, { saddle = "saddle", seat_height = 1.2, speed = 5 }))`
  (see `docs/guides/entities_ext.md`, "Riding"). In the creatures mod `creatures.rideable(def, opts)` does this with the saddle item filled in.
* The horse and pig are in `creatures/animals.lua`. The old hand-written riding code (empty-handed mount) was replaced by the riding
  library: a horse now needs a saddle.

## Paintings over signs (hidden doorways)

Hold a painting and right-click a wall sign: a 2x2 painting hangs over it. Right-click the painting (not sneaking) and the click goes to the sign behind it, so the painting is the secret switch. Give the sign an action first (as an operator): `/sign teleport x y z` or `/sign toggle x1 y1 z1 x2 y2 z2` (opens, then closes, the box of blocks between the corners; at most 64 blocks). Sneak + right-click changes the picture; punching takes the painting down. Code: `furnishings.hang_over_sign(x, y, z [, art])`.

**A doorway filled with signs.** Make the doorway (1 wide, 2 high) in the wall, fill it with wall signs facing out, and right-click one of the signs with a painting: the 2x2 painting hangs on the wall's face and covers the doorway plus the wall block next to it, and the signs count as wall (a painting used to see them as a gap and refuse). Right-click the painting and the click goes to the sign you hung it on, so put the `/sign toggle` or `/sign teleport` action on that sign. A random painting placed on a wall (right-click the wall) also treats signs as wall now. Test: `tests/render/painting_door_probe.lua`.
