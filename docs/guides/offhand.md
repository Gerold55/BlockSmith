# The offhand (Swap Hands)

Like Minecraft's shield and torch slot: one extra stack held in your **other hand**.

## For players

- **F** (Settings > Controls > Actions > *Swap Hands*) swaps the stack in your hand with the one in your offhand.
- The offhand slot appears **to the left of the hotbar**, and only while something is in it. The item is also drawn in your other hand in first person (and in third person, F5).
- **Right-click** uses the offhand when your main hand has nothing to do with the click: your hand is empty, or holds a tool, a weapon or a plain item that neither places nor has a use. So with a pickaxe in your hand and torches in your offhand, right-click puts a torch down. A block, a food, a bow, a hoe or anything else with a right-click use in your main hand keeps the click.
- A torch in the offhand lights up around you, like one in your hand (the brighter of the two wins).
- There is no offhand slot on the inventory screen: you fill and empty the offhand with F only (hold a torch, press F, and it moves to the offhand; press F again to take it back). A game that wants a screen slot can set `SHOW_OFFHAND_SLOT = true` in `games/craft_and_ruin/mods/survival/inventory.lua`. On death with *keep inventory* off, the offhand stack falls with the rest.
- The offhand is saved with the world (`offhand=<item> <count> [data]` in `world.dat`).
- Creative mode: F and right-click work the same; the creative inventory screen has no offhand slot yet (put things there with F from your hand).

## For modders

```lua
local name, count, meta = hotbar.get_offhand()      -- "" and 0 when empty
hotbar.set_offhand("torch", 16)                     -- name, [count], [meta]; "" or "air" empties it
hotbar.swap_offhand()                               -- the active slot's stack <-> the offhand's
local x, y, size = hotbar.get_offhand_rect(W, H)    -- where its slot is drawn (pixels), for HUD overlays

function on_swap_hands(main_item, offhand_item)     -- optional hook; return true to stop the swap
    if main_item == "cursed_sword" then return true end
end
```

How the right-click works (so your items behave): when the offhand takes the click, the engine swaps the two stacks for the length of that click and swaps them back at the end. Everything that runs during it - `engine.register_item_use`, `on_right_click_block` (its `held` argument), `on_place`, `on_block_placed`, the stack count going down - sees the offhand's item as the held one, exactly as if the player had it in their hand. The first-person swing is the offhand's.

The main hand keeps the click when its item places (`placeable` or a multi-part block), has an `engine.register_item_use` / release handler, or is a hoe. Everything else yields to the offhand.

**Shields:** the engine gives you the slot and the item in it; blocking is a game rule. Register a shield item, then (in `survival.on_damage`) look at `hotbar.get_offhand()` while right-click is held and cancel or reduce the damage. Craft & Ruin has no shield item yet.

## Testing

`tests/render/offhand_place_probe.lua` and `tests/render/offhand_swap_save_probe.lua` are run by appending them to `mods/base/init.lua`; each header says what to expect. Checked in this version: HUD slot, hand, torch placed from the offhand while the pickaxe stays (count 7 -> 5 after two repeats), F swap, save and reload, the survival inventory slot, on OpenGL (software) and Vulkan (0 validation errors). **Not checked:** third-person view by eye, dropping the offhand on death, a real GPU.
