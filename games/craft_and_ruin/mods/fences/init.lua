-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Fences, fence gates, walls and iron bars (Craft & Ruin).
--
-- They are model blocks that draw an ARM towards every neighbour they join (the engine's connect_model, see docs/MODDING.md
-- "Models that join their neighbours"). Collision: `collision_box = true` makes you bump into just the post, and
-- `collision_height = 1.5` makes it 1.5 blocks tall so you can't jump over a fence or wall.
--
-- Labels (the `joins` property) say who joins whom:
--   "fence"  fences and fence gates          join: solid blocks, fences, gates
--   "wall"   walls                           join: solid blocks, walls, gates, fences, iron bars
--   "pane"   iron bars and glass panes       join: solid blocks, bars, panes, walls
-- Add your own fence: fences.register_fence("mymod:fence", { texture = "x.png", description = "..." }); same for walls/bars.
--
--   fences.register_fence(name, { texture, description, hardness, tool })   -- (the inventory shows the 3D model)  -> also registers name .. "_gate"
--   fences.register_wall(name, { texture, description, hardness })
--   fences.register_bars(name, { texture, inventory_image, description })

fences = fences or {}
local F = fences

local function has(name) return engine.get_block_id and engine.get_block_id(name) ~= 0 end
-- A box whose pictures are cut out of the texture where the box sits in the block, like Minecraft's default mapping: a 4-pixel post shows the
-- 4 pixel-wide strip of the planks at that place (not the whole picture squeezed into 4 pixels). `omit` lists faces to leave out (an arm has no
-- face on the end that sits against the post or the neighbour: it would only z-fight).
local function box(from, to, tex, omit)
    local x0, y0, z0, x1, y1, z1 = from[1], from[2], from[3], to[1], to[2], to[3]
    local uv = {
        north = { x0, 16 - y1, x1, 16 - y0 }, south = { x0, 16 - y1, x1, 16 - y0 },
        east = { z0, 16 - y1, z1, 16 - y0 }, west = { z0, 16 - y1, z1, 16 - y0 },
        up = { x0, z0, x1, z1 }, down = { x0, z0, x1, z1 },
    }
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do
        if not (omit and omit[s]) then faces[s] = { texture = tex, uv = uv[s] } end
    end
    return { from = from, to = to, faces = faces }
end
local function model(id, tex, elements) engine.register_model(id, { textures = { ["0"] = tex }, elements = elements }) end

-- What the up/down arms look like: a short stub between stacked posts (the north arm turned up would be a flat rail).
local function stub(id, tex, w0, w1, h)
    model(id, tex, { box({ w0, 0, w0 }, { w1, h, w1 }, "#0") })
end

local registered = {}

-- ---- fences -----------------------------------------------------------------------------------------------------------
function F.register_fence(name, def)
    local tex = def.texture
    local base = (name:gsub(":", "_"))
    model(base .. "_post", tex, { box({ 6, 0, 6 }, { 10, 16, 10 }, "#0") })
    local noend = { north = true, south = true }
    model(base .. "_arm", tex, { box({ 7, 12, 0 }, { 9, 15, 6 }, "#0", noend), box({ 7, 6, 0 }, { 9, 9, 6 }, "#0", noend) })   -- Minecraft: rails at 12..15 and 6..9
    engine.register_block(name, 0.4, 1.0, 0.4, tex, nil, {
        description = def.description or name,
        model = base .. "_post", connect_model = base .. "_arm",
        connects_to = { "solid", "fence", "wall" }, joins = "fence",
        selection_box = { 0.375, 0, 0.375, 0.625, 1, 0.625 }, collision_box = true, collision_height = 1.5,
        hardness = def.hardness or 2, tool = def.tool or "axe", transparent = true, walkable = true,
        groups = { fence = 1, flammable = 5 },
    })
    registered[name] = "fence"
    -- the gate: closed (walkable, 1.5 tall) and open (swung aside, walk-through); right-click swaps one for the other
    local gate, open = name .. "_gate", name .. "_gate_open"
    -- Minecraft's gate: two posts (x 0..2 and 14..16, y 5..16), two rails (y 6..9 and 12..15) each cut by the middle latch block (x 6..10, y 6..15)
    local gpost = function(x0) return box({ x0, 5, 7 }, { x0 + 2, 16, 9 }, "#0") end
    model(base .. "_gate", tex, {
        gpost(0), gpost(14),
        box({ 2, 6, 7 }, { 6, 9, 9 }, "#0", { west = false }), box({ 10, 6, 7 }, { 14, 9, 9 }, "#0"),
        box({ 2, 12, 7 }, { 6, 15, 9 }, "#0"), box({ 10, 12, 7 }, { 14, 15, 9 }, "#0"),
        box({ 6, 6, 7 }, { 10, 15, 9 }, "#0") })
    -- open: the two halves swing back along the posts (hinged at the posts, like Minecraft's open gate)
    local function leaf(x0) return { box({ x0, 6, 9 }, { x0 + 2, 9, 15 }, "#0"), box({ x0, 12, 9 }, { x0 + 2, 15, 15 }, "#0"), box({ x0, 6, 13 }, { x0 + 2, 15, 15 }, "#0") } end
    local og = { gpost(0), gpost(14) }
    for _, e in ipairs(leaf(0)) do og[#og + 1] = e end
    for _, e in ipairs(leaf(14)) do og[#og + 1] = e end
    model(base .. "_gate_open", tex, og)
    local function toggle(to)
        return function(pos)
            local meta = engine.get_metadata(pos.x, pos.y, pos.z)
            engine.set_block_meta(pos.x, pos.y, pos.z, to, meta)
            if engine.play_sound then pcall(engine.play_sound, to == open and "door_open" or "door_close", pos.x + 0.5, pos.y + 0.5, pos.z + 0.5) end
            return true
        end
    end
    local common = { description = (def.description or name) .. " Gate", rotation = "facing", connects_to = { "solid", "fence" }, joins = "fence", transparent = true,
        hardness = def.hardness or 2, tool = def.tool or "axe", groups = { fence_gate = 1, flammable = 5 } }
    local function props(extra) local t = {}; for k, v in pairs(common) do t[k] = v end; for k, v in pairs(extra) do t[k] = v end; return t end
    engine.register_block(gate, 1, 1, 1, tex, nil, props({ model = base .. "_gate", walkable = true,
        selection_box = { 0, 0, 0.4375, 1, 1, 0.5625 }, collision_box = true, collision_height = 1.5, on_rightclick = toggle(open) }))
    engine.register_block(open, 1, 1, 1, tex, nil, props({ model = base .. "_gate_open", walkable = false, in_creative = false,
        selection_box = { 0, 0, 0.4375, 1, 1, 0.9375 }, drops = gate, pick = gate, on_rightclick = toggle(gate) }))
    registered[gate], registered[open] = "gate", "gate"
end

-- ---- walls ------------------------------------------------------------------------------------------------------------
function F.register_wall(name, def)
    local tex = def.texture
    local base = (name:gsub(":", "_"))
    model(base .. "_post", tex, { box({ 4, 0, 4 }, { 12, 16, 12 }, "#0") })
    model(base .. "_arm", tex, { box({ 5, 0, 0 }, { 11, 14, 4 }, "#0", { north = true, south = true }) })
    engine.register_block(name, 0.5, 1.0, 0.5, tex, nil, {
        description = def.description or name,
        model = base .. "_post", connect_model = base .. "_arm",
        connects_to = { "solid", "wall", "fence", "pane" }, joins = "wall",
        selection_box = { 0.25, 0, 0.25, 0.75, 1, 0.75 }, collision_box = true, collision_height = 1.5,
        hardness = def.hardness or 2, tool = "pickaxe", walkable = true, groups = { wall = 1, stone = 1 },
    })
    registered[name] = "wall"
end

-- ---- iron bars --------------------------------------------------------------------------------------------------------
function F.register_bars(name, def)
    local tex = def.texture
    local base = (name:gsub(":", "_"))
    -- Like the pane: an arm shows the half of the bar picture next to its block edge (flipped on the far side), the post the middle columns,
    -- the top and bottom the 2px strip of the middle; short of the neighbours by a hair so nothing z-fights.
    local E = 0.02
    local function slice(u0, u1) return { texture = "#0", uv = { u0, 0, u1, 16 } } end
    local cap = { texture = "#0", uv = { 7, 7, 9, 9 } }
    local armcap = { texture = "#0", uv = { 7, 0, 9, 7 } }
    model(base .. "_none", tex, {})
    model(base .. "_post", tex, {
        { from = { 7, 0, 7 }, to = { 9, 16, 9 }, faces = { north = slice(7, 9), south = slice(7, 9), east = slice(7, 9), west = slice(7, 9) } },
        { from = { 7, 16 - E, 7 }, to = { 9, 16 - E + 0.01, 9 }, faces = { up = cap } },
        { from = { 7, E - 0.01, 7 }, to = { 9, E, 9 }, faces = { down = cap } } })
    model(base .. "_arm", tex, {
        { from = { 7, 0, 0 }, to = { 9, 16, 7 }, faces = { west = slice(0, 7), east = slice(7, 0) } },
        { from = { 7, 16 - E, 0 }, to = { 9, 16 - E + 0.01, 7 }, faces = { up = armcap } },
        { from = { 7, E - 0.01, 0 }, to = { 9, E, 7 }, faces = { down = armcap } } })
    engine.register_block(name, 0.2, 1.0, 0.2, tex, nil, {
        description = def.description or name, inventory_image = def.inventory_image, placeable = true,   -- (flat picture like Minecraft's bars, but still put down)
        model = base .. "_post", connect_model = base .. "_arm", connect_models = { up = base .. "_none", down = base .. "_none" },
        connects_to = { "solid", "pane", "wall" }, joins = "pane",
        selection_box = { 0.4375, 0, 0.4375, 0.5625, 1, 0.5625 }, collision_box = true, collision_height = 1.0,
        hardness = def.hardness or 5, tool = "pickaxe", transparent = true, walkable = true, groups = { bars = 1, metal = 1 },
    })
    registered[name] = "pane"
end

-- ---- glass panes ---------------------------------------------------------------------------------------------------
-- Panes live in core_blocks now (core_blocks/panes.lua, next to glass); fences.register_pane stays as an alias so old mods keep working.
function F.register_pane(name, def) return glass_panes.register(name, def) end

-- ---- Craft & Ruin's set --------------------------------------------------------------------------------------------------
local woods = {
    { "oak", "Oak", "planks_oak.png", "planks_oak" }, { "birch", "Birch", "planks_birch.png", "planks_birch" },
    { "spruce", "Spruce", "cw_spruce_planks.png", "planks_spruce" }, { "jungle", "Jungle", "planks_jungle.png", "planks_jungle" },
    { "dark_oak", "Dark Oak", "planks_dark_oak.png", "planks_dark_oak" },
    { "mangrove", "Mangrove", "planks_mangrove.png", "planks_mangrove" },
    { "cherry", "Cherry", "planks_cherry.png", "planks_cherry" },
    { "balsa", "Balsa", "planks_balsa.png", "planks_balsa" },
}
for _, w in ipairs(woods) do
    F.register_fence("fence_" .. w[1], { texture = w[3], description = w[2] .. " Fence" })
end
F.register_wall("wall_cobble", { texture = "cw_cobblestone.png", description = "Cobblestone Wall" })
F.register_wall("wall_stonebricks", { texture = "stone_brick.png", description = "Stone Brick Wall" })
F.register_bars("iron_bars", { texture = "iron_bars.png", description = "Iron Bars", inventory_image = "iron_bars_item.png" })

-- Crafting (the way Minecraft does it): 4 planks + 2 sticks -> 3 fences; 2 planks + 4 sticks -> 1 gate; 6 cobble -> 6 walls; 6 ingots -> 16 bars
if survival and survival.register_craft then
    local S = "stick"
    for _, w in ipairs(woods) do
        local p = w[4]
        if has(p) then
            survival.register_craft({ id = "fences:fence_" .. w[1], output = "fence_" .. w[1], count = 3,
                recipe = { { p, S, p }, { p, S, p } } })
            survival.register_craft({ id = "fences:gate_" .. w[1], output = "fence_" .. w[1] .. "_gate", count = 1,
                recipe = { { S, p, S }, { S, p, S } } })
        end
    end
    if has("cobble") then survival.register_craft({ id = "fences:wall_cobble", output = "wall_cobble", count = 6, recipe = { { "cobble", "cobble", "cobble" }, { "cobble", "cobble", "cobble" } } }) end
    if has("stonebricks") then survival.register_craft({ id = "fences:wall_stonebricks", output = "wall_stonebricks", count = 6, recipe = { { "stonebricks", "stonebricks", "stonebricks" }, { "stonebricks", "stonebricks", "stonebricks" } } }) end
    if has("iron_ingot") then survival.register_craft({ id = "fences:iron_bars", output = "iron_bars", count = 16, recipe = { { "iron_ingot", "iron_ingot", "iron_ingot" }, { "iron_ingot", "iron_ingot", "iron_ingot" } } }) end
end
