-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- dungeons.lua: overworld dungeons for the Prism mod, as DATA (JSON or a Lua table) or as a Lua builder function.
-- Docs: docs/guides/prism.md, "Adding dungeons (JSON)".  Example: dungeons/moss_crypt.json.   Test: tests/dungeons_test.lua
--
-- A dungeon is built in a virtual voxel table, cut into chunk pieces, and written by a terrain stage, so it generates like any other structure
-- and is the same for every player of a seed.  It sits inside a "cell" (a size[1] x size[2] block of the world); each cell holds one dungeon at most.
--
--   PRISM.dungeons.register(def)            def = a Lua table (same shape as the JSON, or with a `build` function instead of `ops`)
--   PRISM.dungeons.load_json(path)          read a JSON file from a mod's folder (relative to that mod) and register it
--   PRISM.dungeons.load_index(path)         a JSON list of file names ("dungeons/index.json": ["moss_crypt.json", ...]); loads each
--   PRISM.dungeons.build(def_or_id, ox, oz, G, ctx)   the voxel table "x,y,z" -> block name, for one dungeon at the world corner ox, oz, ground level G
--   PRISM.dungeons.find(id, x, z, radius)   the nearest natural one: { x, z, G, id } (its entrance) and the distance
--   PRISM.dungeons.list()                   the registered ids
PRISM = PRISM or {}
local P = PRISM
local D = {}; P.dungeons = D
local defs, order = {}, {}
D.defs = defs
D.MAX_BLOCKS = 600000      -- one dungeon may not write more than this many blocks (a typo like a 5000-block fill must not freeze the world)

local function is_pos(t, n) if type(t) ~= "table" or #t ~= n then return false end for i = 1, n do if type(t[i]) ~= "number" then return false end end return true end
local function floor(x) return math.floor(x) end

-- ---------------------------------------------------------------------------------------------------------------------------------
-- validation: a readable error naming the op, or nil when the definition is fine
-- ---------------------------------------------------------------------------------------------------------------------------------
local KINDS = { fill = true, room = true, set = true, stair = true, shaft = true, surface = true, well = true, mark = true }
function D.validate(def)
    if type(def) ~= "table" then return "a dungeon definition must be an object" end
    if type(def.id) ~= "string" or not def.id:find(":", 1, true) then return "\"id\" must be a string like \"mymod:crypt\"" end
    local w, d = 48, 48
    if def.size ~= nil then
        if not is_pos(def.size, 2) then return "\"size\" must be [width, depth]" end
        w, d = def.size[1], def.size[2]
        if w < 8 or d < 8 or w > 256 or d > 256 then return "\"size\" must be between 8 and 256" end
    end
    local au, av = 24, 4
    if def.anchor ~= nil then
        if not is_pos(def.anchor, 2) then return "\"anchor\" must be [u, v]" end
        au, av = def.anchor[1], def.anchor[2]
    end
    if au < 0 or av < 0 or au >= w or av >= d then return "\"anchor\" lies outside the cell" end
    if def.chance ~= nil and type(def.chance) ~= "number" and type(def.chance) ~= "function" then return "\"chance\" must be a number from 0 to 1" end
    if type(def.chance) == "number" and (def.chance < 0 or def.chance > 1) then return "\"chance\" must be from 0 to 1" end
    if def.build ~= nil then
        if type(def.build) ~= "function" then return "\"build\" must be a function" end
        return nil
    end
    if type(def.ops) ~= "table" or #def.ops == 0 then return "\"ops\" must be a list of build steps" end
    local pal = def.palette or {}
    if type(pal) ~= "table" then return "\"palette\" must be an object" end
    local function inside(p) return p[1] >= 0 and p[1] < w and p[3] >= 0 and p[3] < d and p[2] >= -120 and p[2] <= 80 end
    local function chk_block(b, where)
        if type(b) == "table" then
            if #b == 0 then return where .. ": an empty block list" end
            for _, x in ipairs(b) do if type(x) ~= "string" then return where .. ": block lists hold names" end end
        elseif type(b) ~= "string" then return where .. ": \"block\" is needed (a block name or a palette key)" end
    end
    for k, v in pairs(pal) do
        if type(v) ~= "string" and type(v) ~= "table" then return "palette \"" .. tostring(k) .. "\" must be a block name or a list of them" end
    end
    for i, op in ipairs(def.ops) do
        local where = "ops[" .. i .. "]"
        if type(op) ~= "table" or not KINDS[op.op] then return where .. ": \"op\" must be one of fill, room, set, stair, shaft, surface, well, mark" end
        local k = op.op
        if k == "fill" or k == "room" then
            if not is_pos(op.from, 3) or not is_pos(op.to, 3) then return where .. ": \"from\" and \"to\" are [u, y, v]" end
            if not inside(op.from) or not inside(op.to) then return where .. ": outside the cell (u 0.." .. (w - 1) .. ", v 0.." .. (d - 1) .. ", y -120..80 from the ground)" end
            if k == "fill" then local e = chk_block(op.block, where); if e then return e end
            else local e = chk_block(op.wall, where .. " wall"); if e then return e end end
        elseif k == "set" or k == "mark" then
            if not is_pos(op.at, 3) or not inside(op.at) then return where .. ": \"at\" is [u, y, v] inside the cell" end
            local e = chk_block(op.block, where); if e then return e end
        elseif k == "stair" then
            if not is_pos(op.from, 3) or not inside(op.from) then return where .. ": \"from\" is [u, y, v] inside the cell" end
            if not ({ ["+u"] = 1, ["-u"] = 1, ["+v"] = 1, ["-v"] = 1 })[op.dir or ""] then return where .. ": \"dir\" is \"+u\", \"-u\", \"+v\" or \"-v\"" end
            if type(op.steps) ~= "number" or op.steps < 1 or op.steps > 120 then return where .. ": \"steps\" is 1..120" end
            local e = chk_block(op.block, where); if e then return e end
        elseif k == "shaft" then
            if not is_pos(op.from, 2) or not is_pos(op.to, 2) then return where .. ": \"from\" and \"to\" are [u, v]" end
            if type(op.y) ~= "number" then return where .. ": \"y\" (the bottom, relative to the ground) is needed" end
        elseif k == "surface" then
            if not is_pos(op.at, 2) then return where .. ": \"at\" is [u, v]" end
            local e = chk_block(op.block, where); if e then return e end
        elseif k == "well" then
            if not is_pos(op.at, 3) or not inside(op.at) then return where .. ": \"at\" is [u, y, v] inside the cell" end
        end
    end
    return nil
end

-- ---------------------------------------------------------------------------------------------------------------------------------
-- the builder compiled from `ops`
-- ---------------------------------------------------------------------------------------------------------------------------------
local function pick(ref, pal, u, y, v)                    -- a block name from a palette key, a name, or a list (mixed by position, the same every time)
    if type(ref) == "string" then
        local p = pal[ref]
        if p == nil then return ref end
        ref = p
        if type(ref) == "string" then return ref end
    end
    return ref[((u * 7 + v * 13 + y * 3) % #ref) + 1]
end

-- ctx = { column = function(x, z) -> { y = ground } , well = function(x, G, z, set), Gs = number }; all optional
function D.build(def, ox, oz, G, ctx)
    if type(def) == "string" then def = defs[def] end
    if not def then return nil, "no such dungeon" end
    ctx = ctx or {}
    if def.build then return def.build(ox, oz, G, ctx.Gs or G, ctx) end
    local B, marks, n = {}, {}, 0
    local pal = def.palette or {}
    local function S(u, y, v, ref)
        local name = pick(ref, pal, u, y, v)
        n = n + 1
        if n > D.MAX_BLOCKS then error("dungeon " .. def.id .. " writes more than " .. D.MAX_BLOCKS .. " blocks") end
        B[(ox + u) .. "," .. (G + y) .. "," .. (oz + v)] = name
    end
    local function range(a, b) if a > b then return b, a end return a, b end
    for _, op in ipairs(def.ops) do
        local k = op.op
        if k == "fill" then
            local u1, u2 = range(op.from[1], op.to[1]); local y1, y2 = range(op.from[2], op.to[2]); local v1, v2 = range(op.from[3], op.to[3])
            local st = op.step or { 1, 1, 1 }
            local su, sy, sv = st[1] or 1, st[2] or 1, st[3] or 1
            for u = u1, u2, su do for y = y1, y2, sy do for v = v1, v2, sv do S(u, y, v, op.block) end end end
        elseif k == "room" then
            local u1, u2 = range(op.from[1], op.to[1]); local y1, y2 = range(op.from[2], op.to[2]); local v1, v2 = range(op.from[3], op.to[3])
            for u = u1 - 1, u2 + 1 do for v = v1 - 1, v2 + 1 do for y = y1 - 1, y2 + 1 do
                local edge = u < u1 or u > u2 or v < v1 or v > v2 or y < y1 or y > y2
                if not edge then S(u, y, v, "air")
                elseif y < y1 and op.floor then S(u, y, v, op.floor)
                elseif y > y2 and op.ceiling then S(u, y, v, op.ceiling)
                else S(u, y, v, op.wall) end
            end end end
        elseif k == "set" then S(op.at[1], op.at[2], op.at[3], op.block)
        elseif k == "mark" then
            S(op.at[1], op.at[2], op.at[3], op.block)
            marks[#marks + 1] = { op.name or op.block, ox + op.at[1], G + op.at[2], oz + op.at[3] }
        elseif k == "stair" then
            local d = op.dir; local w = op.width or 3; local head = op.headroom or 3; local rise = op.rise or -1
            local u0, y0, v0 = op.from[1], op.from[2], op.from[3]
            local along_u = d == "+u" or d == "-u"; local sign = (d == "+u" or d == "+v") and 1 or -1
            for s = 0, op.steps - 1 do
                local y = y0 + rise * s
                for wi = 0, w - 1 do
                    local u, v
                    if along_u then u, v = u0 + sign * s, v0 + wi else u, v = u0 + wi, v0 + sign * s end
                    S(u, y, v, op.block)
                    for h = 1, head do S(u, y + h, v, "air") end
                end
            end
        elseif k == "shaft" then
            local u1, u2 = range(op.from[1], op.to[1]); local v1, v2 = range(op.from[2], op.to[2])
            local extra = op.above or 4
            local ground = G
            if ctx.column then
                local c = ctx.column(ox + floor((u1 + u2) / 2), oz + floor((v1 + v2) / 2))
                if c and c.y then ground = c.y end
            end
            for u = u1, u2 do for v = v1, v2 do for y = op.y, ground + extra - G do S(u, y, v, "air") end end end
        elseif k == "surface" then
            local top = G
            if ctx.column then local c = ctx.column(ox + op.at[1], oz + op.at[2]); if c and c.y then top = c.y end end
            local h = op.height or 1
            local hmin, hmax = h, h
            if type(h) == "table" then hmin, hmax = h[1], h[2] or h[1] end
            local hh = hmin
            if hmax > hmin then hh = hmin + ((op.at[1] * 31 + op.at[2] * 17 + #def.id) % (hmax - hmin + 1)) end
            for y = 1, hh do S(op.at[1], top + y - G, op.at[2], op.block) end
        elseif k == "well" then
            if ctx.well then ctx.well(ox + op.at[1], G + op.at[2], oz + op.at[3], function(x, y, z, b) B[x .. "," .. y .. "," .. z] = b end) end
        end
    end
    return B, marks
end

-- ---------------------------------------------------------------------------------------------------------------------------------
-- registry + loading
-- ---------------------------------------------------------------------------------------------------------------------------------
local function hash_id(id) local h = 17 for i = 1, #id do h = (h * 31 + id:byte(i)) % 100003 end return h end

function D.register(def)
    local err = D.validate(def)
    if err then
        print("[Prism] dungeon " .. tostring(type(def) == "table" and def.id or "?") .. " not registered: " .. err)
        return nil, err
    end
    def.size = def.size or { 48, 48 }
    def.anchor = def.anchor or { 24, 4 }
    def.ground = def.ground or {}
    def.salt = def.salt or (1000 + hash_id(def.id))
    if def.chance == nil then def.chance = 0.02 end
    if not defs[def.id] then order[#order + 1] = def.id end
    defs[def.id] = def
    D.cache = {}
    return def
end

function D.list() local t = {} for i, id in ipairs(order) do t[i] = id end return t end

local function json_lib()
    if rawget(_G, "json") then return json end
    local ok, j = pcall(require, "json")
    if ok and type(j) == "table" then return j end
end

local function read_file(path)
    if not engine then return nil, "no engine" end
    local text, why
    if engine.read_mod_file then
        local base = rawget(_G, "g_CurrentModPath")
        text, why = engine.read_mod_file(path)
        if type(text) ~= "string" and base then text, why = engine.read_mod_file(base .. "/" .. path) end
    end
    if type(text) ~= "string" then return nil, "no such file: " .. tostring(path) end
    return text
end

function D.load_text(text, source)
    local J = json_lib()
    if not J then return nil, "json support is missing" end
    local def, err = J.decode(text)
    if type(def) ~= "table" then
        print("[Prism] bad JSON in " .. tostring(source) .. ": " .. tostring(err)); return nil, "bad JSON: " .. tostring(err)
    end
    return D.register(def)
end
function D.load_json(path)
    local text, why = read_file(path)
    if not text then print("[Prism] dungeon file " .. tostring(path) .. ": " .. tostring(why)); return nil, why end
    return D.load_text(text, path)
end
function D.load_index(path)
    local text, why = read_file(path)
    if not text then print("[Prism] dungeon index " .. tostring(path) .. ": " .. tostring(why)); return nil, why end
    local J = json_lib()
    local list = J and J.decode(text)
    if type(list) ~= "table" then print("[Prism] dungeon index " .. path .. " is not a JSON list"); return nil, "bad index" end
    local dir = path:match("^(.*)/[^/]*$")
    local n = 0
    for _, name in ipairs(list) do
        if type(name) == "string" and D.load_json((dir and (dir .. "/") or "") .. name) then n = n + 1 end
    end
    return n
end

-- ---------------------------------------------------------------------------------------------------------------------------------
-- placement in the world
-- ---------------------------------------------------------------------------------------------------------------------------------
local function chance_of(def) local c = def.chance; if type(c) == "function" then return c() or 0 end return c or 0 end

-- the dungeon in cell (bx, bz) of def, or nil: { G, chunks = { ["cx,cz"] = { {x,y,z,name}, ... } } }
local function cell(def, bx, bz)
    D.cache = D.cache or {}
    local ck = def.id .. "|" .. bx .. "," .. bz
    local c = D.cache[ck]
    if c ~= nil then return c or nil end
    local res = false
    local H = P.hash
    if terrain and terrain.column and H and chance_of(def) > 0 and H(bx, bz, def.salt) < chance_of(def) then
        local w, d = def.size[1], def.size[2]
        local ox, oz = bx * w, bz * d
        local col = terrain.column(ox + def.anchor[1], oz + def.anchor[2])
        local SEA = terrain.SEA or 62
        local g = def.ground
        local ymin, ymax = g.min or 41, g.max or 119
        local above = g.above_sea or 2
        if col and col.y and col.y > SEA + above - 1 and col.y >= ymin and col.y <= ymax then
            local G = col.y
            local ctx = { column = terrain.column, Gs = G }
            if P.build_well then ctx.well = function(x, G2, z, set) P.build_well(x, G2, z, { set = set }) end end
            if def.shaft_at then ctx.Gs = (terrain.column(ox + def.shaft_at[1], oz + def.shaft_at[2]) or col).y or G end
            local ok, B = pcall(D.build, def, ox, oz, G, ctx)
            if ok and B then
                local chunks = {}
                for key, name in pairs(B) do
                    local x, y, z = key:match("(-?%d+),(-?%d+),(-?%d+)")
                    x, y, z = tonumber(x), tonumber(y), tonumber(z)
                    local k2 = floor(x / 16) .. "," .. floor(z / 16)
                    local t = chunks[k2]; if not t then t = {}; chunks[k2] = t end
                    t[#t + 1] = { x, y, z, name }
                end
                res = { G = G, chunks = chunks }
            elseif not ok then
                print("[Prism] dungeon " .. def.id .. " failed to build: " .. tostring(B))
            end
        end
    end
    D.cache[ck] = res
    return res or nil
end
D.cell = cell

function D.find(id, x, z, radius)
    local def = defs[id]; if not def then return nil end
    radius = radius or 1500
    local w, d = def.size[1], def.size[2]
    local bx0, bz0 = floor(x / w), floor(z / d)
    local best, bd
    for r = 0, math.ceil(radius / math.min(w, d)) do
        for bx = bx0 - r, bx0 + r do for bz = bz0 - r, bz0 + r do
            if math.max(math.abs(bx - bx0), math.abs(bz - bz0)) == r then
                local c = cell(def, bx, bz)
                if c then
                    local sx, sz = bx * w + def.anchor[1], bz * d + def.anchor[2]
                    local dist = math.sqrt((sx - x) ^ 2 + (sz - z) ^ 2)
                    if dist <= radius and (not bd or dist < bd) then best, bd = { x = sx, z = sz, G = c.G, id = id }, dist end
                end
            end
        end end
        if best and bd <= r * math.min(w, d) then break end
    end
    return best, bd
end

-- the nearest dungeon of any kind
function D.find_any(x, z, radius)
    local best, bd
    for _, id in ipairs(order) do
        local f, dist = D.find(id, x, z, radius)
        if f and (not bd or dist < bd) then best, bd = f, dist end
    end
    return best, bd
end

if terrain and terrain.register_stage and terrain.column then
    local ids = {}
    local function bid(n) local v = ids[n]; if v == nil then v = engine.get_block_id(n) or 0; ids[n] = v end return v end
    terrain.register_stage("prism_dungeons", { order = 1280, scope = "chunk", run = function(s)
        for _, id in ipairs(order) do
            local def = defs[id]
            local w, d = def.size[1], def.size[2]
            -- every cell this chunk touches (a dungeon's cell can be larger or smaller than a chunk)
            for bx = floor(s.x0 / w), floor((s.x0 + 15) / w) do for bz = floor(s.z0 / d), floor((s.z0 + 15) / d) do
                local c = cell(def, bx, bz)
                local list = c and c.chunks[s.cx .. "," .. s.cz]
                if list then
                    for _, e in ipairs(list) do
                        local lx, lz = e[1] - s.x0, e[3] - s.z0
                        if lx >= 0 and lx <= 15 and lz >= 0 and lz <= 15 and e[2] >= 1 and e[2] < 250 then
                            local b = bid(e[4])
                            if b ~= 0 or e[4] == "air" then s.chunk:set_block(lx, e[2], lz, b) end
                        end
                    end
                end
            end end
        end
    end })
end
return D
