-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- crafts.lua: one list of every recipe in the game, whichever mod owns it.
--
--   local crafts = require("crafts")
--   crafts.list()                  -> every recipe:  { type, title, w, h, cells, output = { item, count }, note, stations }
--   crafts.list("smelting")        -> only one kind ("crafting", "smelting", or a kind a mod made up)
--   crafts.for_output("bread")     -> the recipes that make an item
--   crafts.uses_of("wheat")        -> the recipes an item goes into
--   crafts.add({ type = "brewing", title = "Brewing", cells = { "water_bottle", "nether_wart" }, w = 2, h = 1,
--                output = { item = "potion", count = 1 }, note = "20 s" })
--   crafts.add_source("mymod", function(emit) emit{ ... } end)    -- a mod that keeps its own recipe table
--   crafts.remove_source("mymod");   crafts.refresh();   crafts.on_change(function() end)
--
-- A recipe's cells are the grid row by row (w * h names, nil or "" = empty). Nothing here crafts anything: it is the
-- read-only list that screens like JEI draw from. It reads the base recipes module (lualib/recipes.lua), which holds every
-- recipe: crafting grids, furnaces and any kind a mod made up.

local crafts = {}
local sources = {}          -- { name, fn }, in the order they were added
local cache = nil
local listeners = {}

local function changed()
    cache = nil
    for _, fn in ipairs(listeners) do pcall(fn) end
end

-- A recipe as the screens want it, or nil when it is not usable
local function normalize(r)
    if type(r) ~= "table" or type(r.cells) ~= "table" then return nil end
    local out = r.output
    if type(out) == "string" then out = { item = out, count = 1 } end
    if type(out) ~= "table" or not out.item or out.item == "" then return nil end
    local n = 0
    for i in pairs(r.cells) do if type(i) == "number" and i > n then n = i end end
    local w = r.w or 1
    local h = r.h or math.max(1, math.ceil(n / w))
    return { type = r.type or "crafting", title = r.title or r.type or "Recipe", w = w, h = h, cells = r.cells,
             output = { item = out.item, count = out.count or 1 }, note = r.note, stations = r.stations }
end

-- ---- the recipes the game already has ------------------------------------------------------------------
-- Everything registered with the base recipes module (lualib/recipes.lua): crafting grids, cooking, and any recipe type a
-- mod made up. Fuel is not a recipe you make, so it is left out.
local function from_recipes(emit)
    local rec = rawget(_G, "recipes")
    if not rec then return end
    for _, r in ipairs(rec.list()) do
        if r.type == "shaped" or r.type == "shapeless" then
            local w, h, cells = 1, 1, {}
            if r.type == "shapeless" then
                local n = #r.ingredients
                w = n <= 1 and 1 or (n <= 4 and 2 or 3); h = math.ceil(n / w)
                for i, it in ipairs(r.ingredients) do cells[i] = it end
            else
                w, h = r.w, r.h
                for i, it in ipairs(r.cells) do if it ~= "" then cells[i] = it end end
            end
            local big = w > 2 or h > 2
            emit{ type = "crafting", title = r.type == "shapeless" and "Crafting (shapeless)" or "Crafting", w = w, h = h, cells = cells,
                  output = { item = r.output.item, count = r.output.count }, stations = r.stations,
                  note = (r.stations and ("Needs a " .. table.concat(r.stations, " or "))) or (big and "Needs a workbench" or nil) }
        elseif r.type == "cooking" then
            emit{ type = "smelting", title = "Smelting", w = 1, h = 1, cells = { r.input },
                  output = { item = r.output.item, count = r.output.count }, note = (r.time or 10) .. " s in a furnace" }
        elseif r.type ~= "fuel" and r.output then
            emit{ type = r.type, title = r.title or r.type, w = 1, h = 1, cells = { r.input or (r.ingredients and r.ingredients[1]) },
                  output = { item = r.output.item, count = r.output.count }, note = r.note }
        end
    end
end

sources[1] = { name = "recipes", fn = from_recipes }

-- ---- the API ---------------------------------------------------------------------------------------------
function crafts.add_source(name, fn)
    for _, s in ipairs(sources) do if s.name == name then s.fn = fn; changed(); return end end
    sources[#sources + 1] = { name = name, fn = fn }
    changed()
end

function crafts.remove_source(name)
    for i, s in ipairs(sources) do if s.name == name then table.remove(sources, i); changed(); return true end end
    return false
end

local fixed = {}
function crafts.add(recipe) fixed[#fixed + 1] = recipe; changed() end

function crafts.refresh() changed() end
function crafts.on_change(fn) listeners[#listeners + 1] = fn end

local function build()
    local all, by_out, by_in = {}, {}, {}
    local function emit(r)
        r = normalize(r)
        if not r then return end
        all[#all + 1] = r
        local o = r.output.item
        by_out[o] = by_out[o] or {}; by_out[o][#by_out[o] + 1] = r
        local seen = {}
        for i = 1, r.w * r.h do
            local it = r.cells[i]
            if it and it ~= "" and not seen[it] then
                seen[it] = true
                by_in[it] = by_in[it] or {}; by_in[it][#by_in[it] + 1] = r
            end
        end
    end
    for _, s in ipairs(sources) do
        local ok, err = pcall(s.fn, emit)
        if not ok then print("[crafts] source '" .. s.name .. "' failed: " .. tostring(err)) end
    end
    for _, r in ipairs(fixed) do emit(r) end
    cache = { all = all, out = by_out, inp = by_in }
    return cache
end

local function data() return cache or build() end

function crafts.list(kind)
    local all = data().all
    if not kind then return all end
    local out = {}
    for _, r in ipairs(all) do if r.type == kind then out[#out + 1] = r end end
    return out
end
function crafts.for_output(item) return data().out[item] or {} end
function crafts.uses_of(item) return data().inp[item] or {} end

return crafts
