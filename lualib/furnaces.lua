-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- furnaces.lua - furnace definitions: what cooks into what, what burns, and furnace blocks that do it.
--
--   local furnaces = require("furnaces")
--   furnaces.register_recipe({ input = "iron_ore", output = "iron_ingot", time = 10 })      -- seconds to cook one
--   furnaces.register_recipe({ input = "sand", output = "glass", count = 1, time = 8 })
--   furnaces.register_fuel("lava_bucket", 1000, "bucket")                                   -- (leaves the bucket)
--   furnaces.register_fuel("coal", 80)                                                      -- seconds one item burns
--   furnaces.register("furnace", {                                                          -- a furnace block (and "furnace_lit")
--       description = "Furnace", texture = { top = "furnace_top.png", sides = "furnace_side.png" },
--       lit_texture = { top = "furnace_top.png", sides = "furnace_side_on.png" },
--       speed = 1,                -- how fast it cooks (2 = twice as fast)   fuel_efficiency = 1  (2 = fuel lasts twice as long)
--       light = 13,               -- light while lit
--       props = { rotation = "facing" },   -- more block properties (containers.register), e.g. so the front faces the player
--   })
--   furnaces.install()          -- (also containers.install(): once)
--
-- A furnace has three one-slot lists - "input", "fuel", "output" - in its block data (containers.lua), and these values:
--   burn (seconds of fuel left), burn_total (what the current fuel gave), cook (seconds into the current item).
-- It works once a second while a player is near, like grass spreading: the world's ABM. furnaces.step(x, y, z, dt) does
-- one step by hand (tests, a faster furnace, a mod that cooks while nobody is near).
--
--   furnaces.recipe_for(item) -> { output, count, time }      furnaces.fuel_time(item) -> seconds or 0
--   furnaces.is_lit(x, y, z)  furnaces.progress(x, y, z) -> 0..1 (the arrow)  furnaces.burn_left(x, y, z) -> 0..1 (the flame)
--   furnaces.on_smelt(fn)     fn(x, y, z, input_item, output_item, output_count) after each item is done
--   furnaces.insert(x, y, z, list, item, count) -> leftover      furnaces.take_output(x, y, z) -> item, count

local containers = require("containers")
local furnaces = {}

-- What cooks and what burns is kept by the base recipes module (lualib/recipes.lua), so every mod, a crafting screen and
-- this furnace agree. furnaces.recipes / furnaces.fuels stay as read-only views of it (furnaces.recipes[item]).
local recipes = rawget(_G, "recipes") or require("recipes")
furnaces.recipes = setmetatable({}, { __index = function(_, item)
    local r = recipes.cooking_for(item)
    return r and { output = r.output.item, count = r.output.count, time = r.time } or nil
end })
furnaces.fuels = setmetatable({}, { __index = function(_, item)
    local t = recipes.fuel_time(item)
    return t > 0 and t or nil
end })
furnaces.defs = {}         -- furnace block -> its definition (and its lit variant)
local smelt_listeners = {}
local last_step = {}        -- "x,y,z" -> when it last worked

function furnaces.register_recipe(def, output, time)
    if type(def) == "string" then def = { input = def, output = output, time = time } end
    if not def.input or not def.output then error("furnaces.register_recipe: input and output are needed") end
    recipes.register_craft{ type = "cooking", recipe = def.input, output = def.output, count = def.count or 1, cooktime = def.time or 10 }
end
furnaces.fuel_leftovers = furnaces.fuel_leftovers or {}
function furnaces.register_fuel(item, seconds, leftover)          -- leftover: what stays in the slot (an empty bucket)
    recipes.register_craft{ type = "fuel", recipe = item, burntime = seconds }
    furnaces.fuel_leftovers[item] = leftover
end
function furnaces.recipe_for(item) return furnaces.recipes[item] end
function furnaces.fuel_time(item) return recipes.fuel_time(item) end
function furnaces.on_smelt(fn) smelt_listeners[#smelt_listeners + 1] = fn end

local function def_of(name) return furnaces.defs[name] end
-- may this furnace block cook that item? (def.takes(item): a furnace for some things only)
function furnaces.takes(block, item)
    local d = furnaces.defs[block]
    return not d or not d.takes or d.takes(item) == true
end

function furnaces.is_lit(x, y, z)
    local d = def_of(engine.get_block_name(x, y, z))
    return d ~= nil and d.lit_name == engine.get_block_name(x, y, z)
end

function furnaces.progress(x, y, z)
    local h = containers.at(x, y, z)
    local item = h:stack("input", 1)
    local r = item and furnaces.recipes[item]
    if not r then return 0 end
    return math.min(1, h:number("cook", 0) / r.time)
end
function furnaces.burn_left(x, y, z)
    local h = containers.at(x, y, z)
    local total = h:number("burn_total", 0)
    return total > 0 and math.min(1, h:number("burn", 0) / total) or 0
end

function furnaces.insert(x, y, z, list, item, count) return containers.at(x, y, z):add(list, item, count or 1) end
function furnaces.take_output(x, y, z)
    local h = containers.at(x, y, z)
    local item, n = h:take_from_slot("output", 1)
    return item, n
end

-- one step of dt seconds
function furnaces.step(x, y, z, dt)
    local name = engine.get_block_name(x, y, z)
    local def = def_of(name)
    if not def then return end
    local h = containers.at(x, y, z)
    local data = h:data()
    local v = data.values
    local function num(k) return tonumber(v[k]) or 0 end
    local function slot(list) local s = data.lists[list] and data.lists[list][1]; if s and s.item ~= "" and s.count > 0 then return s end end
    local input, fuel, out = slot("input"), slot("fuel"), slot("output")
    local recipe = input and furnaces.takes(name, input.item) and furnaces.recipes[input.item]
    local can_cook = recipe and (not out or (out.item == recipe.output and out.count + recipe.count <= containers.max_stack(recipe.output)))
    local burn, burn_total, cook = num("burn"), num("burn_total"), num("cook")
    local was_lit = burn > 0

    -- light a new fuel when there is something to cook
    if burn <= 0 and can_cook and fuel then
        local seconds = furnaces.fuel_time(fuel.item) * (def.fuel_efficiency or 1)
        if seconds > 0 then
            burn, burn_total = seconds, seconds
            fuel.count = fuel.count - 1
            local leftover = furnaces.fuel_leftovers[fuel.item]
            if fuel.count <= 0 then data.lists.fuel[1] = leftover and { item = leftover, count = 1 } or { item = "", count = 0 } end
        end
    end

    local smelted
    if burn > 0 then
        burn = math.max(0, burn - dt)
        if can_cook then
            cook = cook + dt * (def.speed or 1)
            if cook >= recipe.time then
                cook = 0
                input.count = input.count - 1
                if input.count <= 0 then data.lists.input[1] = { item = "", count = 0 } end
                if out then out.count = out.count + recipe.count
                else data.lists.output[1] = { item = recipe.output, count = recipe.count } end
                smelted = { input.item, recipe.output, recipe.count }
            end
        else
            cook = math.max(0, cook - dt * 2)
        end
    else
        cook = math.max(0, cook - dt * 2)        -- (cooling down: the arrow slides back)
    end

    v.burn, v.burn_total, v.cook = burn, burn_total, cook
    engine.set_block_data(x, y, z, data)
    local lit = burn > 0
    if lit ~= (name == def.lit_name) then containers.swap(x, y, z, lit and def.lit_name or def.name) end
    if smelted then for _, fn in ipairs(smelt_listeners) do fn(x, y, z, smelted[1], smelted[2], smelted[3]) end end
    return lit
end

-- Registers the furnace block and its lit variant.
function furnaces.register(name, def)
    def = def or {}
    local lit = def.lit_name or (name .. "_lit")
    local d = { name = name, lit_name = lit, speed = def.speed or 1, fuel_efficiency = def.fuel_efficiency or 1, takes = def.takes }
    local lists = { input = 1, fuel = 1, output = 1 }
    -- what a furnace screen needs: where the three slots are, what each takes, and the flame and arrow
    local common = {
        lists = lists, on_open = def.on_open, props = def.props, sounds = def.sounds, color = def.color,
        hardness = def.hardness or 3.5, tool = def.tool or "pickaxe",
        accepts = { input = function(item) return furnaces.recipes[item] ~= nil and (not def.takes or def.takes(item)) end, fuel = function(item) return furnaces.fuels[item] ~= nil end,
                    output = function() return false end },
        quick_list = function(item) if furnaces.recipes[item] and (not def.takes or def.takes(item)) then return "input" elseif furnaces.fuels[item] then return "fuel" end end,
        ui_state = function(x, y, z) return { arrow = furnaces.progress(x, y, z), flame = furnaces.burn_left(x, y, z) } end,
        screen = def.screen or {
            title = def.description or name, height = 76,
            slots = { { "input", 1, 56, 17 }, { "fuel", 1, 56, 53 }, { "output", 1, 116, 35 } },
            draw = function(c)
                local s, u = c.s, c.ui or {}
                local fx, fy = c.x + 57 * s, c.y + 36 * s
                ui.draw_rect(fx, fy, 14 * s, 14 * s, 0.35, 0.35, 0.35, 1)                                       -- the flame
                local h = math.floor(14 * s * (u.flame or 0))
                if h > 0 then ui.draw_rect(fx, fy + 14 * s - h, 14 * s, h, 1.0, 0.55, 0.1, 1) end
                local ax, ay = c.x + 79 * s, c.y + 34 * s                                                       -- the arrow
                ui.draw_rect(ax, ay + 4 * s, 24 * s, 8 * s, 0.35, 0.35, 0.35, 1)
                local w = math.floor(24 * s * (u.arrow or 0))
                if w > 0 then ui.draw_rect(ax, ay + 4 * s, w, 8 * s, 1, 1, 1, 1) end
            end,
        },
    }
    local function variant(extra)
        local t = {}
        for k, v in pairs(common) do t[k] = v end
        for k, v in pairs(extra) do t[k] = v end
        return t
    end
    containers.register(name, variant({ props = def.props, description = def.description or name, texture = def.texture, groups = { container = 1, furnace = 1 } }))
    containers.register(lit, variant({ props = def.props, description = (def.description or name) .. " (lit)", texture = def.lit_texture or def.texture,
        light = def.light or 13, drops = name, in_creative = false, groups = { container = 1, furnace = 1 } }))
    furnaces.defs[name] = d
    furnaces.defs[lit] = d
    if engine.register_abm then
        engine.register_abm({
            label = name .. " cooks", nodenames = { name, lit }, interval = 1, chance = 1,
            action = function(x, y, z)
                if engine.is_authority and not engine.is_authority() then return end
                -- the time since this furnace last worked (the ABM comes round every few seconds, not exactly every one);
                -- at most 5 s at a time, so a furnace left behind does not cook for the whole time you were away
                local k = x .. "," .. y .. "," .. z
                local now = containers.now()
                local dt = last_step[k] and math.min(5, now - last_step[k]) or 1
                last_step[k] = now
                if dt > 0 then furnaces.step(x, y, z, dt) end
            end,
        })
    end
end

function furnaces.install() containers.install() end

return furnaces
