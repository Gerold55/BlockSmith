-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Test for copperflow/automation.lua on a fake world, with the REAL capabilities library and containers.
-- Run from this folder:  lua automation_test.lua   (or: python3 -c "import lupa;l=lupa.LuaRuntime();l.execute(open('automation_test.lua').read())")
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

local OPAQUE = { stone = true, planks_oak = true, ["copperflow:lamp_off"] = true }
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
local said
local env = { W = W, cap = cap, say = function(m) said = m end }
local M = dofile("../automation.lua")(C, env)
core = C.new(W, {})
local function reset() blocks, metas, bdata, due, queue = {}, {}, {}, {}, {} end
containers.register("chest", { lists = { main = 9 } })
OPAQUE["copperflow:lamp_on"] = true
local function chest(x, y, z) blocks[k(x, y, z)] = "chest"; containers.at(x, y, z):resize("main", 9) end
local function fill(x, y, z, n, c) return cap.get({ x = x, y = y, z = z }, "item", "up").insert({ name = n, count = c }) end

-- 0. names
do
    local a, v, on = C.kind("copperflow:clock_10_on"); check(a == "clock" and v == 10 and on, "parse clock_10_on")
    a, v, on = C.kind("copperflow:toggler_off"); check(a == "toggler" and not on, "parse toggler_off")
    a, v, on = C.kind("copperflow:gauge_7"); check(a == "gauge" and v == 7 and on, "parse gauge_7")
    a, v, on = C.kind("copperflow:gauge_0"); check(a == "gauge" and v == 0 and not on, "parse gauge_0")
    check(C.kind("copperflow:gauge_16") == nil, "gauge_16 is not a part")
end

-- 1. clock: lamp beside it blinks, on for n ticks (2n game ticks) and off for n
do
    reset()
    put(0, 0, 0, "copperflow:clock_2_off"); put(1, 0, 0, "copperflow:lamp_off"); step(1)
    local seq, last = {}, nil
    for t = 1, 40 do
        step(1)
        local lit = name(0, 0, 0):find("_on$") ~= nil
        if lit ~= last then seq[#seq + 1] = { t, lit }; last = lit end
    end
    check(#seq >= 4, "clock: the lamp blinks (" .. #seq .. " changes in 40 ticks)")
    local gap = seq[3] and seq[2] and (seq[3][1] - seq[2][1]) or -1
    check(gap == 4, "clock_2: a phase lasts 4 game ticks, got " .. gap)
    -- a signal stops it
    put(0, 1, 0, "copperflow:charged"); step(4)
    check(name(0, 0, 0) == "copperflow:clock_2_off", "clock: a signal switches it off")
    local ch = 0; local l0 = name(0, 0, 0)
    for _ = 1, 30 do step(1); if name(0, 0, 0) ~= l0 then ch = ch + 1 end end
    check(ch == 0, "clock: held still while powered")
    put(0, 1, 0, "air"); step(1)
    local ch2 = 0; l0 = name(0, 0, 0)
    for _ = 1, 30 do step(1); if name(0, 0, 0) ~= l0 then ch2 = ch2 + 1; l0 = name(0, 0, 0) end end
    check(ch2 >= 2, "clock: runs again when the signal is gone (" .. ch2 .. ")")
    -- right-click: next period, 2 -> 4
    C.extensions.clock.on_use(core, 0, 0, 0, 2, false, nil)
    check(select(2, C.kind(name(0, 0, 0))) == 4, "clock: right-click picks the next period")
    check(said and said:find("4"), "clock: tells the player the period")
end

-- 2. a clock does not run twice (a stray extra tick must not double its speed)
do
    reset()
    put(0, 0, 0, "copperflow:clock_1_off"); put(1, 0, 0, "copperflow:lamp_off")
    for _ = 1, 5 do core.on_change(0, 0, 0, nil) end
    local flips, last = 0, nil
    for _ = 1, 40 do step(1); local lit = name(0, 0, 0):find("_on$") ~= nil; if last ~= nil and lit ~= last then flips = flips + 1 end last = lit end
    check(flips >= 17 and flips <= 21, "clock_1: about 20 flips in 40 ticks even after repeated notices, got " .. flips)
end

-- 3. toggler: every rising input flips it
do
    reset()
    put(0, 0, 0, "copperflow:toggler_off"); put(3, 0, 0, "copperflow:lamp_off"); step(2)
    put(0, 1, 0, "copperflow:charged"); step(3)
    check(name(0, 0, 0) == "copperflow:toggler_on", "toggler: a press switches it on, got " .. name(0, 0, 0))
    put(0, 1, 0, "air"); step(3)
    check(name(0, 0, 0) == "copperflow:toggler_on", "toggler: letting go keeps it on")
    put(0, 1, 0, "copperflow:charged"); step(3)
    check(name(0, 0, 0) == "copperflow:toggler_off", "toggler: the next press switches it off")
    -- wired the way the machine hall does it: source > dust > toggler (facing east) > dust > lamp. Its own output must not come
    -- back round the wire: press, let go, press again has to flip it twice.
    reset()
    put(0, 0, 0, "copperflow:charged"); put(1, 0, 0, "copperflow:dust_0"); put(2, 0, 0, "copperflow:toggler_off", 1)
    put(3, 0, 0, "copperflow:dust_0"); put(4, 0, 0, "copperflow:lamp_off"); step(12)
    check(name(2, 0, 0) == "copperflow:toggler_on", "toggler in a wire: first press on, got " .. name(2, 0, 0))
    check(name(3, 0, 0) == "copperflow:dust_15", "toggler in a wire: powers the dust in FRONT, got " .. name(3, 0, 0))
    put(0, 0, 0, "air"); step(12)
    check(name(1, 0, 0) == "copperflow:dust_0", "toggler in a wire: the dust BEHIND it goes dark (no feedback), got " .. name(1, 0, 0))
    check(name(2, 0, 0) == "copperflow:toggler_on", "toggler in a wire: still on after letting go")
    put(0, 0, 0, "copperflow:charged"); step(12)
    check(name(2, 0, 0) == "copperflow:toggler_off", "toggler in a wire: the second press switches it off, got " .. name(2, 0, 0))
    -- a toggler placed next to a live signal does not flip on its own
    reset(); put(0, 1, 0, "copperflow:charged"); put(0, 0, 0, "copperflow:toggler_off"); step(4)
    check(name(0, 0, 0) == "copperflow:toggler_off", "toggler: placed beside a live block it stays as it is")
end

-- 4. gauge: 0 empty, 1 as soon as there is something, 15 full
do
    reset()
    chest(0, 0, 0)
    put(1, 0, 0, "copperflow:gauge_0", 3); step(5)                  -- meta 3: faces west, reads the chest at x=0
    check(name(1, 0, 0) == "copperflow:gauge_0", "gauge: an empty chest reads 0")
    fill(0, 0, 0, "cobble", 1); step(6)
    check(name(1, 0, 0) == "copperflow:gauge_1", "gauge: one item reads 1, got " .. name(1, 0, 0))
    for _ = 1, 4 do fill(0, 0, 0, "cobble", 64) end; step(6)
    local lv = select(2, C.kind(name(1, 0, 0)))
    check(lv >= 6 and lv <= 9, "gauge: about half full reads about 8, got " .. lv)
    for _ = 1, 9 do fill(0, 0, 0, "cobble", 64) end; step(6)
    check(name(1, 0, 0) == "copperflow:gauge_15", "gauge: full reads 15, got " .. name(1, 0, 0))
    check(metas[k(1, 0, 0)] == 3, "gauge: keeps its facing")
    blocks[k(0, 0, 0)] = nil; step(6)
    check(name(1, 0, 0) == "copperflow:gauge_0", "gauge: nothing there reads 0")
    -- it powers what touches it: a lamp lights while the gauge is above 0
    reset(); chest(0, 0, 0); put(1, 0, 0, "copperflow:gauge_0", 3); put(1, 1, 0, "copperflow:lamp_off"); step(3)
    check(name(1, 1, 0) == "copperflow:lamp_off", "gauge: lamp dark while empty")
    fill(0, 0, 0, "cobble", 3); step(8)
    check(name(1, 1, 0) == "copperflow:lamp_on", "gauge: lamp lights when the chest has something")
end

print(passes .. " passed, " .. fails .. " failed")
if fails > 0 then os.exit(1) end
