-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- ambient_fx.lua - effects that blocks make by themselves (a torch's flame and smoke, a lava pop, a smoking furnace),
-- shown to EVERY player: the one playing here, one who joined a server, or a LAN guest.
--
-- Why it exists. The engine's `particles.register_ambient` runs in the game of the player who looks at the block, and a
-- player who joined a server does not run the game's Lua, so nothing happened for them. `ambient_fx` runs where the game
-- rules run (a server, a host, singleplayer), finds the blocks around each player and starts a particle emitter for that
-- player. Only data goes over the network (a particle type's name and a position), and an emitter lasts until the player walks
-- away or the block goes, so a torch costs one message, not one per flame.
--
--   ambient_fx.register("mymod:candle", {
--       nodenames = { "candle", "candle_lit" },      -- block names ...
--       match = "candle",                             -- ... and/or: every block whose name contains this text
--       emitters = {                                  -- one or more particle emitters (the type is a particles.register name)
--           { type = "mymod:candle_flame", offset = { 0.5, 0.6, 0.5 }, rate = 4 },     -- offset from the block's corner
--           { type = "mymod:candle_smoke", offset = { 0.5, 0.8, 0.5 }, rate = 1 },
--       },
--       needs_air_above = false,                      -- only blocks with air on top (a lava surface, not deep lava)
--       needs_air_below = false,                      -- only blocks with air underneath (leaves that can shed a leaf)
--       when = function(x, y, z, name) return true end,  -- your own test, run on the server; false = no effect here
--       skip_local = false,                           -- true: the player of THIS game already has these some other way
--   })
--   ambient_fx.list() / ambient_fx.get(id) / ambient_fx.override(id, { ... }) / ambient_fx.disable(id)     -- a registry
--   ambient_fx.settings = { range = 15, interval = 1.0, max_per_player = 40 }
--
-- Emitter fields: type (required), offset (default the block's middle; or a function(x, y, z, name, meta) -> { ox, oy, oz }: for a block
-- whose flame sits somewhere else when it is turned, like a wall torch), rate (per second, default the type's), and any other
-- particles.add_emitter option (amount, color, near ...). Options you give win over the particle type.
-- A player in another dimension is handled in that dimension. The player of this game (singleplayer / host) gets the same
-- effects unless skip_local = true.
-- Limits: at most `max_per_player` emitters per player at once (the nearest blocks win), a look around every `interval`
-- seconds, blocks within `range` (at most 15; it looks 10 blocks up and down). A joined player's game keeps at most 64 emitters from all mods together.

local registry = rawget(_G, "registry") or require("registry")
local events = rawget(_G, "events") or require("events")

ambient_fx = ambient_fx or {}
local A = ambient_fx
A.settings = A.settings or { range = 15, interval = 1.0, max_per_player = 40 }

local Kind = registry.kind("ambient_fx")

local function authority() return not engine.is_authority or engine.is_authority() end

function A.register(id, def, opts)
    if type(def) ~= "table" then error("ambient_fx.register(id, { nodenames = {...}, emitters = {...} })", 2) end
    local list = def.emitters or (def.emitter and { def.emitter })
    if type(list) ~= "table" or #list == 0 then error("ambient_fx.register '" .. tostring(id) .. "': give it emitters = { { type = ... } }", 2) end
    for i, e in ipairs(list) do
        if type(e) ~= "table" or type(e.type) ~= "string" then error("ambient_fx.register '" .. tostring(id) .. "': emitter " .. i .. " needs type = a particle type name", 2) end
    end
    if not def.nodenames and not def.match then error("ambient_fx.register '" .. tostring(id) .. "': give it nodenames = {...} or match = \"text\"", 2) end
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.emitters, d.emitter = list, nil
    return Kind.register(id, d, opts)
end
function A.get(id) return Kind.get(id) end
function A.has(id) return Kind.has(id) end
function A.list(filter) return Kind.list(filter) end
function A.override(id, changes) return Kind.override(id, changes) end
function A.disable(id) return Kind.disable(id) end

-- ---- which block names an effect covers (worked out once everything has loaded) ----------------------------------------
local by_name, resolved_for = nil, -1
local function resolve()
    local ids = Kind.list()
    local sig = #ids
    if by_name and resolved_for == sig then return by_name end
    resolved_for = sig
    by_name = {}
    local all = engine.list_blocks and engine.list_blocks() or {}
    for _, id in ipairs(ids) do
        local def = Kind.get(id)
        if def then
            local names = {}
            for _, n in ipairs(def.nodenames or {}) do names[n] = true end
            if def.match then
                for _, n in ipairs(all) do if n:find(def.match, 1, true) then names[n] = true end end
            end
            for n in pairs(names) do
                by_name[n] = by_name[n] or {}
                table.insert(by_name[n], { id = id, def = def })
            end
        end
    end
    return by_name
end

-- ---- per player --------------------------------------------------------------------------------------------------------
local states = {}        -- player name -> { dim, tracked = { key -> { ids = { emitter ids }, x, y, z, name } }, count, wait }

local function drop(st, key)
    local t = st.tracked[key]
    if not t then return end
    for _, eid in ipairs(t.ids) do particles.remove_emitter(eid) end
    st.tracked[key] = nil
    st.count = st.count - 1
end

local function drop_all(st)
    for key in pairs(st.tracked) do drop(st, key) end
end

local function key_of(x, y, z, effect) return x .. "," .. y .. "," .. z .. "," .. effect end

local function air_above(x, y, z) return engine.get_block_name(x, y + 1, z) == "air" end

local function start(name, st, hit, eff)
    local ids = {}
    for _, em in ipairs(eff.def.emitters) do
        local off = em.offset or { 0.5, 0.5, 0.5 }
        if type(off) == "function" then
            local good, res = pcall(off, hit.x, hit.y, hit.z, hit.name, engine.get_metadata and engine.get_metadata(hit.x, hit.y, hit.z) or 0)
            off = (good and type(res) == "table" and res) or { 0.5, 0.5, 0.5 }
        end
        local o = {}
        for k, v in pairs(em) do if k ~= "type" and k ~= "offset" then o[k] = v end end
        o.pos = { hit.x + off[1], hit.y + off[2], hit.z + off[3] }
        o.to = name
        o.near = o.near or 48
        local eid = particles.add_emitter(em.type, o)
        if eid then ids[#ids + 1] = eid end
    end
    if #ids == 0 then return false end
    st.tracked[key_of(hit.x, hit.y, hit.z, eff.id)] = { ids = ids, x = hit.x, y = hit.y, z = hit.z, name = hit.name, effect = eff.id }
    st.count = st.count + 1
    return true
end

local function look_around(p, st, local_name)
    local range = math.min(15, A.settings.range or 15)
    local px, py, pz = math.floor(p.x), math.floor(p.y), math.floor(p.z)
    -- 1. forget what is gone or far
    for key, t in pairs(st.tracked) do
        local dx, dy, dz = t.x - px, t.y - py, t.z - pz
        local far = dx * dx + dy * dy + dz * dz > (range + 4) * (range + 4)
        if far or engine.get_block_name(t.x, t.y, t.z) ~= t.name then drop(st, key) end
    end
    -- 2. find new ones (engine.find_blocks looks in a box, one block name per call)
    local map = resolve()
    local max = A.settings.max_per_player or 40
    local vr = math.min(range, 10)
    local found = {}
    for name in pairs(map) do
        local list = engine.find_blocks(px - range, py - vr, pz - range, px + range, py + vr, pz + range, name, 128)
        for _, c in ipairs(list or {}) do
            local dx, dy, dz = c.x - p.x, c.y - p.y, c.z - p.z
            found[#found + 1] = { x = c.x, y = c.y, z = c.z, name = name, d = dx * dx + dy * dy + dz * dz }
        end
    end
    table.sort(found, function(a, b) return a.d < b.d end)          -- the nearest first: they win when there are too many
    for _, hit in ipairs(found) do
        if st.count >= max then break end
        for _, eff in ipairs(map[hit.name]) do
            local d = eff.def
            local ok = not (d.skip_local and p.name == local_name)
            if ok and d.needs_air_above and not air_above(hit.x, hit.y, hit.z) then ok = false end
            if ok and d.needs_air_below and engine.get_block_name(hit.x, hit.y - 1, hit.z) ~= "air" then ok = false end
            if ok and type(d.when) == "function" then
                local good, res = pcall(d.when, hit.x, hit.y, hit.z, hit.name)
                ok = good and res and true or false
            end
            if ok and not st.tracked[key_of(hit.x, hit.y, hit.z, eff.id)] and st.count < max then start(p.name, st, hit, eff) end
        end
    end
end

local clock = 0
local function tick(dt)
    clock = clock + dt
    local players = engine.get_online_players and engine.get_online_players() or {}
    local here = {}
    local local_name = (not (engine.is_server and engine.is_server())) and engine.get_player_name and engine.get_player_name() or nil
    for _, p in ipairs(players) do
        if p.x and p.y and p.z then
            here[p.name] = true
            local st = states[p.name]
            if not st then
                st = { tracked = {}, count = 0, wait = math.random() * (A.settings.interval or 1) }
                states[p.name] = st
            end
            local dim = p.dimension or "overworld"
            if st.dim ~= dim then drop_all(st); st.dim = dim end
            st.wait = st.wait - dt
            if st.wait <= 0 then
                st.wait = A.settings.interval or 1
                local function go() look_around(p, st, local_name) end
                local ok, err
                if dim ~= "overworld" and dimensions and dimensions.run_in then ok, err = pcall(dimensions.run_in, dim, go)
                else ok, err = pcall(go) end
                if not ok then print("[ambient_fx] " .. tostring(err)) end
            end
        end
    end
    for name, st in pairs(states) do
        if not here[name] then drop_all(st); states[name] = nil end      -- they left
    end
end

local failed = false
events.on("update", function(e)
    if authority() and particles and particles.add_emitter and engine.find_blocks and #Kind.list() > 0 then
        local ok, err = pcall(tick, e.dt or 0)
        if not ok and not failed then failed = true; print("[ambient_fx] " .. tostring(err)) end
    end
end)

return A
