# Draw animation for items (draw_images)

An item picture can change while the player holds right-click, so a bow looks drawn.

```lua
engine.register_block("bow", 1, 1, 1, "textures/bow.png", nil, {
    inventory_image = "bow.png",
    draw_images = { "bow_pull_0.png", "bow_pull_1.png", "bow_pull_2.png" },  -- first = barely drawn, last = full draw
    draw_time = 1.0,                                                          -- seconds to a full draw
})
```

- The stage is `floor(held / draw_time * #draw_images)`, clamped to the last picture.
- It applies to items that have a release handler (`engine.register_item_release`, which `ranged.register_bow` sets up), so the hold is tracked.
- Shown in the hotbar slot and the first-person hand. Not shown in the inventory screen or on dropped items.
- Example: games/craft_and_ruin/mods/ranged_weapons (textures bow_pull_0..2.png).
