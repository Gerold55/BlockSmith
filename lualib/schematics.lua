-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- schematics.lua - copy a piece of the world, keep it as data, turn it, and put it somewhere else. The base of WorldEdit-style tools,
-- of "paste this building" mods, and of structure makers.
--
--   local s = schematics.capture({ 0, 64, 0 }, { 9, 70, 9 })          -- everything in the box, blocks + their state
--   schematics.place(s, 100, 64, 100, { rotation = 1, mirror = "x" })    -- put it down (the box's lowest corner goes to 100,64,100)
--   local text = schematics.encode(s)                                   -- JSON: share it, ship it in your mod, edit it by hand
--   schematics.save("my_house", s)   /   schematics.load("my_house")    -- kept with the world
--   local s2 = schematics.decode(engine.read_mod_file("schematics/hut.json"))     -- a schematic your mod ships
--
-- What is kept per block: its name, its state (facing, stair shape, slab half, log axis, waterlogged ...), its metadata number, the text
-- on it (signs) and its block data (chest contents, as far as the engine gives it). Air is kept too, so pasting clears the space;
-- leave it out with  capture(.., { air = false })  or paste with  place(.., { skip_air = true })  to keep what is there.
--
--   schematics.capture(p1, p2 [, opts])        opts: air = true|false (default true), skip = { "block", ... }, get = function (see "Other worlds")
--   schematics.place(s, x, y, z [, opts])      -> placed (count), undo (a schematic that puts back what was there)
--        opts: rotation = 0..3 (quarter turns clockwise seen from above), mirror = "x" | "z" (flip left-right / front-back),
--              skip_air, swap = { oldname = newname } (another look), replace_only = { "dirt", ... } (only where these are now),
--              check = function(x, y, z, block) -> false to leave that spot (protection!), put = function (see "Other worlds"),
--              undo = false (don't build the undo schematic), per_tick = n (spread over frames, see below), on_done = function(placed, undo)
--   schematics.rotate(s, turns) / schematics.flip(s, "x"|"z") / schematics.flip_y(s)    -> a new schematic (the original is untouched)
--   schematics.size(s) -> w, h, d       schematics.count(s) -> number of non-air blocks       schematics.palette(s) -> list of block names
--   schematics.each(s, function(x, y, z, block, extra) end)     every cell, x fastest, then z, then y (extra: { meta, st, text, data } or nil)
--   schematics.map(s, function(x, y, z, block, extra) return newblock, newextra end)   -> a new schematic (return nothing to keep a cell)
--   schematics.get_cell(s, x, y, z) -> block, extra             schematics.new(w, h, d) -> an empty (all air) schematic
--   schematics.set_cell(s, x, y, z, block [, extra])            (change it in place; for building schematics from code)
--   schematics.encode(s [, pretty]) -> JSON text      schematics.decode(text) -> s | nil, why     (checks everything; it never runs anything)
--   schematics.save(name, s) / load(name) / delete(name) / list()    kept with the world (engine.set_storage); name: letters, digits _ - .
--   schematics.register_rotator(block, fn(meta, turns, mirror) -> meta)    blocks that keep their facing in the metadata number turn with this
--   schematics.missing(s) -> list of block names this game does not know
--
-- Big pastes: place(..., { per_tick = 4000 }) puts 4000 blocks per frame and returns a handle { cancel(), done, placed }; on_done gets the
-- result. Without per_tick it all happens at once (fine for a house, not for a hundred thousand blocks).
-- Other worlds: capture and place read and write through two functions, `get(x,y,z) -> block, extra` and `put(x,y,z,block,extra)`.
-- Hand your own in opts to work on a chunk being generated, on a fake world in a test, or on a copy.
-- Limits: each side at most 2048 blocks, 16 million blocks in all. Blocks in chunks that are not loaded are not read or written (the engine
-- says "air" there): stay near players.
-- Docs: docs/guides/schematics.md.  Test: tests/schematics_test.lua

local json = rawget(_G, "json") or require("json")
local S = rawget(_G, "schematics") or {}
_G.schematics = S
S.version = 1

local MAX_SIDE, MAX_VOLUME = 2048, 16 * 1024 * 1024
local FORMAT = "blocksmith:schematic"
local STATE_KEYS = { "facing", "axis", "half", "upside_down", "shape", "mirror", "waterlogged" }
local STRUCTURAL = { facing = true, axis = true, half = true, upside_down = true, shape = true, mirror = true }
local FACES = { "north", "east", "south", "west" }
local FACE_INDEX = { north = 0, east = 1, south = 2, west = 3 }
local rotators = {}

local function fl(v) return math.floor(v) end

-- ---- the schematic as data ---------------------------------------------------------------------------------
-- { format, version, size = { w, h, d }, palette = { "air", "stone", ... }, runs = { index, count, index, count, ... }, extras = { ["x,y,z"] = {...} } }
-- cells run x fastest, then z, then y (index = x + w * (z + d * y))
local function check_size(w, h, d, who)
    for _, v in ipairs({ w, h, d }) do
        if type(v) ~= "number" or v < 1 or v ~= fl(v) or v > MAX_SIDE then error(who .. ": each side is a whole number from 1 to " .. MAX_SIDE, 3) end
    end
    if w * h * d > MAX_VOLUME then error(who .. ": more than " .. MAX_VOLUME .. " blocks", 3) end
end

-- dense working form: blocks[i] = name, extras[key] = extra
local function unpack_dense(s)
    local w, h, d = s.size[1], s.size[2], s.size[3]
    local blocks, i = {}, 0
    local runs = s.runs
    for r = 1, #runs, 2 do
        local name = s.palette[runs[r] + 1]
        for _ = 1, runs[r + 1] do blocks[i] = name; i = i + 1 end
    end
    return blocks, w, h, d
end

local function pack_dense(blocks, extras, w, h, d, meta)
    local palette, index, runs = {}, {}, {}
    local total = w * h * d
    local last, count = nil, 0
    for i = 0, total - 1 do
        local name = blocks[i] or "air"
        local pi = index[name]
        if pi == nil then pi = #palette; palette[#palette + 1] = name; index[name] = pi end
        if pi == last then count = count + 1
        else
            if last ~= nil then runs[#runs + 1] = last; runs[#runs + 1] = count end
            last, count = pi, 1
        end
    end
    if last ~= nil then runs[#runs + 1] = last; runs[#runs + 1] = count end
    return { format = FORMAT, version = 1, size = { w, h, d }, palette = palette, runs = runs, extras = extras or {}, info = meta }
end

function S.new(w, h, d)
    check_size(w, h, d, "schematics.new")
    return pack_dense({}, {}, w, h, d)
end

function S.size(s) return s.size[1], s.size[2], s.size[3] end
function S.palette(s) local out = {}; for i, n in ipairs(s.palette) do out[i] = n end; return out end

function S.each(s, fn)
    local w, h, d = s.size[1], s.size[2], s.size[3]
    local x, y, z = 0, 0, 0
    for r = 1, #s.runs, 2 do
        local name = s.palette[s.runs[r] + 1]
        for _ = 1, s.runs[r + 1] do
            fn(x, y, z, name, s.extras[x .. "," .. y .. "," .. z])
            x = x + 1
            if x == w then x = 0; z = z + 1; if z == d then z = 0; y = y + 1 end end
        end
    end
end

-- a new schematic where fn(x, y, z, block, extra) -> newblock [, newextra] decides each cell (return nothing to keep it)
function S.map(s, fn)
    local w, h, d = s.size[1], s.size[2], s.size[3]
    local blocks, extras = {}, {}
    S.each(s, function(x, y, z, name, extra)
        local nb, ne = fn(x, y, z, name, extra)
        if nb == nil then nb, ne = name, extra elseif ne == nil then ne = nil end
        blocks[x + w * (z + d * y)] = nb
        if ne then extras[x .. "," .. y .. "," .. z] = ne end
    end)
    return pack_dense(blocks, extras, w, h, d, s.info)
end

function S.get_cell(s, x, y, z)
    local w, h, d = s.size[1], s.size[2], s.size[3]
    if x < 0 or y < 0 or z < 0 or x >= w or y >= h or z >= d then return nil end
    local target, pos = x + w * (z + d * y), 0
    for r = 1, #s.runs, 2 do
        pos = pos + s.runs[r + 1]
        if target < pos then return s.palette[s.runs[r] + 1], s.extras[x .. "," .. y .. "," .. z] end
    end
end

function S.set_cell(s, x, y, z, block, extra)
    local w, h, d = s.size[1], s.size[2], s.size[3]
    if x < 0 or y < 0 or z < 0 or x >= w or y >= h or z >= d then error("schematics.set_cell: outside the schematic", 2) end
    local blocks = unpack_dense(s)
    blocks[x + w * (z + d * y)] = block
    local extras = s.extras
    extras[x .. "," .. y .. "," .. z] = extra
    local fresh = pack_dense(blocks, extras, w, h, d, s.info)
    s.palette, s.runs = fresh.palette, fresh.runs
end

function S.count(s)
    local n = 0
    for r = 1, #s.runs, 2 do if s.palette[s.runs[r] + 1] ~= "air" then n = n + s.runs[r + 1] end end
    return n
end

-- ---- turning and flipping ----------------------------------------------------------------------------------
function S.register_rotator(block, fn)
    if type(block) ~= "string" or type(fn) ~= "function" then error("schematics.register_rotator(block, function(meta, turns, mirror) return meta end)", 2) end
    rotators[block] = fn
end

local function turn_face(face, turns) local i = FACE_INDEX[face]; return i and FACES[(i + turns) % 4 + 1] or face end
local function mirror_face(face, axis)
    if axis == "x" then return face == "east" and "west" or face == "west" and "east" or face end
    return face == "north" and "south" or face == "south" and "north" or face
end
local function mirror_shape(shape)
    if type(shape) ~= "string" then return shape end
    return (shape:gsub("left", "@@"):gsub("right", "left"):gsub("@@", "right"))
end

local function copy_extra(e)
    local c = {}
    for k, v in pairs(e) do
        if type(v) == "table" then local t = {}; for k2, v2 in pairs(v) do t[k2] = v2 end; c[k] = t else c[k] = v end
    end
    return c
end

local function xf_extra(block, e, turns, mirror)
    if not e then return nil end
    local c = copy_extra(e)
    if c.st then
        if mirror and c.st.facing then c.st.facing = mirror_face(c.st.facing, mirror) end
        if mirror and c.st.shape then c.st.shape = mirror_shape(c.st.shape) end
        if turns ~= 0 then
            if c.st.facing then c.st.facing = turn_face(c.st.facing, turns) end
            if c.st.axis and turns % 2 == 1 then c.st.axis = c.st.axis == "x" and "z" or c.st.axis == "z" and "x" or c.st.axis end
        end
    end
    if c.meta and rotators[block] then
        local ok, m = pcall(rotators[block], c.meta, turns, mirror)
        if ok and type(m) == "number" then c.meta = m end
    end
    return c
end

local function transform(s, turns, mirror)
    turns = turns % 4
    if turns == 0 and not mirror then return s end
    local w, h, d = s.size[1], s.size[2], s.size[3]
    local nw, nd = w, d
    if turns % 2 == 1 then nw, nd = d, w end
    local blocks, extras = {}, {}
    S.each(s, function(x, y, z, name, extra)
        local mx, mz = x, z
        if mirror == "x" then mx = w - 1 - x elseif mirror == "z" then mz = d - 1 - z end
        local nx, nz
        if turns == 0 then nx, nz = mx, mz
        elseif turns == 1 then nx, nz = d - 1 - mz, mx
        elseif turns == 2 then nx, nz = w - 1 - mx, d - 1 - mz
        else nx, nz = mz, w - 1 - mx end
        local i = nx + nw * (nz + nd * y)
        blocks[i] = name
        if extra then extras[nx .. "," .. y .. "," .. nz] = xf_extra(name, extra, turns, mirror) end
    end)
    return pack_dense(blocks, extras, nw, h, nd, s.info)
end

function S.rotate(s, turns) return transform(s, tonumber(turns) or 0, nil) end
function S.flip(s, axis)
    if axis ~= "x" and axis ~= "z" then error("schematics.flip: axis is \"x\" (left-right) or \"z\" (front-back); \"y\" is flip_y", 2) end
    return transform(s, 0, axis)
end
function S.flip_y(s)
    local w, h, d = s.size[1], s.size[2], s.size[3]
    local blocks, extras = {}, {}
    S.each(s, function(x, y, z, name, extra)
        local ny = h - 1 - y
        blocks[x + w * (z + d * ny)] = name
        if extra then
            local c = copy_extra(extra)
            if c.st and c.st.half then c.st.half = c.st.half == "top" and "bottom" or c.st.half == "bottom" and "top" or c.st.half end
            if c.st and c.st.upside_down ~= nil then c.st.upside_down = not c.st.upside_down end
            extras[x .. "," .. ny .. "," .. z] = c
        end
    end)
    return pack_dense(blocks, extras, w, h, d, s.info)
end

-- ---- the world ---------------------------------------------------------------------------------------------
local function world_get(x, y, z)
    local name = engine.get_block_name(x, y, z)
    if name == nil or name == "air" then return "air" end
    local extra = {}
    local st = engine.get_block_state and engine.get_block_state(x, y, z) or nil
    local structural = false
    if st then
        local kept
        for _, k in ipairs(STATE_KEYS) do
            local v = st[k]
            if v ~= nil and not (k == "shape" and st.shape_auto) and not (k == "waterlogged" and v == false) then
                kept = kept or {}; kept[k] = v
                if STRUCTURAL[k] then structural = true end
            end
        end
        extra.st = kept
    end
    local meta = engine.get_metadata and engine.get_metadata(x, y, z) or 0
    if meta and meta ~= 0 and not structural then extra.meta = meta end
    local text = engine.get_block_text and engine.get_block_text(x, y, z)
    if text ~= nil and text ~= "" and not (type(text) == "table" and next(text) == nil) then extra.text = text end
    local data = engine.get_block_data and engine.get_block_data(x, y, z)
    if type(data) == "table" and next(data) ~= nil then extra.data = data end
    if next(extra) == nil then extra = nil end
    return name, extra
end

local function world_put(x, y, z, name, extra)
    if name == "air" then engine.set_block(x, y, z, "air"); return end
    local st = extra and extra.st
    local placed = false
    if st and engine.place_block then placed = pcall(engine.place_block, x, y, z, name, st) end
    if not placed then engine.set_block(x, y, z, name) end
    if extra then
        if extra.meta and engine.set_block_meta then engine.set_block_meta(x, y, z, name, extra.meta) end
        if extra.text ~= nil and engine.set_block_text then pcall(engine.set_block_text, x, y, z, extra.text) end
        if extra.data ~= nil and engine.set_block_data then pcall(engine.set_block_data, x, y, z, extra.data) end
    end
end

local function corner(p)
    if type(p) ~= "table" then error("schematics: a corner is { x, y, z }", 3) end
    local x, y, z = tonumber(p[1] or p.x), tonumber(p[2] or p.y), tonumber(p[3] or p.z)
    if not (x and y and z) then error("schematics: a corner is { x, y, z }, three numbers", 3) end
    return fl(x), fl(y), fl(z)
end

function S.capture(p1, p2, opts)
    opts = opts or {}
    local x1, y1, z1 = corner(p1)
    local x2, y2, z2 = corner(p2)
    local lx, hx, ly, hy, lz, hz = math.min(x1, x2), math.max(x1, x2), math.min(y1, y2), math.max(y1, y2), math.min(z1, z2), math.max(z1, z2)
    local w, h, d = hx - lx + 1, hy - ly + 1, hz - lz + 1
    check_size(w, h, d, "schematics.capture")
    local get = opts.get or world_get
    local skip = {}
    for _, n in ipairs(opts.skip or {}) do skip[n] = true end
    local blocks, extras = {}, {}
    local i = 0
    for y = 0, h - 1 do
        for z = 0, d - 1 do
            for x = 0, w - 1 do
                local name, extra = get(lx + x, ly + y, lz + z)
                if name == nil or skip[name] or (opts.air == false and name == "air") then name, extra = "air", nil end
                blocks[x + w * (z + d * y)] = name
                if extra then extras[x .. "," .. y .. "," .. z] = extra end
            end
        end
    end
    local info = opts.info
    return pack_dense(blocks, extras, w, h, d, info)
end

-- puts the cells down; returns placed, undo. One step per cell so it can be spread over frames.
local function make_job(s, ox, oy, oz, opts)
    opts = opts or {}
    local t = transform(s, opts.rotation or 0, opts.mirror)
    local w, h, d = t.size[1], t.size[2], t.size[3]
    local get, put = opts.get or world_get, opts.put or world_put
    local swap, only = opts.swap, nil
    if opts.replace_only then only = {}; for _, n in ipairs(opts.replace_only) do only[n] = true end end
    local want_undo = opts.undo ~= false
    local undo_blocks, undo_extras = {}, {}
    local job = { placed = 0, done = false, total = w * h * d }
    local cells = {}
    S.each(t, function(x, y, z, name, extra) cells[#cells + 1] = { x, y, z, name, extra } end)
    local pos = 1
    function job.step(n)
        local last = math.min(#cells, pos + n - 1)
        while pos <= last do
            local c = cells[pos]; pos = pos + 1
            local x, y, z, name, extra = c[1], c[2], c[3], c[4], c[5]
            if swap and swap[name] then name = swap[name] end
            local wx, wy, wz = ox + x, oy + y, oz + z
            local skip = name == "keep" or (opts.skip_air and name == "air") or (opts.check and opts.check(wx, wy, wz, name) == false)
            local before, bextra
            if not skip or want_undo then before, bextra = get(wx, wy, wz) end
            if not skip and only and not only[before or "air"] then skip = true end
            if not skip then
                put(wx, wy, wz, name, extra)
                job.placed = job.placed + 1
                if want_undo then
                    undo_blocks[x + w * (z + d * y)] = before or "air"
                    if bextra then undo_extras[x .. "," .. y .. "," .. z] = bextra end
                end
            elseif want_undo then
                undo_blocks[x + w * (z + d * y)] = before or "air"
                if bextra then undo_extras[x .. "," .. y .. "," .. z] = bextra end
            end
        end
        if pos > #cells then job.done = true end
        return job.done
    end
    function job.undo()
        if not want_undo then return nil end
        return pack_dense(undo_blocks, undo_extras, w, h, d)
    end
    function job.origin() return ox, oy, oz end
    return job
end

local active = {}
function S.place(s, x, y, z, opts)
    opts = opts or {}
    local ox, oy, oz = fl(x), fl(y), fl(z)
    local job = make_job(s, ox, oy, oz, opts)
    if opts.per_tick then
        local handle = { done = false, placed = 0 }
        function handle.cancel() job.done = true; handle.done = true; handle.cancelled = true; for i, h in ipairs(active) do if h == handle then table.remove(active, i); break end end end
        handle._job, handle._n, handle._opts = job, math.max(1, fl(opts.per_tick)), opts
        active[#active + 1] = handle
        return handle
    end
    job.step(job.total + 1)
    local undo = job.undo()
    if opts.on_done then opts.on_done(job.placed, undo) end
    return job.placed, undo
end

-- called every frame by the engine's update event (and by tests)
function S._tick()
    for i = #active, 1, -1 do
        local h = active[i]
        local finished = h._job.step(h._n)
        h.placed = h._job.placed
        if finished then
            h.done = true
            table.remove(active, i)
            if h._opts.on_done then
                local ok, err = pcall(h._opts.on_done, h._job.placed, h._job.undo())
                if not ok then print("[schematics] on_done: " .. tostring(err)) end
            end
        end
    end
end
function S.busy() return #active end

-- ---- text and files ----------------------------------------------------------------------------------------
function S.encode(s, pretty) return json.encode(s, pretty) end

local function bad(why) return nil, "not a schematic: " .. why end

local FACING_WORDS = { front = "north", right = "east", back = "south", left = "west" }

-- "blocksmith:layers": a build written by hand. One character per block, one list of rows per layer, bottom layer first;
-- the first row is the front. A space leaves what is already there.
--   { "format": "blocksmith:layers", "palette": { "P": "planks", "D": { "block": "door_bottom", "facing": "back" } },
--     "layers": [ [ "PPP", "P P" ], ... ] }
local function from_layers(t)
    if type(t.palette) ~= "table" or type(t.layers) ~= "table" or #t.layers == 0 then return bad("needs a palette and layers") end
    local w, h, d = 0, #t.layers, 0
    for y, rows in ipairs(t.layers) do
        if type(rows) ~= "table" then return bad("layer " .. y .. " must be a list of rows") end
        d = math.max(d, #rows)
        for _, row in ipairs(rows) do
            if type(row) ~= "string" then return bad("layer " .. y .. " has a row that is not text") end
            w = math.max(w, #row)
        end
    end
    if w < 1 or d < 1 or w > MAX_SIDE or h > MAX_SIDE or d > MAX_SIDE or w * h * d > MAX_VOLUME then return bad("too big or empty") end
    local blocks, extras = {}, {}
    for y = 0, h - 1 do
        for z = 0, d - 1 do
            local row = t.layers[y + 1][z + 1] or ""
            for x = 0, w - 1 do
                local c = row:sub(x + 1, x + 1)
                local name, extra = "keep", nil
                if c ~= "" and c ~= " " then
                    local p = t.palette[c]
                    if type(p) == "string" then name = p
                    elseif type(p) == "table" and type(p.block) == "string" then
                        name = p.block
                        local facing = FACING_WORDS[p.facing] or (FACE_INDEX[p.facing] and p.facing)
                        if facing or type(p.meta) == "number" then
                            extra = { meta = type(p.meta) == "number" and p.meta or nil, st = facing and { facing = facing } or nil }
                        end
                    else
                        return bad("layer " .. (y + 1) .. " uses '" .. c .. "', which is not in the palette")
                    end
                end
                blocks[x + w * (z + d * y)] = name
                if extra then extras[x .. "," .. y .. "," .. z] = extra end
            end
        end
    end
    return pack_dense(blocks, extras, w, h, d)
end

-- "blocksmith-region": what world.save_schematic (and WorldEdit's //save) writes
local function from_region(t)
    local sz = t.size
    if type(sz) ~= "table" or type(t.palette) ~= "table" or type(t.cells) ~= "table" then return bad("needs size, palette and cells") end
    local w, h, d = tonumber(sz[1]), tonumber(sz[2]), tonumber(sz[3])
    if not (w and h and d) or w < 1 or h < 1 or d < 1 or w > MAX_SIDE or h > MAX_SIDE or d > MAX_SIDE or w * h * d > MAX_VOLUME then
        return bad("bad size")
    end
    local blocks, extras, i = {}, {}, 0
    for _, run in ipairs(t.cells) do
        local name, meta = t.palette[(tonumber(run[1]) or -1) + 1], tonumber(run[2]) or 0
        if type(name) ~= "string" then return bad("a cell points outside the palette") end
        for _ = 1, tonumber(run[3]) or 0 do
            if i >= w * h * d then return bad("more cells than the size holds") end
            local x, y, z = i // (h * d), (i // d) % h, i % d
            blocks[x + w * (z + d * y)] = name
            if name ~= "air" then extras[x .. "," .. y .. "," .. z] = { meta = meta } end
            i = i + 1
        end
    end
    if i ~= w * h * d then return bad("the cells do not fill the size") end
    return pack_dense(blocks, extras, math.floor(w), math.floor(h), math.floor(d))
end

function S.decode(text)
    if type(text) ~= "string" or text == "" then return bad("empty") end
    local t, err = json.decode(text)
    if type(t) ~= "table" then return bad("not JSON (" .. tostring(err or "?") .. ")") end
    if t.format == "blocksmith:layers" then return from_layers(t) end
    if t.format == "blocksmith-region" then return from_region(t) end
    if t.format ~= FORMAT then return bad("format is not " .. FORMAT) end
    if type(t.version) ~= "number" or t.version > 1 then return bad("version " .. tostring(t.version) .. " is newer than this game understands") end
    local sz = t.size
    if type(sz) ~= "table" then return bad("no size") end
    for i = 1, 3 do
        local v = sz[i]
        if type(v) ~= "number" or v < 1 or v ~= fl(v) or v > MAX_SIDE then return bad("size must be three whole numbers from 1 to " .. MAX_SIDE) end
    end
    if sz[1] * sz[2] * sz[3] > MAX_VOLUME then return bad("too many blocks") end
    if type(t.palette) ~= "table" or #t.palette == 0 then return bad("no palette") end
    for _, n in ipairs(t.palette) do if type(n) ~= "string" or n == "" or #n > 128 then return bad("palette names must be text") end end
    if type(t.runs) ~= "table" or #t.runs % 2 ~= 0 then return bad("runs must be pairs of numbers") end
    local sum = 0
    for r = 1, #t.runs, 2 do
        local pi, n = t.runs[r], t.runs[r + 1]
        if type(pi) ~= "number" or pi ~= fl(pi) or pi < 0 or pi >= #t.palette then return bad("a run points outside the palette") end
        if type(n) ~= "number" or n ~= fl(n) or n < 1 then return bad("a run has a bad length") end
        sum = sum + n
    end
    if sum ~= sz[1] * sz[2] * sz[3] then return bad("the runs cover " .. sum .. " blocks, the size says " .. sz[1] * sz[2] * sz[3]) end
    local extras = {}
    if type(t.extras) == "table" then
        for k, e in pairs(t.extras) do
            if type(k) == "string" and type(e) == "table" then
                local x, y, z = k:match("^(%d+),(%d+),(%d+)$")
                if not x or tonumber(x) >= sz[1] or tonumber(y) >= sz[2] or tonumber(z) >= sz[3] then return bad("an extra is outside the schematic: " .. tostring(k)) end
                local clean = {}
                if type(e.meta) == "number" then clean.meta = e.meta end
                if type(e.text) == "string" or type(e.text) == "table" then clean.text = e.text end
                if type(e.data) == "table" then clean.data = e.data end
                if type(e.st) == "table" then
                    clean.st = {}
                    for _, key in ipairs(STATE_KEYS) do
                        local v = e.st[key]
                        if type(v) == "string" or type(v) == "boolean" then clean.st[key] = v end
                    end
                end
                extras[k] = clean
            end
        end
    end
    local info
    if type(t.info) == "table" then info = {}; for k, v in pairs(t.info) do if type(v) == "string" or type(v) == "number" then info[k] = v end end end
    return { format = FORMAT, version = 1, size = { sz[1], sz[2], sz[3] }, palette = t.palette, runs = t.runs, extras = extras, info = info }
end

local function name_ok(name) return type(name) == "string" and #name >= 1 and #name <= 48 and name:match("^[%w_%-%.]+$") ~= nil and not name:match("^%.") end

local function index_read()
    local text = engine.get_storage and engine.get_storage("schematics:index") or nil
    local out = {}
    if type(text) == "string" then for n in text:gmatch("[^\n]+") do out[#out + 1] = n end end
    return out
end

function S.save(name, s)
    if not name_ok(name) then return nil, "a schematic's name is letters, digits, _ - and . (up to 48)" end
    if not (engine and engine.set_storage) then return nil, "this game cannot save" end
    local text = S.encode(s)
    if #text > 4 * 1024 * 1024 then return nil, "too big to keep (" .. #text .. " bytes; the limit is 4 MB)" end
    engine.set_storage("schematic:" .. name, text)
    local idx, have = index_read(), false
    for _, n in ipairs(idx) do if n == name then have = true end end
    if not have then idx[#idx + 1] = name; table.sort(idx); engine.set_storage("schematics:index", table.concat(idx, "\n")) end
    return true
end

function S.load(name)
    if not name_ok(name) then return nil, "no such schematic" end
    local text = engine.get_storage and engine.get_storage("schematic:" .. name) or nil
    if text == nil or text == "" then return nil, "no schematic called " .. name end
    return S.decode(text)
end

function S.delete(name)
    if not name_ok(name) or not (engine and engine.get_storage) then return false end
    local have = engine.get_storage("schematic:" .. name)
    if have == nil or have == "" then return false end
    engine.set_storage("schematic:" .. name, "")
    local keep = {}
    for _, n in ipairs(index_read()) do if n ~= name then keep[#keep + 1] = n end end
    engine.set_storage("schematics:index", table.concat(keep, "\n"))
    return true
end

function S.list() return index_read() end

function S.missing(s)
    local out = {}
    if not (engine and engine.get_block_def) then return out end
    for _, n in ipairs(s.palette) do
        if n ~= "air" and n ~= "keep" then
            local ok, def = pcall(engine.get_block_def, n)
            if not ok or def == nil then out[#out + 1] = n end
        end
    end
    return out
end

local ev = rawget(_G, "events")
if ev and ev.on then ev.on("update", function() if #active > 0 then S._tick() end end, { name = "schematics" }) end

return S
