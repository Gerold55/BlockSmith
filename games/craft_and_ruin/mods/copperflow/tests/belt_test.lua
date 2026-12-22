-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- (setup copied from machines_test.lua), with the REAL capabilities library and containers.
-- Run from this folder:  lua machines_test.lua   (or: python3 -c "import lupa;l=lupa.LuaRuntime();l.execute(open('machines_test.lua').read())")
package.path = "../?.lua;../../../../../lualib/?.lua;" .. package.path
local fails, passes = 0, 0
local function check(c, m) if c then passes = passes + 1 else fails = fails + 1; print("FAIL: " .. m) end end

-- ---- a fake world, shared by the core's adapter and by the capabilities library ----------------------------------------------------
local blocks, metas, bdata, due, queue, tick = {}, {}, {}, {}, {}, 0
local function k(x, y, z) return x .. "," .. y .. "," .. z end
local function name(x, y, z) return blocks[k(x, y, z)] or "air" end
engine = {
    is_authority = function() return true end,
    get_block_name = name,
    get_block_data = function(x, y, z) return bdata[k(x, y, z)] end,
    set_block_data = function(x, y, z, d) bdata[k(x, y, z)] = d; return true end,
    register_block = function() end,
}
tags = { matches = function() return false end }
tools = { read_data = function(m) local t = {} for kk, v in tostring(m or ""):gmatch("([%w_]+)=([^,]*)") do t[kk] = v end return t end,
          with_data = function(m, key, value) local t = tools.read_data(m); t[key] = value ~= nil and tostring(value) or nil
            local p = {} for kk, v in pairs(t) do p[#p + 1] = kk .. "=" .. v end table.sort(p) return table.concat(p, ",") end }
containers = require("containers")
require("capabilities")
local cap = capabilities
local C = dofile("../core.lua")

local OPAQUE = { stone = true, ["copperflow:lamp_off"] = true }
local W = {}
function W.name(x, y, z) return name(x, y, z) end
function W.meta(x, y, z) return metas[k(x, y, z)] or 0 end
function W.opaque(x, y, z) return OPAQUE[name(x, y, z)] or false end
function W.replaceable(x, y, z) return name(x, y, z) == "air" end
function W.has_data(x, y, z) return false end
function W.now() return tick end
function W.player_near() return false end
function W.occupied() return false end
function W.schedule(x, y, z, t)
    for _, d in ipairs(due) do if d[1] == x and d[2] == y and d[3] == z then return end end
    due[#due + 1] = { x, y, z, tick + math.max(1, t) }
end
function W.set(x, y, z, n, m)
    blocks[k(x, y, z)] = n ~= "air" and n or nil; metas[k(x, y, z)] = m or 0
    for _, d in ipairs(C.DIR) do queue[#queue + 1] = { x + d[1], y + d[2], z + d[3], { x = x, y = y, z = z } } end
end
function W.update_around() end
local function put(x, y, z, n, m) W.set(x, y, z, n, m); queue[#queue + 1] = { x, y, z, nil } end
local core
local function step(n)
    for _ = 1, n or 1 do
        tick = tick + 1
        local keep, run = {}, {}
        for _, d in ipairs(due) do if d[4] <= tick then run[#run + 1] = d else keep[#keep + 1] = d end end
        due = keep
        for _, d in ipairs(run) do core.on_tick(d[1], d[2], d[3]) end
        local guard = 0
        while #queue > 0 and guard < 20000 do
            local q = table.remove(queue, 1); guard = guard + 1
            core.on_change(q[1], q[2], q[3], q[4] and { from = q[4] } or nil)
        end
    end
end

-- chests: a container with 9 slots, in the capabilities library
containers.register("chest", { lists = { main = 9 } })
local function chest(x, y, z) blocks[k(x, y, z)] = "chest"; containers.at(x, y, z):resize("main", 9) end
local function items(x, y, z, n) local h = cap.get({ x = x, y = y, z = z }, "item", "up"); return h and h.count(n) or -1 end
local function fill(x, y, z, n, c) cap.get({ x = x, y = y, z = z }, "item", "up").insert({ name = n, count = c }) end

local said, pushed, carried = nil, {}, {}
local env = {
    W = W, cap = cap,
    data = function(x, y, z) return bdata[k(x, y, z)] end,
    set_data = function(x, y, z, s) bdata[k(x, y, z)] = s end,
    drops = function(n) return { { item = n == "stone" and "cobble" or n, count = 1 } } end,
    say = function(m) said = m end,
    push = function(x, y, z, dx, dz, s) pushed[#pushed + 1] = { x, y, z, dx, dz, s } end,
    carry = function(x, y, z, dy) carried[#carried + 1] = { x, y, z, dy } end,
    immovable = { obsidian = true },
}
local M = dofile("../machines.lua")(C, env)
core = C.new(W, {})

-- Test for the v62 conveyor belt: the stopped twin, the items' steady speed and lane. Same fake world as machines_test.lua.
-- 1. a belt held by a signal swaps to its stopped twin (the tread stands still), keeps its facing, and runs again when the signal goes
do
    local kk, v, on = C.kind("copperflow:belt_stopped"); check(kk == "belt" and not on, "belt_stopped parses as a belt")
    blocks, metas, bdata, due, queue = {}, {}, {}, {}, {}
    put(0, 1, 0, "copperflow:belt", 2); step(3)
    check(name(0, 1, 0) == "copperflow:belt", "belt: runs by itself")
    local n0 = #pushed; step(6); check(#pushed > n0, "belt: pushes while it runs")
    put(0, 2, 0, "copperflow:charged"); step(6)
    check(name(0, 1, 0) == "copperflow:belt_stopped" and W.meta(0, 1, 0) == 2, "belt: a signal swaps it to the stopped twin, same facing, got " .. name(0, 1, 0))
    local n1 = #pushed; step(10); check(#pushed == n1, "belt: a held belt pushes nothing")
    put(0, 2, 0, "air"); step(6)
    check(name(0, 1, 0) == "copperflow:belt" and W.meta(0, 1, 0) == 2, "belt: the signal gone, it runs again")
    local n2 = #pushed; step(6); check(#pushed > n2, "belt: pushes again")
    check(M.belt_period == 2, "belt: ticks every 2 ticks")
end
-- 2. items: a fake entity table; the real belt_v62.lua sets the speed along the belt and eases them to the middle of the lane
do
    local ents = { { 3.2, 1.25, 0.9 }, { 3.5, 1.25, 0.5 }, { 9.5, 1.25, 0.5 } }   -- belt at (3,1,0), facing east
    local setv = {}
    entities = {
        in_radius = function() return {} end,
        _in_radius = function() return { 1, 2, 3 } end,
        _pos = function(id) return ents[id][1], ents[id][2], ents[id][3] end,
        _vel = function(id) return 0, -0.1, 0 end,
        _set_vel = function(id, vx, vy, vz) setv[id] = { vx, vy, vz } end,
    }
    engine.get_player_position = nil
    local calls = {}
    engine.set_block_frames = function(b, list, fps) calls[#calls + 1] = { b, #list, fps } end
    local X = { box = function() end, model = function() end, reg = function() end, callbacks = function() return {} end, tops = function() end }
    local env2 = { push = function() end }
    copperflow = { machines = M }
    dofile("../belt_v62.lua")(X, env2)
    env2.push(3, 1, 0, 1, 0, 3.0)
    local v = M.belt_item_speed
    check(setv[2] and math.abs(setv[2][1] - v) < 1e-9 and math.abs(setv[2][3]) < 1e-9, "item in the lane's middle: full speed along, nothing across")
    check(setv[2][2] == -0.1, "item keeps its own vertical speed (it rests on the belt)")
    check(setv[1] and setv[1][1] == v and setv[1][3] < 0, "item off the middle (z .9): eased back across (towards z .5)")
    check(setv[3] == nil, "an item on another cell is left alone")
    env2.push(3, 1, 0, 0, 1, 3.0); check(setv[2][3] == v and setv[2][1] == 0, "facing south: the speed runs along z")
    check(#calls == 1 and calls[1][1] == "copperflow:belt" and calls[1][2] == 16, "16 frames registered for the belt")
    check(math.abs(calls[1][3] - v * M.belt_travel * 16) < 1e-9, "the tread runs one pixel per pixel the items travel")
end
print(string.format("belt_test: %d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
