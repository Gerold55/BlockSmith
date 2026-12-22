-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Torch (Craft & Ruin): a small light you can stand on the ground or put on a wall, like Minecraft's.
--   * gives off warm light (level 14). The engine also lights up the area around you while you HOLD a light source
--     (sky.set_held_light(false) turns that off), so a torch in your hand is a lantern.
--   * the flame and the rising smoke come from particles.lua (every block with "torch" in its name gets them; a wall torch's
--     flame sits where its tilted tip is).
--   * craft: coal over stick makes 4 torches. Breaking one gives it back, instantly.
--   * placing: click the TOP of a block and it stands; click the SIDE of a block and it hangs there, leaning out (the block
--     "torch_wall", turned to the way it faces: meta 0 north, 1 east, 2 south, 3 west). Nothing goes under a ceiling.
--   * when the block it stands on or hangs from is taken away (by you, an explosion, a piston, water...) it comes off and drops
--     as an item. A block it is on only needs to be something solid: air, water and plants do not hold a torch.
-- Copy this file as a pattern for your own light blocks, and for anything that hangs on walls: model + rotation = "facing" +
-- register_item_use for the placing + on_neighbor_change for letting go.
local function box(from, to)
    return { from = from, to = to, faces = {
        north = { texture = "#0", uv = { 7, 6, 9, 16 } }, south = { texture = "#0", uv = { 7, 6, 9, 16 } },
        east = { texture = "#0", uv = { 7, 6, 9, 16 } }, west = { texture = "#0", uv = { 7, 6, 9, 16 } },
        up = { texture = "#0", uv = { 7, 6, 9, 8 } }, down = { texture = "#0", uv = { 7, 14, 9, 16 } } } }
end
engine.register_model("torch_stick", { textures = { ["0"] = "torch.png" }, elements = { box({ 7, 0, 7 }, { 9, 10, 9 }) } })

-- The wall torch, written for the wall on its SOUTH side (facing north): the same stick, its foot against the wall, leaning out
-- 22.5 degrees. The engine turns it for the other walls (rotation = "facing").
local WALL_LEAN = 22.5
local lean = box({ 7, 3.5, 13 }, { 9, 13.5, 15 })
lean.rotation = { origin = { 8, 3.5, 14 }, axis = "x", angle = WALL_LEAN }
engine.register_model("torch_wall_stick", { textures = { ["0"] = "torch.png" }, elements = { lean } })

-- facing (meta) -> the direction of the wall it hangs on (dx, dz): it faces away from it
local WALL_OF_FACING = { [0] = { 0, 1 }, [1] = { -1, 0 }, [2] = { 0, -1 }, [3] = { 1, 0 } }

-- Called when a neighbour changes: if it was the block holding the torch and that is now air, water or a plant, the torch comes off
local function torch_support_check(pos, info, dx, dy, dz, name)
    if engine.is_authority and not engine.is_authority() then return end
    local f = info and info.from
    if not f or f.x ~= pos.x + dx or f.y ~= pos.y + dy or f.z ~= pos.z + dz then return end
    if engine.is_replaceable and engine.is_replaceable(f.x, f.y, f.z) then
        if engine.get_block_name(pos.x, pos.y, pos.z) ~= name then return end
        engine.set_block(pos.x, pos.y, pos.z, "air")
        if engine.drop_item then engine.drop_item("torch", 1, pos.x + 0.5, pos.y + 0.3, pos.z + 0.5) end
    end
end

engine.register_block("torch", 1.0, 0.8, 0.4, "torch_item.png", nil, {
    description = "Torch", inventory_image = "torch_item.png", placeable = true, model = "torch_stick",
    transparent = true, walkable = false, hardness = 0, drops = "torch",
    selection_box = { 0.4, 0, 0.4, 0.6, 0.65, 0.6 },
    light = 14, light_color = { 255, 217, 153 },
    groups = { torch = 1, oddly_breakable_by_hand = 3 },
    on_neighbor_change = function(pos, info) torch_support_check(pos, info, 0, -1, 0, "torch") end,
})

engine.register_block("torch_wall", 1.0, 0.8, 0.4, "torch_item.png", nil, {
    description = "Wall Torch", inventory_image = "torch_item.png", placeable = false, in_creative = false,
    model = "torch_wall_stick", rotation = "facing",
    transparent = true, walkable = false, hardness = 0, drops = "torch",
    selection_box = { 0.4, 0.2, 0.3, 0.6, 0.9, 0.95 },
    light = 14, light_color = { 255, 217, 153 },
    groups = { torch = 1, oddly_breakable_by_hand = 3 },
    on_neighbor_change = function(pos, info)
        local f = (engine.get_metadata(pos.x, pos.y, pos.z) or 0) % 4
        local w = WALL_OF_FACING[f]                      -- the way the wall is, seen from the torch
        torch_support_check(pos, info, w[1], 0, w[2], "torch_wall")
    end,
})

-- Placing: the top of a block is the normal placing (a standing torch); the side of a block hangs one on the wall
local floor = math.floor
local function place_torch(pointed)
    local under, above = pointed.under, pointed.above
    if not under or not above then return false end
    local dx, dy, dz = above.x - under.x, above.y - under.y, above.z - under.z
    if dy > 0 then return false end                                   -- on top: the usual way
    if dy < 0 then return true end                                    -- not under a ceiling
    if engine.is_replaceable and not engine.is_replaceable(above.x, above.y, above.z) then return true end
    if not engine.is_opaque(under.x, under.y, under.z) then return true end      -- (a wall torch needs a solid wall)
    local facing = (dz < 0 and 0) or (dx > 0 and 1) or (dz > 0 and 2) or 3
    engine.set_block_meta(above.x, above.y, above.z, "torch_wall", facing)
    if not (engine.is_creative and engine.is_creative()) and pointed.slot and hotbar and hotbar.set_slot then
        if (pointed.count or 1) > 1 then hotbar.set_slot(pointed.slot, "torch", pointed.count - 1)
        else hotbar.set_slot(pointed.slot, "", 0) end
    end
    return true
end
engine.register_item_use("torch", place_torch)
core_blocks = core_blocks or {}
core_blocks.place_torch = place_torch        -- (also for tests and for tools that put torches down: place_torch{ under = {x,y,z}, above = {x,y,z} })

if survival and survival.register_craft then
    survival.register_craft({ id = "core_blocks:torch", output = "torch", count = 4, recipe = { { "coal" }, { "stick" } } })
end
if creative and creative.register_tab then pcall(creative.register_tab, { name = "Torches", icon = "torch", items = { "torch" } }) end
