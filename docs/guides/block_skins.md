# Block skins (camouflage): a block that looks like another block

Any plain full block can wear the look of another plain full block, **while staying itself**. A lamp in a stone wall can look like
stone; it still lights, a sensor still senses. Nothing is replaced: the world still holds the lamp, the skin is only the picture.

```lua
engine.set_block_skin(x, y, z, "cobble")   -- the block there is drawn as cobblestone; true if done
engine.get_block_skin(x, y, z)             -- "cobble" or nil
engine.set_block_skin(x, y, z, nil)        -- take the skin off
```

## Rules
* The **wearer** is any block with the plain cube look (not a model, door, sign, mirror, chiseled block...). Its own meta, state and
  callbacks are untouched.
* The **skin** must be a plain full block: not transparent, not an item, not a model block, not a turned block (logs, stairs, slabs
  have a facing; a skin ignores the facing so they are refused). Unknown names are refused (the call returns `false`).
* Only where the world runs (`engine.is_authority`), like `set_block_text`.
* The skin lives in the block's text (first front line `@skin=<name>`, `ChunkData.h skinName`), so it is **saved with the chunk, sent to
  joining players and updated for everybody** exactly like sign text, and it goes when the block is replaced or broken.
* The mesher (`ChunkMesh.cpp`) draws a skinned block with the skin block's own textures and face culling, so a disguised block
  merges into the wall with no seams. Collision, aiming, light and sound stay the wearer's.
* Do not write your own text on the first front line of such a block: it is read as the skin tag only if it starts with `@skin=`.

## In Copperflow
Right-click a cube part (copper lamp, proximity/door sensor, crystal lantern, echo sensor, charged block, beacon and warning lamp)
**holding a plain block** and the part wears it. Right-click with an **empty hand** to show it again (that is also how you retune a
disguised lantern). Transmitters, receivers and the thin parts (switches, plates, torches, relays) are models and cannot be
disguised yet.

## For modders
```lua
engine.register_block("secret_light", 1, 1, 1, "lamp.png", nil, {
    on_rightclick = function(pos, node, who, item)
        if item.name ~= "" then return engine.set_block_skin(pos.x, pos.y, pos.z, item.name) end   -- true = handled
    end })
```
## Checked / not checked
Checked: in the real client a lamp, a sensor and a lamp with planks drew as cobble / planks blocks in a cobble wall (screenshot),
refusal of a stick, glass and an unknown name, removal with an empty hand; the clicks went through the parts' real `on_rightclick`.
**Not checked:** a joined client seeing the skin change (uses the sign text path), saving and reloading a world with skins, real
mouse clicks, Windows and OpenBSD. Model blocks (transmitters, receivers) are not disguisable.

## Skins and changing blocks (Copperflow fix)

The engine keeps a block's skin in its block text, and drops the text when the block id changes. Copperflow parts change state by swapping to another block (`lamp_off` -> `lamp_on`), so the skin used to vanish at the first signal. `W.set` in `mods/copperflow/init.lua` now reads the skin before the swap and puts it back after. If your own mod swaps ids of a skinned block, do the same (`engine.get_block_skin` before, `engine.set_block_skin` after). Not covered yet: a piston/actuator pushing a skinned block, which moves it to a new cell without its skin.
