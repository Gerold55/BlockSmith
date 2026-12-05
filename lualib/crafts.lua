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
-- read-only list that screens like JEI draw from. The survival mod's crafts (survival.register_craft) and the furnace
-- recipes (lualib/furnaces.lua) are read in without either of them knowing about this file.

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
local function from_survival(emit)
    if not (survival and survival.list_recipes) then return end
    for _, c in ipairs(survival.list_recipes()) do
        local cells, w, h = {}, 1, 1
        if c.shapeless then
            local n = #(c.items or {})
            w = n <= 1 and 1 or (n <= 4 and 2 or 3); h = math.ceil(n / w)
            for i, it in ipairs(c.items) do cells[i] = it end
        else
            h = #(c.rows or {})
            for _, row in ipairs(c.rows or {}) do w = math.max(w, #row) end
            for y, row in ipairs(c.rows or {}) do
                for x = 1, w do local it = row[x]; if it and it ~= "" then cells[(y - 1) * w + x] = it end end
            end
        end
        local big = w > 2 or h > 2
        emit{ type = "crafting", title = c.shapeless and "Crafting (shapeless)" or "Crafting", w = w, h = h, cells = cells,
              output = { item = c.output, count = c.count or 1 }, stations = c.stations,
              note = (c.stations and ("Needs a " .. table.concat(c.stations, " or "))) or (big and "Needs a workbench" or nil) }
    end
end

local function from_furnaces(emit)
    local ok, furnaces = pcall(require, "furnaces")
    if not (ok and type(furnaces) == "table" and furnaces.recipes) then return end
    local names = {}
    for input in pairs(furnaces.recipes) do names[#names + 1] = input end
    table.sort(names)
    for _, input in ipairs(names) do
        local r = furnaces.recipes[input]
        emit{ type = "smelting", title = "Smelting", w = 1, h = 1, cells = { input },
              output = { item = r.output, count = r.count or 1 }, note = (r.time or 10) .. " s in a furnace" }
    end
end

sources[1] = { name = "survival", fn = from_survival }
sources[2] = { name = "furnaces", fn = from_furnaces }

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
