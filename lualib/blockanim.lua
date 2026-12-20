-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
--
-- blockanim: animated block models, told by the server to every player's game.
--
-- The engine can turn a model block about an axis through its middle (engine.set_block_spin, drawn by the client: one draw call, no entity per block).
-- That is only what one game draws. This library is the server's side: it remembers which blocks spin, tells every player (and whoever joins later),
-- and stops a spin when its block is broken. Use it from a server mod; the same file also runs in the players' games and applies what the server says.
--
--   local ba = require("blockanim")
--   ba.start()                                              -- once (a server mod's init): hooks for joins and broken blocks, and the receiving end
--   ba.spin(x, y, z, "y", 90 [, offset_degrees])            -- turn about y at 90 degrees a second ("x" "y" "z", or { ax, ay, az }); rate 0 stops
--   ba.stop(x, y, z)
--   ba.get(x, y, z) -> ax, ay, az, rate, offset | nil
--   ba.count()     ba.sync(player_name)   -- (sync is done for you on join)
--
-- The block must have a model (a block with `model = ...`): a plain cube is part of the chunk's mesh and cannot turn. A model of a shaft, a cog, a fan,
-- a water wheel, a windmill hub: make it in Blockbench with its middle on the block's middle and it turns true. The block is kept turning by the game's
-- clock, so a rate change carries on from the angle it had and two blocks with the same rate stay in step; give meshing cogs offsets half a tooth apart.

local ba = rawget(_G, "blockanim") or {}
_G.blockanim = ba
ba.version = 1
ba.channel = "blockanim"

local AXES = { x = { 1, 0, 0 }, y = { 0, 1, 0 }, z = { 0, 0, 1 } }
local spins = {}          -- (server) "x,y,z" -> { x, y, z, ax, ay, az, rate, offset }
local started = false

local function key(x, y, z) return x .. "," .. y .. "," .. z end
local function native(name) return engine and rawget(engine, name) end

local function axis_vec(axis)
    if type(axis) == "string" then return AXES[axis] end
    if type(axis) == "table" then
        local x, y, z = axis[1] or axis.x, axis[2] or axis.y, axis[3] or axis.z
        if type(x) == "number" and type(y) == "number" and type(z) == "number" and (x ~= 0 or y ~= 0 or z ~= 0) then return { x, y, z } end
    end
    return nil
end

local function line_of(s) return string.format("S,%d,%d,%d,%.6g,%.6g,%.6g,%.6g,%.6g", s.x, s.y, s.z, s.ax, s.ay, s.az, s.rate, s.offset) end

-- what this game draws
local function apply_here(s)
    local set = native("set_block_spin")
    if set then pcall(set, s.x, s.y, s.z, s.ax, s.ay, s.az, s.rate, s.offset) end
end
local function stop_here(x, y, z)
    local clear = native("clear_block_spin")
    if clear then pcall(clear, x, y, z) end
end

local function broadcast(text)
    local f = engine and rawget(engine, "send_to_all")
    if f then pcall(f, ba.channel, text) end
end

function ba.spin(x, y, z, axis, rate, offset)
    local v = axis_vec(axis)
    if not v then error("blockanim.spin(x, y, z, axis, rate): axis is \"x\", \"y\", \"z\" or { x, y, z }", 2) end
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
    rate, offset = tonumber(rate) or 0, tonumber(offset) or 0
    if rate == 0 then return ba.stop(x, y, z) end
    local len = math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
    local s = { x = x, y = y, z = z, ax = v[1] / len, ay = v[2] / len, az = v[3] / len, rate = rate, offset = offset }
    local old = spins[key(x, y, z)]
    if old and old.ax == s.ax and old.ay == s.ay and old.az == s.az and old.rate == s.rate and old.offset == s.offset then return end    -- nothing new: say nothing
    spins[key(x, y, z)] = s
    apply_here(s)
    broadcast(line_of(s))
end

function ba.stop(x, y, z)
    x, y, z = math.floor(x), math.floor(y), math.floor(z)
    if not spins[key(x, y, z)] then stop_here(x, y, z); return end
    spins[key(x, y, z)] = nil
    stop_here(x, y, z)
    broadcast(string.format("C,%d,%d,%d", x, y, z))
end

function ba.get(x, y, z)
    local s = spins[key(math.floor(x), math.floor(y), math.floor(z))]
    if s then return s.ax, s.ay, s.az, s.rate, s.offset end
    local g = native("get_block_spin")
    if g then return g(x, y, z) end
end

function ba.count() local n = 0; for _ in pairs(spins) do n = n + 1 end; return n end

-- tells one player (or everyone) all of them, in messages of a few dozen lines
function ba.sync(player)
    local send = engine and (player and rawget(engine, "send_to_player") or rawget(engine, "send_to_all"))
    if not send then return end
    local batch, size = {}, 0
    local function flush()
        if #batch == 0 then return end
        local text = table.concat(batch, "\n")
        if player then pcall(send, player, ba.channel, text) else pcall(send, ba.channel, text) end
        batch, size = {}, 0
    end
    for _, s in pairs(spins) do
        local l = line_of(s)
        batch[#batch + 1] = l; size = size + #l + 1
        if size > 3000 then flush() end
    end
    flush()
end

-- the receiving end (every game): lines from the server
local function receive(channel, data)
    if channel ~= ba.channel or type(data) ~= "string" then return end
    for line in data:gmatch("[^\n]+") do
        local f = {}
        for tok in line:gmatch("[^,]+") do f[#f + 1] = tok end
        if f[1] == "S" and #f >= 9 then
            local set = native("set_block_spin")
            if set then pcall(set, math.tointeger(tonumber(f[2])) or 0, math.tointeger(tonumber(f[3])) or 0, math.tointeger(tonumber(f[4])) or 0,
                              tonumber(f[5]) or 0, tonumber(f[6]) or 0, tonumber(f[7]) or 0, tonumber(f[8]) or 0, tonumber(f[9]) or 0) end
        elseif f[1] == "C" and #f >= 4 then
            stop_here(math.tointeger(tonumber(f[2])) or 0, math.tointeger(tonumber(f[3])) or 0, math.tointeger(tonumber(f[4])) or 0)
        end
    end
end
ba._receive = receive

function ba.start()
    if started then return end
    started = true
    local ev = rawget(_G, "events")
    if ev and ev.on then
        ev.on("server_message", function(e) receive(e.channel, e.data) end)
        if engine and engine.is_authority and engine.is_authority() then
            local pending = {}
            ev.on("player_join", function(e) pending[#pending + 1] = { name = e.player, t = 2.5 } end)      -- (their game is still loading the server's mods for a moment)
            ev.on("update", function(e)
                for i = #pending, 1, -1 do
                    pending[i].t = pending[i].t - (e.dt or 0)
                    if pending[i].t <= 0 then ba.sync(pending[i].name); table.remove(pending, i) end
                end
            end)
            ev.on("block_broken", function(e) if spins[key(e.x, e.y, e.z)] then ba.stop(e.x, e.y, e.z) end end)
        end
    else
        local prev = rawget(_G, "on_server_message")
        _G.on_server_message = function(channel, data, ...) receive(channel, data); if prev then return prev(channel, data, ...) end end
    end
end

return ba
