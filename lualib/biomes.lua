-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- biomes.lua - what biomes exist, where they like to be, and what they are called.
--
-- A game's terrain code decides which biome a place gets. This registry is the shared, DATA side of it, so other mods
-- (structures, mob spawns, plants, weather) can ask "what is this biome like?" without knowing the game's mapgen:
--
--   biomes.register("mymod:cherry_grove", {
--       title = "Cherry Grove",
--       temperature = { 0.0, 0.5 },          -- climate, each -1..1 : a number (a point) or { min, max } (a range)
--       humidity = { 0.1, 0.6 },
--       continentalness = { 0.1, 1 },        -- sea (-1) .. inland (1)       (optional)
--       erosion = { -1, 0.3 },               -- flat (-1) .. rugged (1)      (optional)
--       y = { 55, 140 },                     -- heights it can occur at      (optional)
--       tags = { "forest", "overworld" },    -- anything you like; "#forest" is how rules ask for it
--       weight = 1,                          -- picks between biomes that fit equally well
--       surface = { top = "grass", filler = "dirt", stone = "stone", depth = 3 },   -- optional: used by the simple mapgen
--   })
--
--   biomes.get(id)  biomes.list()  biomes.list({ tag = "forest" })  biomes.has_tag(id, "forest")  biomes.tags(id)
--   biomes.matches(id, "plains") / biomes.matches(id, "#forest") / biomes.matches(id, { "plains", "#snowy" })
--   biomes.pick({ temperature = 0.2, humidity = 0.4, continentalness = 0.5 }, { tag = "overworld" }) -> "mymod:cherry_grove"
--
-- Ids: a mod's own biomes are namespaced (`mymod:cherry_grove`). A game that already names biomes plainly ("plains",
-- "desert") may declare them under those names with biomes.declare (same fields) - no namespace needed.
--
-- A biome registered with a `surface` is also given to the engine's simple mapgen (engine.register_biome), with
-- heat_point / humidity_point worked out from its climate. Games with their own generate_chunk ignore that.

local registry = require("registry")
local biomes = {}
biomes.version = 1

local Kind = registry.kind("biome", { legacy = true })      -- plain names allowed, namespaced ones preferred

local function range(v, lo, hi)
    if v == nil then return nil end
    if type(v) == "number" then return { v, v } end
    if type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" then return { math.min(v[1], v[2]), math.max(v[1], v[2]) } end
    error("biomes: climate values are a number or { min, max }", 3)
end

local function check(def)
    if type(def) ~= "table" then error("biomes.register(id, def): def is a table", 3) end
    for _, k in ipairs({ "temperature", "humidity", "continentalness", "erosion", "y" }) do
        if def[k] ~= nil then def[k] = range(def[k]) end
    end
    -- any climate parameter at all: parameters = { temperature = { 0, 1 }, magic = 0.4 }. The five usual ones may sit at the top.
    def.parameters = def.parameters or {}
    for _, k in ipairs({ "temperature", "humidity", "continentalness", "erosion", "weirdness" }) do
        if def[k] ~= nil and def.parameters[k] == nil then def.parameters[k] = def[k] end
    end
    for k, v in pairs(def.parameters) do def.parameters[k] = range(v) end
    if def.tags ~= nil then
        if type(def.tags) ~= "table" then error("biomes.register: tags is a list of words", 3) end
        local set = {}
        for _, t in ipairs(def.tags) do set[tostring(t):gsub("^#", "")] = true end
        def._tagset = set
    else
        def._tagset = {}
    end
    def.weight = tonumber(def.weight) or 1
end

local function to_engine(id, def)
    if not (def.surface and def.surface.top and engine and engine.register_biome) then return end
    local t, h = def.temperature, def.humidity
    local mid = function(r) return r and (r[1] + r[2]) / 2 or 0 end
    local ok, err = engine.register_biome({
        name = id,
        node_top = def.surface.top, node_filler = def.surface.filler, node_stone = def.surface.stone,
        depth_top = def.surface.depth_top, depth_filler = def.surface.depth,
        heat_point = math.floor((mid(t) + 1) * 50 + 0.5), humidity_point = math.floor((mid(h) + 1) * 50 + 0.5),
        y_min = def.y and def.y[1], y_max = def.y and def.y[2],
    })
    if ok == false then print("[Biomes] " .. id .. ": " .. tostring(err)) end
end

function biomes.register(id, def, opts)
    check(def)
    local r = Kind.register(id, def, opts)
    to_engine(id, def)
    return r
end
function biomes.declare(id, def) return biomes.register(id, def, { legacy = true }) end

function biomes.get(id) return Kind.get(id) end
function biomes.has(id) return Kind.has(id) end
function biomes.override(id, changes) return Kind.override(id, changes) end

function biomes.has_tag(id, tag)
    local d = Kind.get(id)
    return d ~= nil and d._tagset ~= nil and d._tagset[(tostring(tag):gsub("^#", ""))] == true
end
function biomes.tags(id)
    local d = Kind.get(id)
    local out = {}
    if d and d.tags then for _, t in ipairs(d.tags) do out[#out + 1] = (tostring(t):gsub("^#", "")) end end
    return out
end

function biomes.list(filter)
    local out = {}
    for _, id in ipairs(Kind.list()) do
        local ok = true
        if type(filter) == "table" and filter.tag then ok = biomes.has_tag(id, filter.tag) end
        if ok then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end

-- does this biome answer to `want`? want: a name, "#tag", or a list of those
function biomes.matches(id, want)
    if want == nil then return true end
    if type(want) == "string" then want = { want } end
    local canon = id
    for _, w in ipairs(want) do
        if w == "*" or w == canon then return true end
        if w:sub(1, 1) == "#" then
            if biomes.has_tag(canon, w) then return true end
        elseif Kind._aliases and Kind._aliases[w] == canon then
            return true
        end
    end
    return false
end

-- distance of a number to a range (0 inside it)
local function gap(v, r)
    if not r or v == nil then return 0 end
    if v < r[1] then return r[1] - v end
    if v > r[2] then return v - r[2] end
    return 0
end

-- how far `climate` ({ name = number }) is from a biome's region: 0 inside it; squares add up. Parameters the biome does not
-- mention do not matter; `offset` and `weight_param`-free: the plain Minecraft idea of "the closest biome".
function biomes.distance(def, climate)
    local dist = 0
    for k, r in pairs(def.parameters or {}) do
        local g = gap(climate[k], r)
        dist = dist + g * g * (def.sharpness and def.sharpness[k] or 1)
    end
    if climate.y and def.y then local g = gap(climate.y, def.y) / 64; dist = dist + g * g end
    return def, dist
end

-- the biome whose region `climate` falls in or is nearest to (weight breaks a tie). nil when none is registered.
function biomes.pick(climate, filter)
    local best, best_d, best_w
    for _, id in ipairs(biomes.list(filter)) do
        local d = Kind.get(id)
        local _, dist = biomes.distance(d, climate)
        if best == nil or dist < best_d - 1e-9 or (math.abs(dist - best_d) <= 1e-9 and d.weight > best_w) then
            best, best_d, best_w = id, dist, d.weight
        end
    end
    return best, best_d
end

return biomes
