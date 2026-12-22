-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- chisel.lua - sub-block shapes: every block can be cut into an 8 x 8 x 8 grid of small cubes ("bits"), each one empty or made of
-- some material (another block). The base of mods like Chisel & Bits: a chisel removes bits, a "bit" item puts one back.
--
-- The engine draws, collides with and aims at the shape by itself (a block registered with pattern = "chisel"); this library is the
-- easy way to read and change it. It runs where the world runs (singleplayer, a host, a dedicated server): players' games get the
-- shape with the chunk, like a sign's text.
--
--   local chisel = require("chisel")
--
--   chisel.block                 the block name chiseled blocks have (default "chiseled", registered here; a game can change it BEFORE
--                                 this library registers it, see chisel.register_block)
--   chisel.N = 8                 bits along each edge
--
--   chisel.is_chiseled(x, y, z)                      -> bool
--   chisel.can_chisel(name)                          -> bool   a plain full block (not a plant, fluid, door, sign...). chisel.disallow(name) /
--                                                                chisel.allow(name) change the answer for one block.
--   chisel.convert(x, y, z)                          -> bool   turn the full block there into a chiseled one (all bits its own material)
--
--   chisel.get(x, y, z)                              -> shape or nil   the shape of a chiseled block
--   chisel.shape_full(material)                      -> shape  a new shape: all bits that material
--   chisel.shape_empty()                             -> shape
--   chisel.set(x, y, z, shape [, opts])              -> bool   write a shape. Empty -> air; one material filling the whole cell -> that plain
--                                                                block again; else a chiseled block. opts.keep = true: keep an empty one.
--
--   shape:get(bx, by, bz)  -> material name or nil      bits are 0..7 on each axis (x east, y up, z south)
--   shape:put(bx, by, bz, material | nil)               nil removes the bit. Out of range does nothing.
--   shape:count() -> bits   shape:is_empty()   shape:is_full()   shape:materials() -> { name = bits }   shape:copy()
--   shape:fill(x1, y1, z1, x2, y2, z2 [, material])    a box of bits (inclusive); no material = remove them
--
--   chisel.remove_bit(x, y, z, bx, by, bz)           -> material name or nil   take one bit out (converts a plain block first)
--   chisel.add_bit(x, y, z, bx, by, bz, material)    -> bool   put one bit in (the block must be chiseled, air, or the same material)
--   chisel.bit_at(hit [, mode])                      -> x, y, z, bx, by, bz   the bit the player points at. `hit` is what
--                                                                engine.get_pointed_block() / engine.raycast() gave (it has hx, hy, hz and nx, ny, nz).
--                                                                mode "remove" (default): the bit that was hit. mode "add": the empty spot in front of it
--                                                                (may be in the next block).
--   chisel.cut(x, y, z, bx, by, bz [, size])         -> { material = bits }  remove a size x size x size brush (default 1) starting at that bit
--   chisel.place(x, y, z, bx, by, bz, material [, size])  -> bits placed   the same, adding
--
-- Events (events.on): "chisel:changed" { x, y, z, bits }  after a change made through this library.
-- Limits: at most 12 different materials in one block (the shape is stored with the chunk: see api/ChiselShape.h).

local chisel = {}
chisel.N = 8
chisel.MAX_MATERIALS = 12
chisel.block = rawget(_G, "CHISEL_BLOCK_NAME") or "chiseled"
chisel.version = 1

if events and events.register then
    pcall(events.register, "chisel:changed", { description = "a chiseled block's shape changed through the chisel library", mode = "notify",
                                                fields = { x = "number", y = "number", z = "number", bits = "bits left (0 = it became air)" } })
end

local N = chisel.N
local NN = N * N
local TOTAL = N * N * N
local CHARS = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
local decode = {}
for i = 1, #CHARS do decode[CHARS:sub(i, i)] = i - 1 end

local denied, allowed = {}, {}

-- ---- shapes -----------------------------------------------------------------------------------------------------------------
local Shape = {}
Shape.__index = Shape

local function idx(bx, by, bz) return (by * N + bz) * N + bx + 1 end
local function inside(bx, by, bz)
    return bx >= 0 and by >= 0 and bz >= 0 and bx < N and by < N and bz < N and bx == math.floor(bx) and by == math.floor(by) and bz == math.floor(bz)
end

function chisel.shape_empty()
    local s = setmetatable({ m = {}, palette = {}, n = 0 }, Shape)
    for i = 1, TOTAL do s.m[i] = 0 end
    return s
end

local function palette_index(s, name)
    for i, n in ipairs(s.palette) do if n == name then return i end end
    s.palette[#s.palette + 1] = name
    return #s.palette
end

function chisel.shape_full(material)
    local s = chisel.shape_empty()
    local p = palette_index(s, material)
    for i = 1, TOTAL do s.m[i] = p end
    s.n = TOTAL
    return s
end

function Shape:get(bx, by, bz)
    if not inside(bx, by, bz) then return nil end
    local v = self.m[idx(bx, by, bz)]
    return v ~= 0 and self.palette[v] or nil
end

function Shape:put(bx, by, bz, material)
    if not inside(bx, by, bz) then return false end
    local i = idx(bx, by, bz)
    local old = self.m[i]
    if material == nil then
        if old ~= 0 then self.m[i] = 0; self.n = self.n - 1 end
        return true
    end
    local p = palette_index(self, material)
    if old == 0 then self.n = self.n + 1 end
    self.m[i] = p
    return true
end

function Shape:count() return self.n end
function Shape:is_empty() return self.n == 0 end
function Shape:is_full() return self.n == TOTAL end

function Shape:materials()
    local out = {}
    for i = 1, TOTAL do
        local v = self.m[i]
        if v ~= 0 then local name = self.palette[v]; out[name] = (out[name] or 0) + 1 end
    end
    return out
end

function Shape:copy()
    local c = setmetatable({ m = {}, palette = {}, n = self.n }, Shape)
    for i = 1, TOTAL do c.m[i] = self.m[i] end
    for i, n in ipairs(self.palette) do c.palette[i] = n end
    return c
end

function Shape:fill(x1, y1, z1, x2, y2, z2, material)
    local changed = 0
    for y = math.max(0, math.min(y1, y2)), math.min(N - 1, math.max(y1, y2)) do
        for z = math.max(0, math.min(z1, z2)), math.min(N - 1, math.max(z1, z2)) do
            for x = math.max(0, math.min(x1, x2)), math.min(N - 1, math.max(x1, x2)) do
                local before = self:get(x, y, z)
                if before ~= material then self:put(x, y, z, material); changed = changed + 1 end
            end
        end
    end
    return changed
end

-- ---- the stored form (the block's text; ChiselShape.h reads the same) -------------------------------------------------------
-- front.lines[y + 1] = 64 characters (z * 8 + x); back.lines = the palette, names separated by commas
local function encode(shape)
    -- keep only the materials in use, in the order they first appear
    local remap, names = {}, {}
    local lines = {}
    for y = 0, N - 1 do
        local row = {}
        for i = 1, NN do
            local v = shape.m[y * NN + i]
            if v == 0 then row[i] = "0"
            else
                local m = remap[v]
                if not m then
                    names[#names + 1] = shape.palette[v]
                    m = #names
                    remap[v] = m
                end
                row[i] = CHARS:sub(m + 1, m + 1)
            end
        end
        lines[y + 1] = table.concat(row)
    end
    if #names > chisel.MAX_MATERIALS then return nil, "more than " .. chisel.MAX_MATERIALS .. " materials in one block" end
    local back, cur = {}, ""
    for _, n in ipairs(names) do
        if #n > 90 then return nil, "block name too long: " .. n end
        if cur == "" then cur = n
        elseif #cur + 1 + #n <= 96 then cur = cur .. "," .. n
        else back[#back + 1] = cur; cur = n end
    end
    if cur ~= "" then back[#back + 1] = cur end
    if #back > 8 then return nil, "the material names do not fit" end
    return { front = { lines = lines }, back = { lines = back } }
end

local function decode_text(text)
    if not text or not text.front or not text.front.lines then return nil end
    local s = chisel.shape_empty()
    local pal = {}
    for _, line in ipairs((text.back and text.back.lines) or {}) do
        for name in tostring(line):gmatch("[^,]+") do pal[#pal + 1] = name end
    end
    s.palette = pal
    for y = 0, N - 1 do
        local line = text.front.lines[y + 1]
        if type(line) == "string" then
            for i = 1, math.min(#line, NN) do
                local v = decode[line:sub(i, i)] or 0
                if v ~= 0 then s.m[y * NN + i] = v; s.n = s.n + 1 end
            end
        end
    end
    return s
end

-- ---- reading and writing a block --------------------------------------------------------------------------------------------
function chisel.is_chiseled(x, y, z) return engine.get_block_name(x, y, z) == chisel.block end

function chisel.get(x, y, z)
    if engine.get_block_name(x, y, z) ~= chisel.block then return nil end
    return decode_text(engine.get_block_text(x, y, z))
end

local function emit(x, y, z, shape)
    if events and events.emit then pcall(events.emit, "chisel:changed", { x = x, y = y, z = z, bits = shape and shape.n or 0 }) end
end

function chisel.set(x, y, z, shape, opts)
    if getmetatable(shape) ~= Shape then error("chisel.set(x, y, z, shape): shape comes from chisel.get / shape_full / shape_empty", 2) end
    opts = opts or {}
    if shape.n == 0 and not opts.keep then
        engine.set_block(x, y, z, "air")
        emit(x, y, z, shape)
        return true
    end
    if shape.n == TOTAL then
        local mats = shape:materials()
        local only, count = nil, 0
        for name in pairs(mats) do only = name; count = count + 1 end
        if count == 1 and not opts.keep then
            engine.set_block(x, y, z, only)
            emit(x, y, z, shape)
            return true
        end
    end
    local text, why = encode(shape)
    if not text then return false, why end
    if engine.get_block_name(x, y, z) ~= chisel.block then engine.set_block(x, y, z, chisel.block) end
    engine.set_block_text(x, y, z, text)
    emit(x, y, z, shape)
    return true
end

-- ---- what can be chiseled ---------------------------------------------------------------------------------------------------
function chisel.disallow(name) denied[name] = true; allowed[name] = nil end
function chisel.allow(name) allowed[name] = true; denied[name] = nil end

function chisel.can_chisel(name)
    if name == nil or name == "air" or name == chisel.block then return false end
    if denied[name] then return false end
    if allowed[name] then return true end
    local def = engine.get_block_def and engine.get_block_def(name)
    if def then
        if def.solid == false then return false end                                  -- plants, fluids, anything you walk through
        if def.pattern and def.pattern ~= "cube" then return false end               -- slabs, doors, signs, models...
        return true
    end
    return not (name:find("water", 1, true) or name:find("lava", 1, true))
end

function chisel.convert(x, y, z)
    local name = engine.get_block_name(x, y, z)
    if name == chisel.block then return true end
    if not chisel.can_chisel(name) then return false end
    return chisel.set(x, y, z, chisel.shape_full(name), { keep = true })
end

-- ---- single bits ------------------------------------------------------------------------------------------------------------
function chisel.remove_bit(x, y, z, bx, by, bz)
    if not inside(bx, by, bz) then return nil end
    if not chisel.is_chiseled(x, y, z) and not chisel.convert(x, y, z) then return nil end
    local s = chisel.get(x, y, z)
    if not s then return nil end
    local m = s:get(bx, by, bz)
    if not m then return nil end
    s:put(bx, by, bz, nil)
    chisel.set(x, y, z, s)
    return m
end

function chisel.add_bit(x, y, z, bx, by, bz, material)
    if not inside(bx, by, bz) or type(material) ~= "string" then return false end
    local name = engine.get_block_name(x, y, z)
    local s
    if name == chisel.block then s = chisel.get(x, y, z)
    elseif name == "air" then s = chisel.shape_empty()
    elseif name == material then return false                                      -- already full of it
    else return false end
    if not s then return false end
    if s:get(bx, by, bz) then return false end
    s:put(bx, by, bz, material)
    local ok = chisel.set(x, y, z, s)
    return ok and true or false
end

-- Which bit is the player pointing at? `hit` has the point (hx, hy, hz) and the face (nx, ny, nz) of the aimed block.
function chisel.bit_at(hit, mode)
    if type(hit) ~= "table" or not hit.hx then return nil end
    local step = (mode == "add") and 1 or -1
    -- a point a quarter bit away from the surface, on the right side of it
    local eps = 0.25 / N
    local px = hit.hx + (hit.nx or 0) * step * eps
    local py = hit.hy + (hit.ny or 0) * step * eps
    local pz = hit.hz + (hit.nz or 0) * step * eps
    local cx, cy, cz = math.floor(px), math.floor(py), math.floor(pz)
    local bx = math.min(N - 1, math.max(0, math.floor((px - cx) * N)))
    local by = math.min(N - 1, math.max(0, math.floor((py - cy) * N)))
    local bz = math.min(N - 1, math.max(0, math.floor((pz - cz) * N)))
    return cx, cy, cz, bx, by, bz
end

-- ---- brushes ----------------------------------------------------------------------------------------------------------------
-- A size x size x size brush (bits) starting at (bx, by, bz); it can reach into the next blocks.
local function brush(x, y, z, bx, by, bz, size, fn)
    size = math.max(1, math.min(N, math.floor(size or 1)))
    local touched = {}
    for dz = 0, size - 1 do for dy = 0, size - 1 do for dx = 0, size - 1 do
        local gx, gy, gz = bx + dx, by + dy, bz + dz
        local cx, cy, cz = x + math.floor(gx / N), y + math.floor(gy / N), z + math.floor(gz / N)
        local key = cx .. "," .. cy .. "," .. cz
        local list = touched[key]
        if not list then list = { cx = cx, cy = cy, cz = cz }; touched[key] = list end
        list[#list + 1] = { gx % N, gy % N, gz % N }
    end end end
    for _, list in pairs(touched) do fn(list.cx, list.cy, list.cz, list) end
end

function chisel.cut(x, y, z, bx, by, bz, size)
    local removed = {}
    brush(x, y, z, bx, by, bz, size, function(cx, cy, cz, bits)
        if not chisel.is_chiseled(cx, cy, cz) and not chisel.convert(cx, cy, cz) then return end
        local s = chisel.get(cx, cy, cz)
        if not s then return end
        for _, b in ipairs(bits) do
            local m = s:get(b[1], b[2], b[3])
            if m then removed[m] = (removed[m] or 0) + 1; s:put(b[1], b[2], b[3], nil) end
        end
        chisel.set(cx, cy, cz, s)
    end)
    return removed
end

function chisel.place(x, y, z, bx, by, bz, material, size)
    local placed = 0
    brush(x, y, z, bx, by, bz, size, function(cx, cy, cz, bits)
        local name = engine.get_block_name(cx, cy, cz)
        local s
        if name == chisel.block then s = chisel.get(cx, cy, cz)
        elseif name == "air" then s = chisel.shape_empty() end
        if not s then return end
        local n = 0
        for _, b in ipairs(bits) do
            if not s:get(b[1], b[2], b[3]) then s:put(b[1], b[2], b[3], material); n = n + 1 end
        end
        if n > 0 and chisel.set(cx, cy, cz, s) then placed = placed + n end
    end)
    return placed
end

-- ---- the block ----------------------------------------------------------------------------------------------------------------
-- Registers the chiseled block (once). Its picture is only the fallback: every bit shows its own material.
function chisel.register_block(name, props)
    chisel.block = name or chisel.block
    if not engine.register_block or (engine.get_block_id and (engine.get_block_id(chisel.block) or 0) ~= 0) then return end
    local p = { pattern = "chisel", walkable = true, selectable = true, hardness = 1.5, drops = "" }
    for k, v in pairs(props or {}) do p[k] = v end
    engine.register_block(chisel.block, 0.6, 0.6, 0.6, "stone.png", nil, p)
end

-- exposed for tests
chisel._encode, chisel._decode = encode, decode_text
chisel.Shape = Shape

return chisel
