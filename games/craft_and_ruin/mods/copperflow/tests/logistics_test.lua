-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Test for copperflow/machines.lua on a fake world, with the REAL capabilities library and containers.
-- Run from this folder:  lua logistics_test.lua   (or: python3 -c "import lupa;l=lupa.LuaRuntime();l.execute(open('logistics_test.lua').read())")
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
local function items(x, y, z, n) local h = cap.get({ x = x, y = y, z = z }, "item", "up"); return h and h.count(n) or -1 end
local function fill(x, y, z, n, c) cap.get({ x = x, y = y, z = z }, "item", "up").insert({ name = n, count = c }) end

containers.register("funnel_c", { lists = { main = 9 } })
for _, n in ipairs({ "copperflow:funnel_open", "copperflow:funnel_shut", "copperflow:funnel_side_open", "copperflow:funnel_side_shut",
                     "copperflow:dropper_off", "copperflow:dropper_on", "copperflow:dispenser_off", "copperflow:dispenser_on" }) do
    containers.register(n, { lists = { main = 9 } })
end
local said, ejected, sneak, lying = nil, {}, false, {}
PICK = 1
local env = {
    W = W, cap = cap,
    swap = function(x, y, z, n, m)        -- like containers.swap: the contents stay
        local keep = bdata[k(x, y, z)]
        local meta = m or metas[k(x, y, z)] or 0
        W.set(x, y, z, n, meta); bdata[k(x, y, z)] = keep
    end,
    pickup = function(x, y, z, fn)
        for i, it in ipairs(lying) do if it.x == x and it.y == y and it.z == z and fn(it.name, it.count) then table.remove(lying, i); return true end end
    end,
    eject = function(n, x, y, z, vx, vy, vz) ejected[#ejected + 1] = { n = n, x = x, y = y, z = z, vx = vx, vy = vy, vz = vz } end,
    can_place = function(n) return n == "planks_oak" or n == "cobble" end,
    sneaking = function() return sneak end, say = function(m) said = m end,
    random = function(n) return math.min(PICK, n) end,
}
local M = dofile("../logistics.lua")(C, env)
core = C.new(W, {})
local function reset() blocks, metas, bdata, due, queue, ejected, lying = {}, {}, {}, {}, {}, {}, {} end
local function funnel_with(x, y, z, name, meta) put(x, y, z, name, meta or 0); containers.at(x, y, z):resize("main", 9) end
local function stock(x, y, z, n, c) return cap.get({ x = x, y = y, z = z }, "item", "up").insert({ name = n, count = c }) end

-- 0. names
do
    local a, v, on = C.kind("copperflow:funnel_side_shut"); check(a == "funnel" and v == 1 and not on, "parse funnel_side_shut")
    a, v, on = C.kind("copperflow:funnel_open"); check(a == "funnel" and v == 0 and on, "parse funnel_open")
    a, v, on = C.kind("copperflow:dropper_on"); check(a == "dropper" and on, "parse dropper_on")
    a, v, on = C.kind("copperflow:dispenser_off"); check(a == "dispenser" and not on, "parse dispenser_off")
end

-- 1. funnel (spout down): chest above -> funnel -> chest below, one item every funnel_period ticks, nothing lost
do
    reset()
    chest(0, 3, 0); chest(0, 1, 0); funnel_with(0, 2, 0, "copperflow:funnel_open")
    fill(0, 3, 0, "cobble", 20)
    step(M.funnel_period * 4)
    local moved = items(0, 1, 0, "cobble")
    check(moved > 0 and moved <= 5, "funnel: it moves items one at a time, moved " .. moved)
    step(400)
    check(items(0, 1, 0, "cobble") == 20 and items(0, 3, 0, "cobble") == 0, "funnel: all 20 arrive below (" .. items(0, 3, 0, "cobble") .. " above, " .. items(0, 1, 0, "cobble") .. " below)")
    check(items(0, 2, 0, "cobble") == 0, "funnel: it is empty afterwards")
end
-- 2. a funnel on a full chest keeps its items (no loss) and the chest above is not drained further than the funnel can hold
do
    reset()
    chest(0, 3, 0); chest(0, 1, 0); funnel_with(0, 2, 0, "copperflow:funnel_open")
    for i = 1, 9 do fill(0, 1, 0, "iron", 64) end                 -- the chest below is full
    fill(0, 3, 0, "dirt", 500)
    step(600)
    local total = items(0, 3, 0, "dirt") + items(0, 2, 0, "dirt") + items(0, 1, 0, "dirt")
    check(total == 500 - 0 or total == 500, "funnel: a full target loses nothing (total " .. total .. ")")
    check(items(0, 2, 0, "dirt") > 0, "funnel: it holds what it could not pass on")
end
-- 3. a signal locks the funnel
do
    reset()
    chest(0, 3, 0); chest(0, 1, 0); funnel_with(0, 2, 0, "copperflow:funnel_open")
    put(1, 2, 0, "copperflow:charged"); step(10)
    check(name(0, 2, 0) == "copperflow:funnel_shut", "funnel: a signal locks it, got " .. name(0, 2, 0))
    fill(0, 3, 0, "cobble", 5); step(100)
    check(items(0, 1, 0, "cobble") == 0 and items(0, 3, 0, "cobble") == 5, "funnel: nothing moves while locked")
    put(1, 2, 0, "air"); step(100)
    check(name(0, 2, 0) == "copperflow:funnel_open" and items(0, 1, 0, "cobble") == 5, "funnel: opens and finishes the job")
end
-- 4. a side funnel: the spout points away from the player (meta = the way they looked: meta 2 faces the player toward +Z, so the spout goes -Z)
do
    reset()
    chest(0, 2, -1); chest(0, 2, 1); chest(0, 3, 0)
    funnel_with(0, 2, 0, "copperflow:funnel_side_open", 2)
    fill(0, 3, 0, "cobble", 6); step(200)
    check(items(0, 2, -1, "cobble") == 6 and items(0, 2, 1, "cobble") == 0, "side funnel: meta 2 pushes toward north (-Z), got " .. items(0, 2, -1, "cobble") .. " / " .. items(0, 2, 1, "cobble"))
    check(select(1, M.spout(0, 2, 0, 1)) == 0 and select(3, M.spout(0, 2, 0, 1)) == -1, "spout(): north for meta 2")
end
-- 5. a dropped item lying above is picked up (only when the whole stack fits); funnels chain
do
    reset()
    chest(0, 0, 0); funnel_with(0, 1, 0, "copperflow:funnel_open"); funnel_with(0, 2, 0, "copperflow:funnel_open")
    lying[1] = { x = 0, y = 3, z = 0, name = "apple", count = 3 }
    step(200)
    check(#lying == 0 and items(0, 0, 0, "apple") == 3, "funnel: picks up a dropped stack and chains down into the chest, got " .. items(0, 0, 0, "apple"))
end
-- 6. sneak + empty hand turns it; an ordinary click is left to the container screen
do
    reset()
    funnel_with(0, 2, 0, "copperflow:funnel_open")
    check(core.on_use(0, 2, 0, nil, "me") == false, "funnel: an ordinary click is not ours (the screen opens)")
    sneak = true
    check(core.on_use(0, 2, 0, nil, "me") == true and name(0, 2, 0) == "copperflow:funnel_side_open" and W.meta(0, 2, 0) == 0, "funnel: sneak-click: down -> side")
    for i = 1, 3 do core.on_use(0, 2, 0, nil, "me") end
    check(name(0, 2, 0) == "copperflow:funnel_side_open" and W.meta(0, 2, 0) == 3, "funnel: turns through the four sides")
    core.on_use(0, 2, 0, nil, "me"); check(name(0, 2, 0) == "copperflow:funnel_open", "funnel: and back to down")
    check(core.on_use(0, 2, 0, "cobble", "me") == false, "funnel: sneaking with an item in hand is not a turn")
    sneak = false
end
-- 7. dropper: a signal fires ONE item into the container in front; the contents are kept through the on/off name change
do
    reset()
    chest(2, 1, 0); funnel_with(1, 1, 0, "copperflow:dropper_off", 1)      -- facing east
    stock(1, 1, 0, "cobble", 5)
    step(3); check(items(2, 1, 0, "cobble") == 0, "dropper: nothing happens without a signal")
    put(1, 2, 0, "copperflow:charged"); step(8)
    check(name(1, 1, 0) == "copperflow:dropper_on", "dropper: turns 'on' with the signal")
    check(items(2, 1, 0, "cobble") == 1 and items(1, 1, 0, "cobble") == 4, "dropper: exactly one item moved (" .. items(2, 1, 0, "cobble") .. ", " .. items(1, 1, 0, "cobble") .. " left)")
    step(60); check(items(2, 1, 0, "cobble") == 1, "dropper: only once per signal")
    put(1, 2, 0, "air"); step(8)
    check(name(1, 1, 0) == "copperflow:dropper_off" and items(1, 1, 0, "cobble") == 4, "dropper: off again, contents kept")
    put(1, 2, 0, "copperflow:charged"); step(8)
    check(items(2, 1, 0, "cobble") == 2, "dropper: the next signal gives the next item")
end
-- 8. dropper with nothing in front: the item is thrown out (up when meta 4); into a solid wall nothing happens
do
    reset()
    funnel_with(1, 1, 0, "copperflow:dropper_off", 0)                       -- facing north
    stock(1, 1, 0, "apple", 2)
    put(1, 2, 0, "copperflow:charged"); step(8)
    check(#ejected == 1 and ejected[1].n == "apple" and ejected[1].vz < 0, "dropper: thrown out to the north, " .. #ejected)
    check(items(1, 1, 0, "apple") == 1, "dropper: one item gone from the slots")
    reset()
    funnel_with(1, 1, 0, "copperflow:dropper_off", 4); stock(1, 1, 0, "apple", 1)
    put(2, 1, 0, "copperflow:charged"); step(8)
    check(#ejected == 1 and ejected[1].vy > 0, "dropper: meta 4 throws upward")
    reset()
    funnel_with(1, 1, 0, "copperflow:dropper_off", 0); stock(1, 1, 0, "apple", 1); put(1, 1, -1, "stone")
    put(1, 2, 0, "copperflow:charged"); step(8)
    check(#ejected == 0 and items(1, 1, 0, "apple") == 1, "dropper: a solid wall in front keeps the item")
    reset()
    funnel_with(1, 1, 0, "copperflow:dropper_off", 0)                       -- empty
    put(1, 2, 0, "copperflow:charged"); step(8)
    check(#ejected == 0, "dropper: an empty dropper does nothing")
end
-- 9. dispenser: blocks are put down in front, other items are dropped, own behaviours win
do
    reset()
    funnel_with(1, 1, 0, "copperflow:dispenser_off", 1)                     -- east
    stock(1, 1, 0, "planks_oak", 2); stock(1, 1, 0, "apple", 1)
    put(1, 2, 0, "copperflow:charged"); step(8)
    check(name(2, 1, 0) == "planks_oak" and items(1, 1, 0, "planks_oak") == 1, "dispenser: a block item is placed in front")
    put(1, 2, 0, "air"); step(8); put(1, 2, 0, "copperflow:charged"); step(8)
    check(name(2, 1, 0) == "planks_oak" and items(1, 1, 0, "planks_oak") == 1 and #ejected == 0, "dispenser: a solid block in front keeps the item")
    local used
    PICK = 2
    M.behave["apple"] = function(info) used = info; info.take(); return true end
    put(1, 2, 0, "air"); step(8); put(1, 2, 0, "copperflow:charged"); step(8)
    check(used and used.name == "apple" and used.tx == 2 and used.dx == 1, "dispenser: M.behave gets the info")
    check(items(1, 1, 0, "apple") == 0, "dispenser: the behaviour took the item")
end
print(string.format("logistics_test: %d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
