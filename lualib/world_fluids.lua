-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- world_fluids.lua - the fluids that flow in the world (water, lava, and any engine.register_fluid fluid) seen as the `fluid`
-- capability (docs/guides/capabilities.md), so pumps, tanks, buckets and pipes from any mod can take from and pour into the world.
--
--   local wf = require("world_fluids")
--   wf.at(pos)                       -> { fluid = "water", source = true, level = 0, falling = false, amount = 1000 } or nil
--   wf.scoop(pos, simulate)          -> "water"  (a source block was taken out of the world) or nil
--   wf.pour(pos, "lava", simulate)   -> true     (a source block was put there; it replaces air, plants and flowing fluid)
--   capabilities.get(pos, "fluid")   -> a handler for a source / flowing block (always) and for air/plants (only after wf.pourable(true))
--
-- RULES (the same as the buckets): a source block is exactly one bucket = capabilities.BUCKET (1000 mB).
--   * drain: only a SOURCE can be drained, and only a whole bucket at a time; the block is removed (an "infinite" fluid such as
--     water refills by itself, the engine's own rule).   Flowing fluid shows an amount for display but cannot be drained.
--   * fill:  only a whole bucket at a time, into air, a plant, or flowing fluid of any kind. Pouring lava onto water, etc. is left to
--     the engine's fluid reactions (engine.register_fluid_reaction).
-- Everything is a provider you can change at any time: capabilities.override("capabilities:world_fluid", ...), disable, wrap...
-- It works where the rules run (singleplayer, host, dedicated server).
local capabilities = rawget(_G, "capabilities") or require("capabilities")

local W = {}
local BUCKET = capabilities.BUCKET or 1000

-- ---- which blocks are fluid blocks (rebuilt when fluids are registered) -----------------------------------------------------
local fluid_of_block, fluid_defs = {}, {}
function W.refresh()
    fluid_of_block, fluid_defs = {}, {}
    local list = engine.list_fluids and engine.list_fluids() or {}
    for _, f in ipairs(list) do
        fluid_defs[f.name] = f
        if f.source then fluid_of_block[f.source] = f.name end
        if f.flowing then fluid_of_block[f.flowing] = f.name end
    end
end
local fresh = false
local function ensure() if not fresh then W.refresh(); fresh = true end end
do   -- fluids registered later (a mod loads after this one): look again now and then
    local events = rawget(_G, "events")
    local clock = 0
    if events and events.on then
        events.on("update", function(e) clock = clock + e.dt; if clock > 5 then clock = 0; fresh = false end end)
    end
end

function W.fluid_names() ensure(); local out = {} for n in pairs(fluid_defs) do out[#out + 1] = n end table.sort(out) return out end
function W.is_fluid_block(name) ensure(); return fluid_of_block[name] ~= nil end

local function xyz(pos, y, z)
    if type(pos) == "table" then return pos.x or pos[1], pos.y or pos[2], pos.z or pos[3] end
    return pos, y, z
end

-- What is at a position (nil when it is not fluid).
function W.at(pos)
    local x, y, z = xyz(pos)
    if not x or not engine.get_fluid then return nil end
    local f = engine.get_fluid(x, y, z)
    if not f then return nil end
    ensure()
    local spread = (fluid_defs[f.name] and fluid_defs[f.name].spread) or 7
    local amount = BUCKET
    if not f.source then amount = math.max(1, math.floor(BUCKET * (spread - f.level + 1) / (spread + 1))) end   -- for display
    return { fluid = f.name, source = f.source, level = f.level, falling = f.falling, amount = amount, block = f.block }
end

local function source_block(fluid)
    ensure()
    local d = fluid_defs[fluid]
    local b = d and d.source
    if b and engine.get_block_id and engine.get_block_id(b) ~= 0 then return b end
    return nil
end

-- Can a source be poured here? air, a plant, or flowing fluid (not a source: it is already full)
function W.can_pour(pos, fluid)
    local x, y, z = xyz(pos)
    if not x or not source_block(fluid) then return false end
    if engine.is_fluid_source and engine.is_fluid_source(x, y, z) then return false end
    return engine.is_replaceable == nil or engine.is_replaceable(x, y, z) == true
end

function W.pour(pos, fluid, simulate)
    local x, y, z = xyz(pos)
    if not W.can_pour({ x = x, y = y, z = z }, fluid) then return false end
    if not simulate then engine.set_block_meta(x, y, z, source_block(fluid), 0) end   -- a fresh source; it flows from there
    return true
end

function W.scoop(pos, simulate)
    local x, y, z = xyz(pos)
    local at = W.at({ x = x, y = y, z = z })
    if not at or not at.source then return nil end
    if not simulate then engine.set_block(x, y, z, "air") end
    return at.fluid
end

-- ---- the capability ------------------------------------------------------------------------------------------------------------
local function factory(ctx)
    return {
        tanks = 1,
        tank = function(c)
            local a = W.at(c)
            if not a then return { amount = 0, capacity = BUCKET } end
            return { fluid = a.fluid, amount = a.amount, capacity = BUCKET }
        end,
        capacity = function() return BUCKET end,
        fill = function(c, fluid, amount, simulate)
            if (amount or 0) < BUCKET then return 0 end                -- only a whole bucket goes into the world
            return W.pour(c, fluid, simulate) and BUCKET or 0
        end,
        drain = function(c, fluid, amount, simulate)
            if (amount or 0) < BUCKET then return nil end
            local a = W.at(c)
            if not a or not a.source or (fluid ~= nil and fluid ~= a.fluid) then return nil end
            W.scoop(c, simulate)
            return { fluid = a.fluid, amount = BUCKET }
        end,
        can_fill = function(c, fluid) return W.can_pour(c, fluid) end,
        can_drain = function(c) local a = W.at(c); return a ~= nil and a.source end,
    }
end

capabilities.provide({ when = function(name) return W.is_fluid_block(name) end }, "fluid", factory,
    { id = "capabilities:world_fluid", priority = -200 })

-- air and plants as places you can pour into. Off by default: with it on, every empty block next to a pipe or pump looks like a
-- tank that takes a bucket (which is what a pump wants, and what a cable/pipe network scan does not).
local pourable_on = false
function W.pourable(on)
    if on == nil then return pourable_on end
    pourable_on = on and true or false
    if pourable_on then
        capabilities.provide({ when = function(name) return name == "air" or W.extra_pourable[name] == true end }, "fluid", function(ctx)
            if not engine.is_replaceable or not engine.is_replaceable(ctx.x, ctx.y, ctx.z) then return nil end
            return factory(ctx)
        end, { id = "capabilities:world_fluid_air", priority = -210 })
    else
        capabilities.remove("capabilities:world_fluid_air")
    end
    return pourable_on
end
W.extra_pourable = {}    -- more block names that count as "empty enough" (plants, snow layers...): W.extra_pourable["tall_grass"] = true

return W
