-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Test for copperflow/machines.lua on a fake world, with the REAL capabilities library and containers.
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

-- 0. names
do
    local kk, v, on = C.kind("copperflow:drawbridge_8_on"); check(kk == "drawbridge" and v == 8 and on, "parse drawbridge")
    kk, v, on = C.kind("copperflow:elevator_16_off"); check(kk == "elevator" and v == 16 and not on, "parse elevator")
    kk, v, on = C.kind("copperflow:intake_shut"); check(kk == "intake" and not on, "parse intake shut")
    check(C.kind("copperflow:pipe") == "pipe" and C.kind("copperflow:belt") == "belt" and C.kind("copperflow:sorter") == "sorter", "parse pipe/belt/sorter")
    check(C.kind("copperflow:dust_3") == "dust", "built-in names still parse")
end

-- 1. pipes: chest A -> intake -> pipes -> chest B
do
    chest(0, 1, 0); chest(6, 1, 0)
    fill(0, 1, 0, "cobble", 20)
    put(1, 1, 0, "copperflow:intake_open")
    for x = 2, 5 do put(x, 1, 0, "copperflow:pipe") end
    step(40)
    check(items(6, 1, 0, "cobble") > 0, "pipes: items arrive in the far chest, got " .. items(6, 1, 0, "cobble"))
    step(200)
    check(items(6, 1, 0, "cobble") == 20 and items(0, 1, 0, "cobble") == 0, "pipes: everything moved, nothing lost or made (" .. items(0, 1, 0, "cobble") .. " / " .. items(6, 1, 0, "cobble") .. ")")
    -- the far chest only takes: it does not give back
    fill(6, 1, 0, "iron", 5); step(100)
    check(items(6, 1, 0, "iron") == 5 and items(0, 1, 0, "iron") == 0, "pipes: a chest that touches no intake never gives")
    -- rate: one pass moves at most pipe_rate
    fill(0, 1, 0, "dirt", 64); local before = items(6, 1, 0, "dirt"); step(M.pipe_period); local after = items(6, 1, 0, "dirt")
    check(after - before <= M.pipe_rate, "pipes: one pass moves at most " .. M.pipe_rate .. ", moved " .. (after - before))
end
-- a signal locks the intake
do
    put(1, 2, 0, "copperflow:charged"); step(10)
    check(name(1, 1, 0) == "copperflow:intake_shut", "intake: a signal locks it, got " .. name(1, 1, 0))
    local a = items(6, 1, 0, "dirt"); step(60)
    check(items(6, 1, 0, "dirt") == a, "intake: nothing moves while it is locked")
    put(1, 2, 0, "air"); step(60)
    check(name(1, 1, 0) == "copperflow:intake_open", "intake: opens again without the signal")
end
-- 2. sorter: intake -> pipe -> sorter(facing east) -> chest east (match) / chests north+south (rest)
do
    blocks, metas, bdata, due, queue = {}, {}, {}, {}, {}
    chest(0, 1, 0); chest(5, 1, 0); chest(4, 1, -1); chest(4, 1, 1)
    put(1, 1, 0, "copperflow:intake_open"); put(2, 1, 0, "copperflow:pipe"); put(3, 1, 0, "copperflow:pipe"); put(4, 1, 0, "copperflow:sorter", 1)   -- facing east
    env.set_data(4, 1, 0, "iron")
    fill(0, 1, 0, "iron", 10); fill(0, 1, 0, "cobble", 10); fill(0, 1, 0, "dirt", 10)
    step(300)
    check(items(5, 1, 0, "iron") == 10, "sorter: iron goes forward (east), got " .. items(5, 1, 0, "iron"))
    check(items(5, 1, 0, "cobble") == 0 and items(5, 1, 0, "dirt") == 0, "sorter: nothing else goes forward")
    check(items(4, 1, -1, "cobble") + items(4, 1, 1, "cobble") == 10, "sorter: the rest goes to the sides")
    check(items(4, 1, -1, "dirt") + items(4, 1, 1, "dirt") == 10, "sorter: dirt too")
    check(items(0, 1, 0, "iron") + items(0, 1, 0, "cobble") + items(0, 1, 0, "dirt") == 0, "sorter: the source is empty (nothing lost)")
    -- right-click sets the filter from the held item, empty hand clears it
    core.on_use(4, 1, 0, "cobble"); check(env.data(4, 1, 0) == "cobble", "sorter: right-click with an item sets the filter")
    core.on_use(4, 1, 0, nil); check(env.data(4, 1, 0) == "", "sorter: empty hand clears it")
end
-- 3. drawbridge: extends one block per 2 ticks, retracts the farthest first, stops at an obstacle
do
    blocks, metas, bdata, due, queue = {}, {}, {}, {}, {}
    put(0, 1, 0, "copperflow:drawbridge_4_off", 1)         -- facing east
    put(0, 2, 0, "copperflow:charged"); step(3)
    check(name(0, 1, 0) == "copperflow:drawbridge_4_on", "drawbridge: powered -> on")
    step(20)
    local n = 0; for x = 1, 8 do if name(x, 1, 0) == "copperflow:bridge" then n = n + 1 end end
    check(n == 4 and name(5, 1, 0) == "air", "drawbridge: laid 4 bridge blocks and no more, got " .. n)
    put(0, 2, 0, "air"); step(40)
    n = 0; for x = 1, 8 do if name(x, 1, 0) == "copperflow:bridge" then n = n + 1 end end
    check(n == 0 and name(0, 1, 0) == "copperflow:drawbridge_4_off", "drawbridge: taken back when unpowered")
    put(3, 1, 0, "stone"); put(0, 2, 0, "copperflow:charged"); step(40)
    check(name(1, 1, 0) == "copperflow:bridge" and name(2, 1, 0) == "copperflow:bridge" and name(3, 1, 0) == "stone" and name(4, 1, 0) == "air", "drawbridge: stops at the first thing in the way")
    core.on_use(0, 1, 0); check(name(0, 1, 0) == "copperflow:drawbridge_8_on" and said:find("8"), "drawbridge: right-click cycles the length")
end
-- 4. elevator: the platform rises while powered, comes back when not, stops at ceilings
do
    blocks, metas, bdata, due, queue = {}, {}, {}, {}, {}
    put(0, 1, 0, "copperflow:elevator_4_off"); put(0, 2, 0, "copperflow:lift")
    put(0, 3, 0, "copperflow:charged"); step(3)    -- (a charged block above would be in the way: remove it, power from the side)
    put(0, 3, 0, "air"); put(1, 1, 0, "copperflow:charged"); carried = {}; step(60)
    check(name(0, 1, 0) == "copperflow:elevator_4_on", "elevator: powered -> on, got " .. name(0, 1, 0))
    check(name(0, 6, 0) == "copperflow:lift" and M.lift_offset(0, 1, 0, 4) == 4, "elevator: platform reached the top (offset 4), offset " .. tostring(M.lift_offset(0, 1, 0, 4)))
    check(#carried == 4, "elevator: it carried the riders 4 times, got " .. #carried)
    put(1, 1, 0, "air"); step(60)
    check(M.lift_offset(0, 1, 0, 4) == 0, "elevator: comes back down")
    put(1, 1, 0, "copperflow:charged"); put(0, 5, 0, "stone"); step(60)
    check(M.lift_offset(0, 1, 0, 4) == 2, "elevator: stops below a block in the way (offset 2), offset " .. tostring(M.lift_offset(0, 1, 0, 4)))
end
-- 5. quarry: digs the square below, top layer first, into the chest beside it; waits when full; skips bedrock/obsidian
do
    blocks, metas, bdata, due, queue = {}, {}, {}, {}, {}
    for x = -2, 2 do for z = -2, 2 do for y = 1, 5 do put(x, y, z, "stone") end end end
    put(0, 6, 0, "copperflow:quarry_2_off"); chest(1, 6, 0)
    blocks[k(1, 5, 1)] = "obsidian"; blocks[k(-1, 4, 0)] = "bedrock"
    put(0, 7, 0, "copperflow:charged"); step(5)
    check(name(0, 6, 0) == "copperflow:quarry_2_on", "quarry: powered -> on")
    step(M.quarry_period * 3 + 2)
    check(name(-2, 5, -2) == "air" and name(2, 5, 2) == "stone", "quarry: it starts at a corner of the top layer, in order")
    step(M.quarry_period * 40)
    local top_clear = true; for x = -2, 2 do for z = -2, 2 do if not (x == 1 and z == 1) and name(x, 5, z) ~= "air" then top_clear = false end end end
    check(top_clear, "quarry: the whole top layer is dug (except the obsidian)")
    check(name(1, 5, 1) == "obsidian", "quarry: obsidian is never mined")
    local removed = 0; for x = -2, 2 do for z = -2, 2 do for y = 1, 5 do if name(x, y, z) == "air" then removed = removed + 1 end end end end
    check(items(1, 6, 0, "cobble") == removed and removed > 24, "quarry: every mined stone is in the chest as cobble (" .. items(1, 6, 0, "cobble") .. " of " .. removed .. ")")
    check(name(-1, 4, 0) == "bedrock", "quarry: bedrock is never mined")
    -- a full chest makes it wait instead of throwing things away
    local h = cap.get({ x = 1, y = 6, z = 0 }, "item", "up")
    for i = 1, 9 do h.insert({ name = "iron", count = 64 }) end; h.insert({ name = "cobble", count = 600 })
    local gone = removed; step(M.quarry_period * 10)
    local now = 0; for x = -2, 2 do for z = -2, 2 do for y = 1, 5 do if name(x, y, z) == "air" then now = now + 1 end end end end
    check(now == gone, "quarry: a full chest stops the digging (nothing is lost)")
    -- a signal off stops it too, and the progress is kept
    core.on_use(0, 6, 0); check(said:find("4"), "quarry: right-click cycles the radius")
end
print(string.format("machines_test: %d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
