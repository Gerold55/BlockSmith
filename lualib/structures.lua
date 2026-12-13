-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- structures.lua - buildings, ruins and villages: drawn as text or JSON, placed by hand or by the world generator.
--
-- A STRUCTURE is a template (the blocks) plus rules (where it may appear):
--
--   structures.register("mymod:hut", {
--       template = {
--           palette = { ["#"] = "planks", ["."] = "air", ["g"] = "glass", ["D"] = { "door_s", "door_w", "door_n", "door_e" } },
--           layers = {                      -- from the floor up; each layer is rows (north to south) of characters (west to east)
--               { "#####", "#####", "#####" },                    -- layer 1: the floor
--               { "#####", "#...D", "#####" },                    -- layer 2: walls
--               { "#ggg#", "#...#", "#ggg#" },
--               { "#####", "#####", "#####" },                    -- roof
--           },
--       },
--       -- or:  file = "structures/hut.json"   (the same table as JSON, path inside your mod)
--       generate = {                        -- leave this out for a structure you only place by hand
--           biomes = { "plains", "#forest" },  -- names or #tags (see biomes.lua); nil = anywhere
--           spacing = 96,                   -- one chance in every 96 x 96 block square...
--           separation = 24,                -- ...never nearer than 24 blocks to the next square's
--           chance = 0.5,                   -- ...and only half the squares get one
--           rotate = true,                  -- random turn (4 ways);  mirror = true also flips left-right
--           max_slope = 3,                  -- how uneven the ground may be under it (blocks)
--           foundation = "cobble",          -- what fills the gap under it on a slope
--           ground = "surface",             -- "surface" (default), or "underground" with y = { 10, 40 }
--       },
--   })
--
-- Characters: a palette entry is a block name, "air" (clears), a list of FOUR names (one per turn: north/east/south/west
-- facing blocks, so doors and stairs follow the building), or "@kind" (a spawn marker, see "Spawns"). A character that is not
-- in the palette (use a space) leaves whatever was there.  The template faces +z (south) with its front, turn 0.
--
-- By hand, in a running world:
--
--   structures.place("mymod:hut", x, y, z, { rotation = 1, mirror = false })    -- (x, y, z) = the corner, y = the floor layer
--   structures.size("mymod:hut") -> w, h, d          structures.blocks("mymod:hut") -> list of { x, y, z, name }
--
-- Villages (many buildings round a centre, paths between them):
--
--   structures.register_village("mymod:village", {
--       center = "mymod:well",                                 -- a structure id
--       buildings = { { "mymod:house", 6 }, { "mymod:farm", 3 }, { "mymod:hut", 2 } },     -- { id, weight }
--       count = { 5, 10 },  radius = 36,  path = "gravel",
--       generate = { biomes = { "plains", "savanna", "desert" }, spacing = 320, separation = 160, chance = 0.6 },
--       styles = { { biomes = { "desert" }, swap = { planks = "sandstone", log_oak = "sandstone" } } },   -- other looks, by biome
--   })
--
-- In the world generator (once, at the end of your generate_chunk):
--
--   structures.generate(chunk, chunk_x, chunk_z, { seed = world_seed, height = get_surface_height, biome = get_biome })
--
-- A chunk builds the parts of every nearby structure that fall inside it, from the same dice, so a house on a chunk border is
-- whole and nothing is cut off. The same structure always appears in the same place for a seed.
--
-- Finding them:  structures.find("mymod:village", x, z [, radius]) -> { x, z, rotation } or nil     (what /locate uses)
--
-- Chests: "@loot:chest/village" in the palette puts a container block there (structures.loot_container, default "chest") and fills it from
-- the loot table "chest/village" (loot.lua) the first time the area is loaded near a player - so every chest differs.
--
-- Spawns: a "@kind" in a template places a marker block; the first time the area is loaded near a player the marker turns
-- into air and structures.on_marker(kind, function(x, y, z) ... end) runs (spawn villagers, fill a chest...).

local registry = require("registry")
local structures = {}
structures.version = 1

local Kind = registry.kind("structure")      -- ids: namespace:name
local markers = {}                           -- kind -> { fns }
local marker_blocks = {}                     -- kind -> block name
local marker_abms = {}
local warned = {}

local function warn(key, text)
    if warned[key] then return end
    warned[key] = true
    print("[Structures] " .. text)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Random numbers that every chunk agrees on
-- ---------------------------------------------------------------------------------------------------------------
local MASK = 0x7fffffff
local function mix(a, b, c, d)
    local h = (a * 374761393 + b * 668265263 + c * 2147483647 + d * 1274126177) & 0xffffffff
    h = ((h ~ (h >> 13)) * 1274126177) & 0xffffffff
    h = (h ~ (h >> 16)) & 0xffffffff
    h = ((h ~ (h >> 15)) * 2246822519) & 0xffffffff
    return (h ~ (h >> 13)) & MASK
end
local function unit(a, b, c, d) return mix(a, b, c, d) / MASK end
structures._mix, structures._unit = mix, unit

local function name_salt(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) & 0x7fffffff end
    return h
end

-- ---------------------------------------------------------------------------------------------------------------
-- Templates
-- ---------------------------------------------------------------------------------------------------------------
local install_loot_marker
local function marker_name(kind)
    local n = marker_blocks[kind]
    if n then return n end
    if kind:sub(1, 5) == "loot:" then install_loot_marker(kind) end
    n = "structures_marker_" .. kind:gsub("[^%w]", "_")
    marker_blocks[kind] = n
    if engine and engine.register_block and engine.get_block_id and (engine.get_block_id(n) or 0) == 0 then
        engine.register_block(n, 1, 0, 1, "structures_marker.png", nil,
            { description = "Spawn marker (" .. kind .. ")", walkable = false, transparent = true, hardness = 0, drops = "" })
    end
    if engine and engine.register_abm and not marker_abms[kind] then
        marker_abms[kind] = true
        engine.register_abm({
            nodenames = { n }, interval = 1, chance = 1,
            radius = structures.marker_radius,       -- chunks around a player: markers fill well before anyone can see them
            action = function(x, y, z)
                engine.set_block(x, y, z, "air")
                for _, fn in ipairs(markers[kind] or {}) do
                    local ok, err = pcall(fn, x, y, z)
                    if not ok then print("[Structures] marker '" .. kind .. "': " .. tostring(err)) end
                end
            end,
        })
    end
    return n
end

structures._marker_name = marker_name       -- (for tests)

-- turns a template table into a flat list { x, y, z, name = "..." | names = { 4 names } } (x east, y up, z south, from 0)
local function compile(id, t)
    if type(t) ~= "table" then error("structure '" .. id .. "': template is a table", 4) end
    local out, w, h, d = {}, 0, 0, 0
    if t.layers then
        local pal = t.palette or {}
        for y, layer in ipairs(t.layers) do
            if type(layer) ~= "table" then error("structure '" .. id .. "': each layer is a list of row strings", 4) end
            h = math.max(h, y)
            for z, row in ipairs(layer) do
                d = math.max(d, z)
                for x = 1, #row do
                    local ch = row:sub(x, x)
                    local entry = pal[ch]
                    if entry == nil and ch ~= " " then
                        error(string.format("structure '%s': the character '%s' (layer %d, row %d) is not in the palette", id, ch, y, z), 4)
                    end
                    if entry ~= nil and entry ~= false then
                        w = math.max(w, x)
                        local b = { x = x - 1, y = y - 1, z = z - 1 }
                        if type(entry) == "table" then
                            if #entry ~= 4 then error("structure '" .. id .. "': a palette list needs 4 names (one per turn)", 4) end
                            b.names = entry
                        elseif type(entry) == "string" then
                            if entry:sub(1, 1) == "@" then b.marker = entry:sub(2); b.name = marker_name(b.marker) else b.name = entry end
                        else
                            error("structure '" .. id .. "': palette values are names, lists of 4 names or false", 4)
                        end
                        out[#out + 1] = b
                    end
                end
            end
        end
        w = math.max(w, t.width or 0); d = math.max(d, t.depth or 0); h = math.max(h, t.height or 0)
    elseif t.blocks then
        for _, b in ipairs(t.blocks) do
            local x, y, z, name = b.x or b[1], b.y or b[2], b.z or b[3], b.name or b[4]
            if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or type(name) ~= "string" then
                error("structure '" .. id .. "': blocks are { x, y, z, name }", 4)
            end
            w, h, d = math.max(w, x + 1), math.max(h, y + 1), math.max(d, z + 1)
            local e = { x = x, y = y, z = z }
            if name:sub(1, 1) == "@" then e.marker = name:sub(2); e.name = marker_name(e.marker) else e.name = name end
            out[#out + 1] = e
        end
        w = math.max(w, t.width or 0); d = math.max(d, t.depth or 0); h = math.max(h, t.height or 0)
    else
        error("structure '" .. id .. "': the template needs layers (with a palette) or blocks", 4)
    end
    if #out == 0 then error("structure '" .. id .. "': the template is empty", 4) end
    if #out > 200000 then error("structure '" .. id .. "': the template is too big", 4) end
    return { list = out, w = w, h = h, d = d }
end

local function load_file(id, path)
    local ok, json = pcall(require, "json")
    if not ok or not (engine and engine.read_mod_file) then error("structure '" .. id .. "': JSON support is missing", 4) end
    local text, why = engine.read_mod_file(path)
    if not text then error("structure '" .. id .. "': cannot read " .. path .. " (" .. tostring(why) .. ")", 4) end
    local t, err = json.decode(text)
    if not t then error("structure '" .. id .. "': " .. path .. ": " .. tostring(err), 4) end
    return t
end

local compiled = {}      -- id -> compiled template
local variants = {}      -- id|rotation|mirror|swap -> list

local function get_compiled(id)
    local c = compiled[id]
    if c then return c end
    local def = Kind.get(id)
    if not def then error("structures: no structure called '" .. tostring(id) .. "'", 3) end
    local t = def.template or (def.file and load_file(id, def.file))
    if not t then error("structure '" .. id .. "' has no template or file", 3) end
    c = compile(id, t)
    compiled[id] = c
    return c
end

-- the blocks of a template turned `rotation` times (0..3) quarter turns, optionally mirrored, names swapped for another look
local function swap_key(swap)
    if not swap then return nil end
    local keys = {}
    for k in pairs(swap) do keys[#keys + 1] = k end
    table.sort(keys)
    for i, k in ipairs(keys) do keys[i] = k .. "=" .. tostring(swap[k]) end
    return table.concat(keys, ";")
end

local function oriented(id, rotation, mirror, swap, swapkey)
    local key = id .. "|" .. rotation .. "|" .. (mirror and 1 or 0) .. "|" .. (swapkey or "")
    local v = variants[key]
    if v then return v end
    local c = get_compiled(id)
    local w, d = c.w, c.d
    local list = {}
    for i, b in ipairs(c.list) do
        local x, z = b.x, b.z
        if mirror then x = w - 1 - x end
        local nx, nz
        if rotation == 0 then nx, nz = x, z
        elseif rotation == 1 then nx, nz = d - 1 - z, x
        elseif rotation == 2 then nx, nz = w - 1 - x, d - 1 - z
        else nx, nz = z, w - 1 - x end
        local name = b.name
        if b.names then name = b.names[(rotation % 4) + 1] end
        if swap and swap[name] then name = swap[name] end
        list[i] = { x = nx, y = b.y, z = nz, name = name, marker = b.marker }
    end
    local sw, sd = w, d
    if rotation % 2 == 1 then sw, sd = d, w end
    v = { list = list, w = sw, h = c.h, d = sd }
    variants[key] = v
    return v
end

-- ---------------------------------------------------------------------------------------------------------------
-- Registering
-- ---------------------------------------------------------------------------------------------------------------
local function check_generate(id, g)
    if g == nil then return end
    if type(g) ~= "table" then error("structures.register('" .. id .. "'): generate is a table", 3) end
    if g.spacing ~= nil and (type(g.spacing) ~= "number" or g.spacing < 8) then error("structures.register('" .. id .. "'): generate.spacing is a number of blocks, at least 8", 3) end
    if g.separation ~= nil and (type(g.separation) ~= "number" or g.separation < 0 or (g.spacing and g.separation >= g.spacing)) then
        error("structures.register('" .. id .. "'): generate.separation must be smaller than spacing", 3)
    end
    if g.ground ~= nil and g.ground ~= "surface" and g.ground ~= "underground" then error("structures.register('" .. id .. "'): generate.ground is \"surface\" or \"underground\"", 3) end
end

function structures.register(id, def, opts)
    if type(def) ~= "table" then error("structures.register(id, def): def is a table", 2) end
    check_generate(id, def.generate)
    compiled[id] = nil
    for k in pairs(variants) do if k:sub(1, #id + 1) == id .. "|" then variants[k] = nil end end
    -- Built right now: a mistake is reported with the mod's file and line, and spawn markers are registered while the mods
    -- load (every Lua state - the game's and the world generators' - then has the same blocks).
    local t = def.template or (def.file and load_file(id, def.file))
    if not t then error("structures.register('" .. id .. "'): give a template or a file", 2) end
    local c = compile(id, t)
    local r = Kind.register(id, def, opts)
    compiled[id] = c
    return r
end

function structures.register_village(id, def, opts)
    if type(def) ~= "table" or type(def.center) ~= "string" or type(def.buildings) ~= "table" then
        error("structures.register_village(id, { center = id, buildings = { { id, weight }... }, ... })", 2)
    end
    def.village = true
    def.generate = def.generate or {}
    def.generate.spacing = def.generate.spacing or 320
    def.generate.separation = def.generate.separation or math.floor(def.generate.spacing / 2)
    check_generate(id, def.generate)
    return Kind.register(id, def, opts)
end

function structures.get(id) return Kind.get(id) end
function structures.has(id) return Kind.has(id) end
function structures.list() return Kind.list() end
function structures.override(id, changes) return Kind.override(id, changes) end
function structures.size(id) local c = get_compiled(id); return c.w, c.h, c.d end
function structures.blocks(id)
    local out = {}
    for i, b in ipairs(get_compiled(id).list) do out[i] = { x = b.x, y = b.y, z = b.z, name = b.name or b.names[1] } end
    return out
end

structures.marker_radius = 8                 -- chunks around each player in which spawn/loot markers are resolved (about the render distance)
structures.loot_container = "chest"          -- the container block "@loot:..." markers place (a game can change it)

function install_loot_marker(kind)
    local target = kind:sub(6)
    markers[kind] = markers[kind] or {}
    if markers[kind].loot_done then return end
    markers[kind].loot_done = true
    table.insert(markers[kind], function(x, y, z)
        local block = structures.loot_container
        if engine.get_block_id and (engine.get_block_id(block) or 0) == 0 then
            warn("lootblock:" .. block, "'@loot:" .. target .. "': there is no block '" .. block .. "' (set structures.loot_container): no chest placed")
            return
        end
        engine.set_block(x, y, z, block)
        local n = require("loot").fill(x, y, z, target)
        if n == nil then warn("loot:" .. target, "'@loot:" .. target .. "': no loot table of that name (or the block is not a container): left empty") end
    end)
end

function structures.on_marker(kind, fn)
    markers[kind] = markers[kind] or {}
    table.insert(markers[kind], fn)
    marker_name(kind)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Placing by hand
-- ---------------------------------------------------------------------------------------------------------------
-- opts: rotation 0..3, mirror, swap = { name = other }, set = function(x, y, z, name) (default engine.set_block)
function structures.place(id, x, y, z, opts)
    opts = opts or {}
    local v = oriented(id, (opts.rotation or 0) % 4, opts.mirror and true or false, opts.swap, swap_key(opts.swap))
    local set = opts.set or function(px, py, pz, name) engine.set_block(px, py, pz, name) end
    for _, b in ipairs(v.list) do set(x + b.x, y + b.y, z + b.z, b.name) end
    return { x = x, y = y, z = z, w = v.w, h = v.h, d = v.d }
end

-- ---------------------------------------------------------------------------------------------------------------
-- The world generator
-- ---------------------------------------------------------------------------------------------------------------
local biome_api
local function biomes_lib()
    if biome_api == nil then
        local ok, b = pcall(require, "biomes")
        biome_api = ok and b or false
    end
    return biome_api
end

local function biome_ok(want, biome)
    if want == nil then return true end
    if type(want) == "string" then want = { want } end
    local b = biomes_lib()
    if b and b.matches then
        if b.has(biome) then return b.matches(biome, want) end
    end
    for _, w in ipairs(want) do if w == "*" or w == biome then return true end end
    return false
end

local ids_cache = {}
local air_names = {}
-- "glass|planks_oak|air": the first block that exists (so a village works in games that lack some blocks)
local function block_id(name)
    local v = ids_cache[name]
    if v == nil then
        v = 0
        if name == "air" then
            air_names[name] = true
        else
            local found = false
            for option in name:gmatch("[^|]+") do
                if option == "air" then found = true; air_names[name] = true; break end
                local id = (engine and engine.get_block_id and engine.get_block_id(option)) or 0
                if id ~= 0 then v = id; found = true; break end
            end
            if not found then warn("id:" .. name, "unknown block '" .. name .. "' in a structure: skipped") end
        end
        ids_cache[name] = v
    end
    return v
end
function structures._reset_ids() ids_cache = {} end

-- Where will this structure stand in this cell of the world? (nil: nowhere here)
local function candidate(sid, def, gx, gz, ctx)
    local g = def.generate
    local S, sep = g.spacing, g.separation or 0
    local salt = (g.salt or name_salt(sid))
    local seed = ctx.seed or 0
    local chance = g.chance or 1
    if unit(gx, gz, salt, seed) >= chance then return nil end
    local span = S - sep
    local ox = gx * S + math.floor(unit(gx, gz, salt + 1, seed) * span)
    local oz = gz * S + math.floor(unit(gx, gz, salt + 2, seed) * span)
    return ox, oz, salt, seed
end

local function heights(ctx, x, z, w, d)
    local hs = {
        ctx.height(x, z), ctx.height(x + w - 1, z), ctx.height(x, z + d - 1), ctx.height(x + w - 1, z + d - 1),
        ctx.height(x + (w // 2), z + (d // 2)),
    }
    local lo, hi = hs[1], hs[1]
    for _, h in ipairs(hs) do lo = math.min(lo, h); hi = math.max(hi, h) end
    return hs[5], lo, hi
end

-- the sea's height follows terrain.SEA (the terrain mod sets it), so structures sit right whatever sea_level is
local function sea() return (type(terrain) == "table" and terrain.SEA) or 62 end

-- the list of pieces ({ id, x, y, z, rotation, mirror, swap }) a structure or village has at one candidate, or nil
local function plan_of(sid, def, gx, gz, ctx)
    local cache = ctx._plans
    local key = sid .. "|" .. gx .. "|" .. gz
    if cache[key] ~= nil then return cache[key] or nil end
    local result = false
    local ox, oz, salt, seed = candidate(sid, def, gx, gz, ctx)
    if ox then
        local g = def.generate
        if def.village then
            local cdef = Kind.get(def.center)
            if cdef then
                local w, _, d = structures.size(def.center)
                local cb = ctx.biome(ox + w // 2, oz + d // 2)
                if biome_ok(g.biomes, cb) then
                    local style
                    for _, s in ipairs(def.styles or {}) do if biome_ok(s.biomes, cb) then style = s; break end end
                    local center_h = ctx.height(ox, oz)
                    if center_h > sea() then
                        local pieces = {}
                        local rot = math.floor(unit(gx, gz, salt + 3, seed) * 4)
                        local ch = heights(ctx, ox, oz, w, d)
                        pieces[1] = { id = def.center, x = ox, z = oz, rotation = rot, swap = style and style.swap, center = true }
                        local boxes = { { ox - 2, oz - 2, ox + w + 1, oz + d + 1 } }
                        local count = def.count or { 5, 9 }
                        local n = count[1] + math.floor(unit(gx, gz, salt + 4, seed) * (count[2] - count[1] + 1))
                        local total = 0
                        for _, b in ipairs(def.buildings) do total = total + (b[2] or 1) end
                        local radius = def.radius or 36
                        local cx, cz = ox + w // 2, oz + d // 2
                        local placed, tries = 0, 0
                        while placed < n and tries < n * 12 do
                            tries = tries + 1
                            local pick = unit(gx, gz, salt + 100 + tries, seed) * total
                            local bid
                            for _, b in ipairs(def.buildings) do pick = pick - (b[2] or 1); if pick <= 0 then bid = b[1]; break end end
                            bid = bid or def.buildings[1][1]
                            if Kind.get(bid) then
                                local bw, _, bd = structures.size(bid)
                                local ang = unit(gx, gz, salt + 200 + tries, seed) * 2 * math.pi
                                local dist = 9 + unit(gx, gz, salt + 300 + tries, seed) * (radius - 9)
                                local px = math.floor(cx + math.cos(ang) * dist - bw / 2)
                                local pz = math.floor(cz + math.sin(ang) * dist - bd / 2)
                                -- face the centre
                                local dx, dz = cx - (px + bw / 2), cz - (pz + bd / 2)
                                local r
                                if math.abs(dz) >= math.abs(dx) then r = dz > 0 and 0 or 2 else r = dx > 0 and 3 or 1 end
                                if r % 2 == 1 then bw, bd = bd, bw end
                                local box = { px - 2, pz - 2, px + bw + 1, pz + bd + 1 }
                                local free = true
                                for _, o in ipairs(boxes) do
                                    if box[1] <= o[3] and box[3] >= o[1] and box[2] <= o[4] and box[4] >= o[2] then free = false; break end
                                end
                                if free then
                                    local hc, lo, hi = heights(ctx, px, pz, bw, bd)
                                    local bdef = Kind.get(bid)
                                    local maxs = (bdef.generate and bdef.generate.max_slope) or 3
                                    if lo > sea() and hi - lo <= maxs and math.abs(hc - ch) <= 12 then
                                        boxes[#boxes + 1] = box
                                        pieces[#pieces + 1] = { id = bid, x = px, z = pz, rotation = r, swap = style and style.swap }
                                        placed = placed + 1
                                    end
                                end
                            end
                        end
                        if placed >= math.max(1, count[1] // 2) then
                            result = { pieces = pieces, path = style and style.path or def.path, center = { cx, cz }, village = true }
                        end
                    end
                end
            end
        else
            local g2 = def.generate
            local t = get_compiled(sid)
            local rot = g2.rotate and math.floor(unit(gx, gz, salt + 3, seed) * 4) or 0
            local mirror = g2.mirror and unit(gx, gz, salt + 5, seed) < 0.5 or false
            local v = oriented(sid, rot, mirror)
            local biome = ctx.biome(ox + v.w // 2, oz + v.d // 2)
            if biome_ok(g2.biomes, biome) then
                if g2.ground == "underground" then
                    local ymin, ymax = (g2.y and g2.y[1]) or 8, (g2.y and g2.y[2]) or 40
                    local y = ymin + math.floor(unit(gx, gz, salt + 6, seed) * math.max(1, ymax - ymin + 1))
                    if y + v.h < ctx.height(ox, oz) - 4 then
                        result = { pieces = { { id = sid, x = ox, y = y, z = oz, rotation = rot, mirror = mirror, fixed_y = true } } }
                    end
                else
                    local hc, lo, hi = heights(ctx, ox, oz, v.w, v.d)
                    local ymin, ymax = (g2.y and g2.y[1]) or (sea() + 1), (g2.y and g2.y[2]) or 255
                    if lo >= ymin and hc <= ymax and hi - lo <= (g2.max_slope or 3) then
                        result = { pieces = { { id = sid, x = ox, z = oz, rotation = rot, mirror = mirror } } }
                    end
                end
            end
        end
    end
    cache[key] = result
    return result or nil
end

local function write_piece(piece, def, ctx, chunk, x0, z0, plan)
    local pdef = Kind.get(piece.id) or def
    local swapkey = swap_key(piece.swap)
    local v = oriented(piece.id, piece.rotation or 0, piece.mirror or false, piece.swap, swapkey)
    if piece.x + v.w <= x0 or piece.x >= x0 + 16 or piece.z + v.d <= z0 or piece.z >= z0 + 16 then return end
    local y0 = piece.y
    local hc
    if not piece.fixed_y then
        hc = ctx.height(piece.x + v.w // 2, piece.z + v.d // 2)
        y0 = hc + ((pdef.generate and pdef.generate.offset_y) or 0)
    end
    local found = pdef.generate and pdef.generate.foundation
    local fid = found and block_id(found) or 0
    for _, b in ipairs(v.list) do
        local wx, wy, wz = piece.x + b.x, y0 + b.y, piece.z + b.z
        local lx, lz = wx - x0, wz - z0
        if lx >= 0 and lx < 16 and lz >= 0 and lz < 16 and wy >= 1 and wy <= 255 then
            local id = block_id(b.name)
            if id ~= 0 or air_names[b.name] then
                chunk:set_block(lx, wy, lz, id)
                -- the floor on a slope: fill down to the ground
                if fid ~= 0 and b.y == 0 and id ~= 0 then
                    local gy = ctx.height(wx, wz)
                    for fy = wy - 1, math.max(1, math.max(gy, wy - 12)), -1 do
                        if chunk:get_block(lx, fy, lz) == 0 or fy > gy then chunk:set_block(lx, fy, lz, fid) else break end
                    end
                end
            end
        end
    end
end

local function write_path(plan, ctx, chunk, x0, z0, def)
    local pid = block_id(plan.path or "gravel")
    if pid == 0 then return end
    local cx, cz = plan.center[1], plan.center[2]
    for _, p in ipairs(plan.pieces) do
        if not p.center then
            local v = oriented(p.id, p.rotation or 0, p.mirror or false, p.swap, swap_key(p.swap))
            local sx, sz = p.x + v.w // 2, p.z + v.d // 2
            -- from the building towards the centre: along x, then along z
            local x, z = sx, sz
            local stepx = cx > x and 1 or -1
            while x ~= cx do
                local lx, lz = x - x0, z - z0
                if lx >= 0 and lx < 16 and lz >= 0 and lz < 16 then
                    local gy = ctx.height(x, z)
                    if gy > sea() and chunk:get_block(lx, gy, lz) ~= 0 then chunk:set_block(lx, gy, lz, pid) end
                end
                x = x + stepx
            end
            local stepz = cz > z and 1 or -1
            while z ~= cz do
                local lx, lz = x - x0, z - z0
                if lx >= 0 and lx < 16 and lz >= 0 and lz < 16 then
                    local gy = ctx.height(x, z)
                    if gy > sea() and chunk:get_block(lx, gy, lz) ~= 0 then chunk:set_block(lx, gy, lz, pid) end
                end
                z = z + stepz
            end
        end
    end
end

-- ctx: { seed = number, height = function(x, z), biome = function(x, z) }  (height and biome default to the game's
-- global get_surface_height / get_biome)
function structures.generate(chunk, chunk_x, chunk_z, ctx)
    ctx = ctx or {}
    ctx.height = ctx.height or _G.get_surface_height
    ctx.biome = ctx.biome or _G.get_biome or function() return "" end
    if not ctx.height then return end
    ctx.seed = ctx.seed or 0
    if structures._plan_seed ~= ctx.seed then structures._plan_cache = {}; structures._plan_seed = ctx.seed end
    ctx._plans = structures._plan_cache or {}
    structures._plan_cache = ctx._plans
    local count = 0
    for _ in pairs(ctx._plans) do count = count + 1 end
    if count > 400 then ctx._plans = {}; structures._plan_cache = ctx._plans end

    local x0, z0 = chunk_x * 16, chunk_z * 16
    for _, sid in ipairs(Kind.list()) do
        local def = Kind.get(sid)
        if def and def.generate and def.generate.spacing then
            local S = def.generate.spacing
            local reach = def.village and ((def.radius or 36) + 40) or 64
            local gx0, gx1 = (x0 - reach - S) // S, (x0 + 16 + reach) // S
            local gz0, gz1 = (z0 - reach - S) // S, (z0 + 16 + reach) // S
            for gx = gx0, gx1 do
                for gz = gz0, gz1 do
                    local ok, plan = pcall(plan_of, sid, def, gx, gz, ctx)
                    if not ok then
                        warn("plan:" .. sid, sid .. ": " .. tostring(plan))
                    elseif plan then
                        for _, piece in ipairs(plan.pieces) do
                            local okp, err = pcall(write_piece, piece, def, ctx, chunk, x0, z0, plan)
                            if not okp then warn("write:" .. sid, sid .. ": " .. tostring(err)) end
                        end
                        if plan.village then pcall(write_path, plan, ctx, chunk, x0, z0, def) end
                    end
                end
            end
        end
    end
end

-- Where does this structure stand? Looks at every candidate square within `radius` blocks of (x, z).
function structures.find(sid, x, z, radius, ctx)
    local def = Kind.get(sid)
    if not (def and def.generate and def.generate.spacing) then return nil end
    ctx = ctx or {}
    ctx.height = ctx.height or _G.get_surface_height
    ctx.biome = ctx.biome or _G.get_biome or function() return "" end
    if not ctx.height then return nil end
    ctx.seed = ctx.seed or 0
    ctx._plans = {}
    radius = radius or 600
    local S = def.generate.spacing
    local best, bd
    for gx = (x - radius) // S, (x + radius) // S do
        for gz = (z - radius) // S, (z + radius) // S do
            local plan = plan_of(sid, def, gx, gz, ctx)
            if plan then
                local p = plan.pieces[1]
                local dd = (p.x - x) ^ 2 + (p.z - z) ^ 2
                if dd <= radius * radius and (not bd or dd < bd) then best, bd = { x = p.x, z = p.z, rotation = p.rotation }, dd end
            end
        end
    end
    return best
end

return structures
