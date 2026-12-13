-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Torch (Craft & Ruin): a small standing light.
--   * gives off warm light (level 14). The engine also lights up the area around you while you HOLD a light source
--     (sky.set_held_light(false) turns that off), so a torch in your hand is a lantern.
--   * the flame and the rising smoke come from particles.lua (every block with "torch" in its name gets them).
--   * craft: coal over stick makes 4 torches. Breaking one gives it back, instantly.
-- Copy this file as a pattern for your own light blocks: model + `light` + `light_color`.
local function box(from, to)
    return { from = from, to = to, faces = {
        north = { texture = "#0", uv = { 7, 6, 9, 16 } }, south = { texture = "#0", uv = { 7, 6, 9, 16 } },
        east = { texture = "#0", uv = { 7, 6, 9, 16 } }, west = { texture = "#0", uv = { 7, 6, 9, 16 } },
        up = { texture = "#0", uv = { 7, 6, 9, 8 } }, down = { texture = "#0", uv = { 7, 14, 9, 16 } } } }
end
engine.register_model("torch_stick", { textures = { ["0"] = "torch.png" }, elements = { box({ 7, 0, 7 }, { 9, 10, 9 }) } })

engine.register_block("torch", 1.0, 0.8, 0.4, "torch_item.png", nil, {
    description = "Torch", inventory_image = "torch_item.png", placeable = true, model = "torch_stick",
    transparent = true, walkable = false, hardness = 0, drops = "torch",
    selection_box = { 0.4, 0, 0.4, 0.6, 0.65, 0.6 },
    light = 14, light_color = { 255, 217, 153 },
    groups = { torch = 1, oddly_breakable_by_hand = 3 },
})

if survival and survival.register_craft then
    survival.register_craft({ id = "core_blocks:torch", output = "torch", count = 4, recipe = { { "coal" }, { "stick" } } })
end
if creative and creative.register_tab then pcall(creative.register_tab, { name = "Torches", icon = "torch", items = { "torch" } }) end
