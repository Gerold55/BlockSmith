# Transport: boats, rails, minecarts

Mod folder: `games/craft_and_ruin/mods/transport` (pictures and models come from `tools/make_assets.py`; Pillow needed to re-make them).

## Playing

| Thing | How |
|---|---|
| **Boat** (6 woods) | Craft: 5 planks in a U (`p _ p / p p p`). Right-click water with it. Right-click the boat to get in. The mouse steers, W goes forward, Ctrl a bit faster, Shift gets out. Punch it (empty) to pick it up. It drags on land. |
| **Rail** | Craft: 6 iron ingots + a stick makes 16. Place on any block. It joins rails beside it: straight lines, corners and T-junctions. |
| **Booster rail** | Craft: 6 gold ingots, a stick and an iron ingot makes 6. A cart on it speeds up (to 12 blocks a second). |
| **Minecart** | Craft: 5 iron ingots in a U. Right-click a rail with it. Right-click the cart to sit in it. W speeds up, S brakes, Shift gets out. Punch it: a push the way you face. Sneak + punch: pick it up. At a corner it turns by itself; at the end of the line it stops. |

## What it is NOT yet

* **No slopes**: rails are flat (a cart cannot go up or down a step), and a cart never leaves a rail level.
* **No powered / detector / activator rails**, no chest or furnace carts, carts don't push each other.
* Seen working in a Linux client (cart round a corner and a booster, a boat floating); a rider's steering was not driven by a real keyboard
  there, only the library path was checked (mounting, seat). Not checked on Windows, OpenBSD or a dedicated server.

## For modders

```lua
transport.register_boat("mymod:cherry", { description = "Cherry Boat", planks = "planks_cherry" })  -- needs models/boat_<wood>.geo.json + textures (see make_assets.py)
transport.RAILS["mymod:rail_x"] = true     -- carts run on this block too (a model block you register yourself)
transport.cart_speed = 8; transport.cart_boost = 12
transport.rail_at(x, y, z)
```

* Rails are model blocks: `connect_model` is an "arm" (two rails and two ties pointing north) the engine turns toward each neighbouring block whose
  `joins` label is in `connects_to` (the same feature as fences, see `docs/guides/fences.md`).
* A cart is an entity (`transport:minecart`, `gravity = false`): its own `on_step` follows the track. At the middle of each cell it decides: straight on
  if the next cell is a rail, else a side turn, else stop. It moves in 0.2-block pieces so a slow frame cannot skip a corner.
* Boats are `riding.apply` entities (`docs/guides/entities_ext.md`, "Riding"): the engine floats them in water.

## Boat looks (added)
Boat models are built by `tools/make_assets.py` from the game's plank pictures (`planks_oak`, `cw_spruce_planks`, ...). Each has bones `oar_l` and `oar_r`; `boat.animation.json` has `idle` (slight sway) and `paddle` (alternating strokes), switched by the boat's `animate` hook. To make your own wood, add it to `PLANKS`/`WOODS` in the script and call `transport.register_boat`.
`riding.apply` takes `pose = "chair"` to make the rider sit while riding (singleplayer/host only for now).
