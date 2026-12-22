-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- snow: Minecraft's snow, built on the engine's "layers" block pattern and lualib/layers.lua.
--
--   snow            1-8 layers, each 1/8 of a block. Walk through one, climb a block-high pile. Click the top of a
--                   snow layer with snow in hand to add another. Shovel it for snowballs (1 per layer).
--   snow_block      (core_blocks) 8 layers' worth, solid
--   snowy_grass     grass with snow on it; goes back to grass when the snow is gone (core_blocks block)
--   ice / packed_ice / blue_ice   ice melts into water near bright block light; packed and blue ice never do
--   snowball        an item; 4 make a snow block, a snow block makes 4 back
--
-- Snow falls where weather.is_cold(x, z) says it's cold: while it rains or snows there, random exposed surfaces near
-- every player gain a layer, up to snow.settings.accumulate (4); on ground that is bare it always lands, on snow already there it adds another layer with a stack_chance chance (0.3). Everything is a setting:
--   snow.settings.accumulate     most layers snowfall piles up (1..8)
--   snow.settings.stack_chance   chance (0..1) that a snowfall adds a layer on top of snow already there
--   snow.settings.rate           columns tried per second near each player
--   snow.settings.radius         how far from a player (blocks)
--   snow.settings.melt_light     block light that melts snow and ice (12)
-- Other mods: snow.add_layers(x, y, z, n), snow.is_snowy(x, y, z), snow.can_snow(x, y, z), snow.on_snowfall(fn)

snow = snow or {}
local layers = require("layers")

snow.settings = snow.settings or { accumulate = 4, stack_chance = 0.3, rate = 6, radius = 40, melt_light = 12, snowfall = true }
local S = snow.settings

-- --- blocks ---

layers.register("snow", {
    description = "Snow", texture = "textures/snow.png", max = 8, soft = true,
    hardness = 0.1, tool = "shovel", groups = { snow = 1, layers = 1 },
    drops = "snowball",
    melt = { light = S.melt_light, interval = 8, chance = 4 },
})

local function item(name, desc, tex)
    engine.register_block(name, 1.0, 1.0, 1.0, "textures/" .. tex, nil, {
        hardness = 0.0, description = desc, transparent = true, walkable = false,
        inventory_image = tex, groups = { snowball = 1 },
    })
end
item("snowball", "Snowball", "snowball.png")

engine.register_block("packed_ice", 1.0, 1.0, 1.0, "textures/packed_ice.png", nil, {
    groups = { ice = 1, slippery = 1 }, description = "Packed Ice", walkable = true, behavior = "solid",
    hardness = 0.5, tool = "pickaxe",
})
engine.register_block("blue_ice", 1.0, 1.0, 1.0, "textures/blue_ice.png", nil, {
    groups = { ice = 1, slippery = 1 }, description = "Blue Ice", walkable = true, behavior = "solid",
    hardness = 2.8, tool = "pickaxe",
})

-- --- helpers ---

local function name_at(x, y, z) return engine.get_block_name(x, y, z) end

function snow.is_snowy(x, y, z)
    local n = name_at(x, y, z)
    return n == "snow" or n == "snow_block"
end

-- Can snow lie on top of (x, y, z)? A full, dry block with room above it
function snow.can_snow(x, y, z)
    local below = name_at(x, y, z)
    if below == "air" or below == "snow_block" then return false end
    if below:find("water", 1, true) or below:find("lava", 1, true) or below == "ice" then return false end
    if below == "snow" then
        local _, n = layers.get(x, y, z)
        return n < layers.max("snow")
    end
    if not engine.is_opaque(x, y, z) then return false end
    local above = name_at(x, y + 1, z)
    return above == "air" or (engine.is_replaceable and engine.is_replaceable(x, y + 1, z)) or false
end

local listeners = {}
function snow.on_snowfall(fn) listeners[#listeners + 1] = fn end

-- Put n snow layers on top of the surface block at (x, y, z); returns how many fitted
function snow.add_layers(x, y, z, n)
    n = n or 1
    local below = name_at(x, y, z)
    if below == "snow" then
        return n - layers.add(x, y, z, "snow", n)
    end
    local left = layers.add(x, y + 1, z, "snow", n)
    if below == "grass" and left < n then engine.set_block(x, y, z, "snowy_grass") end
    return n - left
end

-- --- snowy grass follows the snow ---

engine.register_abm({
    label = "grass under snow", nodenames = { "grass" }, interval = 4, chance = 2,
    action = function(x, y, z)
        if not engine.is_authority() then return end
        local above = name_at(x, y + 1, z)
        if above == "snow" or above == "snow_block" then engine.set_block(x, y, z, "snowy_grass") end
    end,
})
engine.register_abm({
    label = "snowy grass without snow", nodenames = { "snowy_grass" }, interval = 4, chance = 2,
    action = function(x, y, z)
        if not engine.is_authority() then return end
        local above = name_at(x, y + 1, z)
        if above ~= "snow" and above ~= "snow_block" then
            if engine.is_opaque(x, y + 1, z) then engine.set_block(x, y, z, "dirt")
            else engine.set_block(x, y, z, "grass") end
        end
    end,
})

-- --- ice melts into water near light ---

local function block_light(x, y, z)
    local _, r, g, b = engine.get_light(x, y, z)
    return math.max(r or 0, g or 0, b or 0)
end
engine.register_abm({
    label = "ice melts", nodenames = { "ice" }, interval = 8, chance = 4,
    action = function(x, y, z)
        if not engine.is_authority() then return end
        if block_light(x, y, z) >= S.melt_light then engine.set_block(x, y, z, "water") end
    end,
})

-- --- snowfall ---

local function precipitating()
    if not weather or not weather.get then return false end
    local name = weather.get()
    local def = name and weather.get_def and weather.get_def(name)
    local p = def and def.precipitation
    if not p or (p.intensity or 0) <= 0 then return false end
    return p.type == "snow" or p.type == "rain", p.type
end

-- the highest solid-ish block at a column near y0, or nil
local function surface(x, z, y0)
    for y = y0 + 24, y0 - 24, -1 do
        local n = name_at(x, y, z)
        if n ~= "air" and not (engine.is_replaceable and engine.is_replaceable(x, y, z) and n ~= "snow") then
            return y
        end
    end
    return nil
end

local timer = 0
events.on("update", function(e)
    local dt = e.dt
    if not S.snowfall or not engine.is_authority() then return end
    timer = timer + dt
    if timer < 1 then return end
    timer = 0
    local precip = precipitating()
    if not precip then return end
    local players = engine.get_online_players and engine.get_online_players() or {}
    for _, p in ipairs(players) do
        for _ = 1, S.rate do
            local x = math.floor(p.x + (math.random() * 2 - 1) * S.radius)
            local z = math.floor(p.z + (math.random() * 2 - 1) * S.radius)
            if weather.is_cold(x, z) then
                local y = surface(x, z, math.floor(p.y))
                if y and engine.is_outdoors(x, y + 1, z) then
                    local cur = (name_at(x, y, z) == "snow") and select(2, layers.get(x, y, z)) or 0
                    if cur < S.accumulate and snow.can_snow(x, y, z) and (cur == 0 or math.random() < S.stack_chance) then
                        if snow.add_layers(x, y, z, 1) > 0 then
                            for _, fn in ipairs(listeners) do fn(x, y, z) end
                        end
                    end
                end
            end
        end
    end
end)

-- --- hooks: breaking returns every layer ---

events.on("before_block_edit", function(e)
    layers.can_edit_block(e.player, e.x, e.y, e.z, e.old_block, e.new_block, e.old_meta, e.new_meta)
end)
events.on("block_broken", function(e)
    layers.on_block_broken(e.x, e.y, e.z, e.block, e.meta, e.player)
end)

-- --- crafting ---

if survival and survival.register_craft then
    survival.register_craft({ id = "snow:snow_block", output = "snow_block", recipe = { { "snowball", "snowball" }, { "snowball", "snowball" } } })
    survival.register_craft({ id = "snow:snowball_from_block", output = "snowball", count = 4, type = "shapeless", recipe = { "snow_block" } })
    survival.register_craft({ id = "snow:snow_layers", output = "snow", count = 6, recipe = { { "snow_block", "snow_block", "snow_block" } } })
    survival.register_craft({ id = "snow:packed_ice", output = "packed_ice", type = "shapeless",
        recipe = { "ice", "ice", "ice", "ice", "ice", "ice", "ice", "ice", "ice" } })
    survival.register_craft({ id = "snow:blue_ice", output = "blue_ice", type = "shapeless",
        recipe = { "packed_ice", "packed_ice", "packed_ice", "packed_ice", "packed_ice",
                   "packed_ice", "packed_ice", "packed_ice", "packed_ice" } })
end
