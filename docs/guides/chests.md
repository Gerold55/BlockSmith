# Chests and double chests (Craft & Ruin, `mods/chests`)

Wooden chests, one for every wood, made of the **real logs and planks**; two next to each other make a **double chest**.
This guide covers playing with them, modding them, and how the storage screen works.

## Playing

| | |
|---|---|
| **Craft** | 8 planks of one wood in a ring on a workbench (centre empty). Oak planks make `chest`, the others `chest_birch`, `chest_spruce`, `chest_jungle`, `chest_acacia`, `chest_dark_oak`, `chest_mangrove`, `chest_cherry`, `chest_balsa`. |
| **Open** | Right-click. 27 slots (a double chest: 54) above your own storage and hotbar. E or Esc closes it. |
| **Move items** | The inventory's own moves: left-click picks up / puts down / swaps, right-click takes half / puts one, hold a button and drag over slots to spread a stack, shift-click sends a stack to the other side (into the chest, or out to you). |
| **Double** | Put a chest beside another chest **of the same wood that faces the same way**. They join: one wide chest, one latch in the middle, 54 slots. |
| **Break** | Breaking a chest drops everything in it. Breaking one half of a double chest drops that half's items and a single chest; the other half becomes a single chest again, with its own items. |

Each half of a double chest keeps its own 27 slots (the left half, as you look at the chest, is the top three rows). That is why
splitting never loses or shuffles anything.

Not yet: opening a chest while sneaking-and-holding-a-block to place something against it, an animated lid, chest sounds of their own,
hoppers/pipes, trapped chests, locking. Sneaking does not stop two chests joining (turn the second one, or leave a gap).

On a **joined multiplayer game** the data lives where the world runs, so chests only open for the host (and in singleplayer). The chat says so.

## The look

`mods/chests/models/chest_<wood>[_left|_right].json` are written by `mods/chests/tools/make_chest_models.py`:
four corner posts of the wood's log (bark on the sides, end grain on top), recessed panels of its planks, a band of bark round the lid
seam, and a latch of end grain on the front. The models use the textures of the planks and logs themselves, so a texture pack
that repaints the planks repaints the chests. Run the script after adding a wood to `WOODS`.

## For modders

```lua
-- a chest of your own wood (block names: chest_willow, chest_willow_left, chest_willow_right)
chests.register("willow", {
    description = "Willow Chest",
    planks      = "planks_willow",       -- the block the recipe uses (8 in a ring); craft = false: no recipe
    texture     = "willow_planks.png",   -- particles, icons
    -- models = { single = "models/x.json", left = "models/x_l.json", right = "models/x_r.json" },  -- paths in your mod
})
chests.is_chest(block)    chests.info(block)        -- { wood, kind = "single"|"left"|"right", single = "chest_willow" }
chests.partner(x, y, z)                              -- x, z of the other half (nil for a single chest)
chests.slot_count(x, y, z)                           -- 27 or 54
chests.open(x, y, z)                                 -- open the screen (what right-click does)
chests.on_join(function(x, y, z) end)  chests.on_split(function(x, y, z) end)

-- the items are ordinary container data (lualib/containers.lua): works for every chest, single or half
local c = containers.at(x, y, z)
c:add("main", "apple", 3)  c:take("main", "apple", 1)  c:contents("main")  c:count("main", "apple")
loot.fill(x, y, z, "chests/my_table")                -- loot tables fill the "main" list
```

Structures place `structures.loot_container` (the plain `chest`) for their `@loot:<table>` markers, so castles, dungeons and the Rift's
vaults now hold real, openable chests. (The Rift's one-shot `rift:chest` cache still exists as a block and is used only if the
`chest` block is missing.)

### The container screen (any block)

`survival.inventory.open_container{ title, size, get, set, on_close }` shows `size` slots (a multiple of 9) above the player's
storage and hotbar. The screen only calls `get(i) -> {name, count, meta}|nil` and `set(i, stack|nil)`; where the items live is
yours to decide (the chests keep them in block data). Shift-click, dragging, halving all work on its slots. Furnaces, barrels,
shelves, backpacks (the survival "backpack" slot) can reuse it. There is no picture file for it: a plain panel is drawn.

## Tests

`python3 luarun.py mods/chests/tests/chests_test.lua` (or `lua5.4 chests_test.lua` from the tests folder) checks, on a small fake
world: the nine woods and their recipes, joining in every facing, the choice of left and right, no join for other woods / facings /
gaps, breaking a half, repairing a half whose partner vanished, the 54-slot mapping of the screen and a modder's own wood.
The screen drawing itself was checked in the client (software GL) only by looking.

## The lid

While a chest screen is open the lid lifts (closed, ajar, open) and it closes again when the screen closes. The engine has no animated
block *models*, so each stage is its own block (`chest_oak_ajar`, `chest_oak_open`, `chest_oak_left_open` ...; hidden from the creative
menu, they drop the normal chest) that the chest is swapped to with `containers.swap`, so items and facing stay. Both halves of a double
chest move together. `chests.lid_step` (default 0.07 s) is the pause between stages; `chests.set_lid(x, y, z, 0|1|2)` and
`chests.animate_lid(x, y, z, stage)` move a lid by hand. For your own wood, give `models` the extra keys `single_ajar`, `single_open`,
`left_ajar`, `left_open`, `right_ajar`, `right_open`; without them your chest just doesn't open its lid. `tools/make_chest_models.py`
writes all 81 models we ship (the lid is turned about the back edge by `STATES`).

## Facing and sounds

The engine stores a facing block's front as the way it faces, with the front toward whoever placed it, and a model's front is its north (-z)
side. So the latch is on the north face of every model file, and the halves of a double chest are told apart by the placer's side (the left
half is on the placer's left). `tools/make_chest_models.py` draws the south-latch layout and turns it with `front_north()`.

Opening a lid plays `sounds/chest_open.ogg`, closing it `sounds/chest_close.ogg` (made by `tools/make_chest_sounds.py`: a hinge creak,
a latch click and a thud, synthesised, no samples). They play where the world runs (singleplayer or the host). Swap in your own files of
the same names in your mod's `sounds/` folder, or mute them with `chests.sounds = false`.
