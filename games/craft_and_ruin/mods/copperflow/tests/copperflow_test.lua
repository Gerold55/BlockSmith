-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Rules test for copperflow/core.lua on a fake world. Run from this folder:  lua copperflow_test.lua
package.path = "../?.lua;" .. package.path
local C = dofile("../core.lua")
local fails, passes = 0, 0
local function check(c, m) if c then passes = passes + 1 else fails = fails + 1; print("FAIL: " .. m) end end

local OPAQUE = { stone = true, planks = true, ["copperflow:lamp_off"] = true, ["copperflow:lamp_on"] = true, chest = true }
local function new_world(opts)
    local w = { blocks = {}, queue = {}, due = {}, tick = 0, data = {}, players = {}, standing = {} }
    w.cur = "overworld"
    local function key(x, y, z) return (w.cur == "overworld" and "" or w.cur .. "|") .. x .. "," .. y .. "," .. z end
    local W = {}
    function W.dim() return w.cur end
    
    
    function W.name(x, y, z) local b = w.blocks[key(x, y, z)]; return b and b[1] or "air" end
    function W.meta(x, y, z) local b = w.blocks[key(x, y, z)]; return b and b[2] or 0 end
    function W.opaque(x, y, z) return OPAQUE[W.name(x, y, z)] or false end
    function W.replaceable(x, y, z) return W.name(x, y, z) == "air" end
    function W.has_data(x, y, z) return w.data[key(x, y, z)] or false end
    function W.now() return w.tick end
    function W.player_near(x, y, z, r)
        for _, p in ipairs(w.players) do
            local dx, dy, dz = p[1] - x, p[2] - y, p[3] - z
            if dx * dx + dy * dy + dz * dz <= r * r then return true end
        end
        return false
    end
    function W.occupied(x, y, z) return w.standing[key(x, y, z)] or false end
    function W.rotatable(x, y, z) return W.name(x, y, z) == "stairs" end
    function W.player_in_line(ax, ay, az, bx, by, bz)
        for _, p in ipairs(w.players) do
            if p[1] >= math.min(ax, bx) and p[1] <= math.max(ax, bx) + 1 and p[3] >= math.min(az, bz) and p[3] <= math.max(az, bz) + 1 and p[2] == ay then return true end
        end
        return false
    end
    function W.play_note(x, y, z, n) w.notes = (w.notes or 0) + 1; w.last_note = n end
    function W.schedule(x, y, z, t)
        for _, d in ipairs(w.due) do if d[1] == x and d[2] == y and d[3] == z and d[5] == w.cur then return end end
        w.due[#w.due + 1] = { x, y, z, w.tick + math.max(1, t), w.cur }
    end
    function W.set(x, y, z, name, meta)
        w.blocks[key(x, y, z)] = name ~= "air" and { name, meta or 0 } or nil
        for _, d in ipairs(C.DIR) do w.queue[#w.queue + 1] = { x + d[1], y + d[2], z + d[3], { x = x, y = y, z = z }, w.cur } end
        -- like the engine for blocks with update_diagonals (all wire): the 8 cells one step up / down on the four sides
        for _, d in ipairs({ { -1, 1, 0 }, { 1, 1, 0 }, { 0, 1, -1 }, { 0, 1, 1 }, { -1, -1, 0 }, { 1, -1, 0 }, { 0, -1, -1 }, { 0, -1, 1 } }) do
            local n = W.name(x + d[1], y + d[2], z + d[3])
            if n:match("^copperflow:dust_") or n:match("^copperflow:conduit_") then
                w.queue[#w.queue + 1] = { x + d[1], y + d[2], z + d[3], { x = x, y = y, z = z, diagonal = true }, w.cur }
            end
        end
    end
    function W.update_around(x, y, z)
        for _, d in ipairs(C.DIR) do
            local nx, ny, nz = x + d[1], y + d[2], z + d[3]
            if W.opaque(nx, ny, nz) then
                for _, e in ipairs(C.DIR) do
                    local tx, ty, tz = nx + e[1], ny + e[2], nz + e[3]
                    if not (tx == x and ty == y and tz == z) then w.queue[#w.queue + 1] = { tx, ty, tz, { x = nx, y = ny, z = nz }, w.cur } end
                end
            end
        end
    end
    function w.put(x, y, z, name, meta) W.set(x, y, z, name, meta); w.queue[#w.queue + 1] = { x, y, z, nil, w.cur } end
    function w.in_dim(dim, fn) local was = w.cur; w.cur = dim; local ok, r = pcall(fn); w.cur = was; if not ok then error(r) end return r end   -- (test helper only: the rules never do this)
    function w.get(x, y, z) return W.name(x, y, z) end
    function w.meta(x, y, z) return W.meta(x, y, z) end
    function w.step(n)
        for _ = 1, n or 1 do
            w.tick = w.tick + 1
            local keep, run = {}, {}
            for _, d in ipairs(w.due) do if d[4] <= w.tick then run[#run + 1] = d else keep[#keep + 1] = d end end
            w.due = keep
            for _, d in ipairs(run) do w.cur = d[5] or "overworld"; w.core.on_tick(d[1], d[2], d[3]) end
            local guard = 0
            while #w.queue > 0 and guard < 20000 do
                local q = table.remove(w.queue, 1); guard = guard + 1
                w.cur = q[5] or "overworld"
                w.core.on_change(q[1], q[2], q[3], q[4] and { from = q[4] } or nil)
            end
        end
    end
    w.core = C.new(W, opts or {})
    return w
end
local function level(w, x, y, z) return tonumber(w.get(x, y, z):match("dust_(%d+)")) end

-- 0. name parsing
do
    local k, v, on = C.kind("copperflow:relay_3_on"); check(k == "relay" and v == 3 and on, "parse relay")
    k, v, on = C.kind("copperflow:transmitter_12_off"); check(k == "transmitter" and v == 12 and not on, "parse transmitter")
    k, v, on = C.kind("copperflow:lantern_5_on"); check(k == "lantern" and v == 5 and on, "parse lantern")
    k, v, on = C.kind("copperflow:doorsense_off"); check(k == "doorsense" and not on, "parse doorsense")
    k, v, on = C.kind("copperflow:gripper_ext"); check(k == "gripper" and on, "parse sticky ext")
    check(C.kind("stone") == nil, "foreign block")
end

-- 1. switch + dust fading 15..1
do
    local w = new_world()
    for x = 0, 20 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_off")
    for x = 1, 20 do w.put(x, 1, 0, "copperflow:dust_0") end
    w.step(2); w.core.on_use(0, 1, 0); w.step(2)
    check(w.get(0, 1, 0) == "copperflow:switch_on", "switch on")
    check(level(w, 1, 1, 0) == 15, "15 next to the switch, got " .. tostring(level(w, 1, 1, 0)))
    check(level(w, 5, 1, 0) == 11, "11 four further")
    check(level(w, 15, 1, 0) == 1, "1 at fifteen")
    check(level(w, 16, 1, 0) == 0, "0 at sixteen")
    w.core.on_use(0, 1, 0); w.step(2)
    check(level(w, 1, 1, 0) == 0 and level(w, 10, 1, 0) == 0, "switch off: line dark")
end

-- 2. lamp
do
    local w = new_world()
    for x = 0, 6 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_off"); w.put(1, 1, 0, "copperflow:dust_0"); w.put(2, 1, 0, "copperflow:dust_0")
    w.put(3, 1, 0, "copperflow:lamp_off"); w.step(2)
    w.core.on_use(0, 1, 0); w.step(2)
    check(w.get(3, 1, 0) == "copperflow:lamp_on", "lamp lights")
    w.core.on_use(0, 1, 0); w.step(1)
    check(w.get(3, 1, 0) == "copperflow:lamp_on", "lamp lingers")
    w.step(6)
    check(w.get(3, 1, 0) == "copperflow:lamp_off", "lamp off after delay")
end

-- 3. button pulse
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:button_off"); w.put(1, 1, 0, "copperflow:lamp_off"); w.step(2)
    w.core.on_use(0, 1, 0); w.step(2)
    check(w.get(1, 1, 0) == "copperflow:lamp_on", "button lights the lamp beside it")
    w.step(30)
    check(w.get(0, 1, 0) == "copperflow:button_off", "button released")
    check(w.get(1, 1, 0) == "copperflow:lamp_off", "lamp off again")
end

-- 4. torch inverts
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:torch_on"); w.put(1, 0, 0, "copperflow:switch_off"); w.step(3)
    check(w.get(0, 1, 0) == "copperflow:torch_on", "torch lit")
    w.core.on_use(1, 0, 0); w.step(5)
    check(w.get(0, 1, 0) == "copperflow:torch_off", "powered block puts torch out")
    w.core.on_use(1, 0, 0); w.step(5)
    check(w.get(0, 1, 0) == "copperflow:torch_on", "and back")
end

-- 5. relay delay and direction
do
    local w = new_world()
    for x = 0, 8 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_off")
    w.put(1, 1, 0, "copperflow:relay_2_off", 1)       -- facing east
    w.put(2, 1, 0, "copperflow:dust_0")
    w.step(2); w.core.on_use(0, 1, 0); w.step(2)
    check(w.get(1, 1, 0) == "copperflow:relay_2_off", "relay waits")
    w.step(4)
    check(w.get(1, 1, 0) == "copperflow:relay_2_on", "relay on after 4 ticks")
    check(level(w, 2, 1, 0) == 15, "relay refreshes to 15")
    w.core.on_use(1, 1, 0); w.step(1)
    check(w.get(1, 1, 0) == "copperflow:relay_3_on", "right click raises delay")
end

-- 6. transmitter -> receiver / lantern, channels, range
do
    local w = new_world()
    for x = 0, 200 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_off")
    w.put(1, 1, 0, "copperflow:transmitter_3_off")
    w.put(50, 1, 0, "copperflow:lantern_3_off")
    w.put(60, 1, 0, "copperflow:lantern_4_off")
    w.put(190, 1, 0, "copperflow:lantern_3_off")
    w.step(3)
    w.core.on_use(0, 1, 0); w.step(4)
    check(w.get(1, 1, 0) == "copperflow:transmitter_3_on", "transmitter on")
    check(w.get(50, 1, 0) == "copperflow:lantern_3_on", "same channel lights")
    check(w.get(60, 1, 0) == "copperflow:lantern_4_off", "other channel stays dark")
    check(w.get(190, 1, 0) == "copperflow:lantern_3_off", "out of range stays dark")
    w.core.on_use(0, 1, 0); w.step(4)
    check(w.get(50, 1, 0) == "copperflow:lantern_3_off", "off again")
    -- retune the lamp
    w.core.on_use(0, 1, 0); w.step(4)
    w.core.on_use(60, 1, 0)                                   -- 4 -> 5
    w.core.on_use(60, 1, 0); w.step(2)
    check(w.get(60, 1, 0) == "copperflow:lantern_6_off", "retune cycles")
    for _ = 1, 13 do w.core.on_use(60, 1, 0) end             -- 6 .. 19 -> wraps to 3
    w.step(4)
    check(w.get(60, 1, 0) == "copperflow:lantern_3_on", "wraps to channel 3 and lights, got " .. w.get(60, 1, 0))
end

-- 7. receiver powers a dust
do
    local w = new_world()
    for x = 0, 6 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_on"); w.put(1, 1, 0, "copperflow:transmitter_1_off")
    w.put(3, 1, 0, "copperflow:receiver_1_off"); w.put(4, 1, 0, "copperflow:dust_0"); w.put(5, 1, 0, "copperflow:lamp_off")
    w.step(6)
    check(w.get(3, 1, 0) == "copperflow:receiver_1_on", "receiver on")
    check(level(w, 4, 1, 0) == 15, "receiver feeds dust")
    check(w.get(5, 1, 0) == "copperflow:lamp_on", "and the lamp")
end

-- 8. sensors
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:sensor_off"); w.put(1, 1, 0, "copperflow:lamp_off")
    w.put(5, 1, 0, "copperflow:doorsense_off")
    w.step(10)
    check(w.get(0, 1, 0) == "copperflow:sensor_off", "no one near")
    check(w.get(5, 1, 0) == "copperflow:doorsense_on", "doorsense on when no one near")
    w.players[1] = { 1, 1, 1 }; w.step(10)
    check(w.get(0, 1, 0) == "copperflow:sensor_on" and w.get(1, 1, 0) == "copperflow:lamp_on", "sensor sees player")
    check(w.get(5, 1, 0) == "copperflow:doorsense_on" or w.get(5, 1, 0) == "copperflow:doorsense_off", "doorsense exists")
    w.players[1] = { 5, 1, 1 }; w.step(10)
    check(w.get(5, 1, 0) == "copperflow:doorsense_off", "doorsense off when near")
end

-- 9. plate
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:plate_off"); w.put(1, 1, 0, "copperflow:lamp_off"); w.step(5)
    w.standing["0,1,0"] = true; w.step(8)
    check(w.get(1, 1, 0) == "copperflow:lamp_on", "plate lights lamp")
    w.standing["0,1,0"] = false; w.step(20)
    check(w.get(1, 1, 0) == "copperflow:lamp_off", "plate releases")
end

-- 10. inverter
do
    local w = new_world()
    w.put(0, 0, 0, "stone")
    w.put(0, 1, 0, "copperflow:switch_off")
    w.put(1, 1, 0, "copperflow:inverter_off", 1)      -- faces east, back is west
    w.put(2, 1, 0, "copperflow:lamp_off")
    w.step(6)
    check(w.get(2, 1, 0) == "copperflow:lamp_on", "inverter lit while its back is unpowered")
    w.core.on_use(0, 1, 0); w.step(8)
    check(w.get(2, 1, 0) == "copperflow:lamp_off", "off when powered")
end

-- 11. actuators: push, retract, sticky pull, limit, immovable
do
    local w = new_world({ immovable = { bedrock = true } })
    w.put(0, 1, 0, "copperflow:switch_off")
    w.put(1, 1, 0, "copperflow:actuator", 1)           -- facing east
    w.put(2, 1, 0, "stone"); w.put(3, 1, 0, "planks")
    w.step(3); w.core.on_use(0, 1, 0); w.step(4)
    check(w.get(1, 1, 0) == "copperflow:actuator_ext", "actuator extended")
    check(w.get(2, 1, 0) == "copperflow:actuator_head", "head in front")
    check(w.get(3, 1, 0) == "stone" and w.get(4, 1, 0) == "planks", "blocks pushed")
    w.core.on_use(0, 1, 0); w.step(4)
    check(w.get(1, 1, 0) == "copperflow:actuator" and w.get(2, 1, 0) == "air", "plain actuator retracts, leaves blocks")
end
do
    local w = new_world()
    w.put(0, 1, 0, "copperflow:switch_off"); w.put(1, 1, 0, "copperflow:gripper", 1); w.put(2, 1, 0, "stone")
    w.step(3); w.core.on_use(0, 1, 0); w.step(4)
    check(w.get(2, 1, 0) == "copperflow:actuator_head" and w.get(3, 1, 0) == "stone", "sticky pushes stone from 2 to 3")
    w.core.on_use(0, 1, 0); w.step(4)
    check(w.get(2, 1, 0) == "stone" and w.get(3, 1, 0) == "air", "sticky pulls it back")
end
do
    local w = new_world({ immovable = { bedrock = true } })
    w.put(0, 1, 0, "copperflow:switch_on"); w.put(1, 1, 0, "copperflow:actuator", 1); w.put(2, 1, 0, "bedrock")
    w.step(5)
    check(w.get(1, 1, 0) == "copperflow:actuator" and w.get(2, 1, 0) == "bedrock", "bedrock blocks")
    local w2 = new_world()
    w2.put(0, 1, 0, "copperflow:switch_on"); w2.put(1, 1, 0, "copperflow:actuator", 1)
    for x = 2, 14 do w2.put(x, 1, 0, "stone") end            -- 13 blocks
    w2.step(5)
    check(w2.get(1, 1, 0) == "copperflow:actuator", "13 blocks is too many")
    local w3 = new_world()
    w3.put(0, 1, 0, "copperflow:switch_on"); w3.put(1, 1, 0, "copperflow:actuator", 1); w3.put(2, 1, 0, "stone"); w3.data["2,1,0"] = true
    w3.step(5)
    check(w3.get(1, 1, 0) == "copperflow:actuator", "chest-like block not moved")
end

-- 12. automatic door: sensor -> sticky actuator pulls a door panel open, closes when the player leaves
do
    local w = new_world()
    -- layout (x east): sensor at x=0 powers the sticky actuator at x=1 (adjacent) which faces east (panel at x=2, in front)
    w.put(0, 0, 0, "stone")
    w.put(0, 1, 0, "copperflow:doorsense_off")           -- on while NO ONE is near
    w.put(1, 1, 0, "copperflow:gripper", 1)
    w.put(2, 1, 0, "planks")                              -- the door panel
    w.step(10)
    -- nobody near: doorsense on -> actuator extends: that is the CLOSED state for a pull-open design? Here: extended = door pushed away
    check(w.get(1, 1, 0) == "copperflow:gripper_ext", "no one near: actuator extended (door shut)")
    w.players[1] = { 0, 1, 0 }; w.step(12)
    check(w.get(1, 1, 0) == "copperflow:gripper", "player near: actuator retracts")
    check(w.get(2, 1, 0) == "planks", "sticky pulled the panel back")
    w.players[1] = nil; w.step(12)
    check(w.get(1, 1, 0) == "copperflow:gripper_ext", "player left: actuator extends again")
end

-- 13b. conduit line laid first, switch flipped afterwards (the way a player builds), long run
do
    local w = new_world()
    for x = 0, 70 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_off")
    for x = 1, 40 do w.put(x, 1, 0, "copperflow:conduit_0") end
    w.step(3)
    w.put(0, 1, 0, "copperflow:switch_on"); w.step(80)
    local function cl(x) return tonumber(w.get(x, 1, 0):match("conduit_(%d+)")) end
    check(cl(1) == 30 and cl(2) == 29 and cl(15) == 16 and cl(30) == 1, "late switch: conduit levels 30,29,..16,..1 got " .. cl(1) .. "," .. cl(2) .. "," .. cl(15) .. "," .. cl(30))
    -- and dust for comparison: 15 blocks
    local d = new_world()
    for x = 0, 40 do d.put(x, 0, 0, "stone") end
    d.put(0, 1, 0, "copperflow:switch_off")
    for x = 1, 30 do d.put(x, 1, 0, "copperflow:dust_0") end
    d.step(3); d.put(0, 1, 0, "copperflow:switch_on"); d.step(80)
    local function dl(x) return tonumber(d.get(x, 1, 0):match("dust_(%d+)")) end
    check(dl(1) == 15 and dl(15) == 1 and dl(16) == 0, "dust reaches 15, got " .. dl(1) .. "," .. dl(15) .. "," .. dl(16))
end
-- 13c. conduit around a corner, up a step, and fed through dust
do
    local w = new_world()
    for x = 0, 60 do for z = 0, 30 do w.put(x, 0, z, "stone") end end
    w.put(0, 1, 0, "copperflow:switch_on")
    for x = 1, 10 do w.put(x, 1, 0, "copperflow:conduit_0") end
    for z = 1, 10 do w.put(10, 1, z, "copperflow:conduit_0") end          -- corner
    w.put(10, 1, 11, "stone"); for z = 11, 20 do w.put(10, 2, z, "copperflow:conduit_0") end   -- step up
    w.step(80)
    local function cl(x, y, z) return tonumber(w.get(x, y, z):match("conduit_(%d+)")) or -1 end
    check(cl(10, 1, 0) == 21 and cl(10, 1, 10) == 11, "corner: conduit keeps losing 1 half step a block, got " .. cl(10, 1, 0) .. "," .. cl(10, 1, 10))
    check(cl(10, 2, 11) > 0 and cl(10, 2, 20) == 1, "step up: still 1 half step per block, got " .. cl(10, 2, 11) .. "," .. cl(10, 2, 20))
    local d = new_world()
    for x = 0, 60 do d.put(x, 0, 0, "stone") end
    d.put(0, 1, 0, "copperflow:switch_on")
    for x = 1, 5 do d.put(x, 1, 0, "copperflow:dust_0") end                 -- dust 15..11
    for x = 6, 40 do d.put(x, 1, 0, "copperflow:conduit_0") end
    d.step(80)
    local function c2(x) return tonumber(d.get(x, 1, 0):match("conduit_(%d+)")) or -1 end
    check(c2(6) == 2 * (11 - 1) and c2(25) == 1 and c2(26) == 0, "dust then conduit: " .. c2(6) .. "," .. c2(25) .. "," .. c2(26))
end
-- 13. conduit: half-steps, twice the range of dust
do
    local w = new_world()
    for x = 0, 40 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_on")
    for x = 1, 32 do w.put(x, 1, 0, "copperflow:conduit_0") end
    w.step(3)
    local function cl(x) return tonumber(w.get(x, 1, 0):match("conduit_(%d+)")) end
    check(cl(1) == 30, "first conduit holds 30 half steps, got " .. tostring(cl(1)))
    check(cl(15) == 16, "15th conduit still half strength")
    check(cl(30) == 1 and cl(31) == 0, "conduit reaches 30 blocks")
    w.put(33, 1, 0, "copperflow:lamp_off"); w.step(2)
    check(w.get(33, 1, 0) == "copperflow:lamp_off", "too far for the lamp")
    local w2 = new_world()
    for x = 0, 40 do w2.put(x, 0, 0, "stone") end
    w2.put(0, 1, 0, "copperflow:switch_on")
    for x = 1, 20 do w2.put(x, 1, 0, "copperflow:conduit_0") end
    w2.put(21, 1, 0, "copperflow:lamp_off"); w2.step(3)
    check(w2.get(21, 1, 0) == "copperflow:lamp_on", "a conduit lights a lamp 21 blocks away")
    -- dust into conduit
    local w3 = new_world()
    for x = 0, 40 do w3.put(x, 0, 0, "stone") end
    w3.put(0, 1, 0, "copperflow:switch_on"); w3.put(1, 1, 0, "copperflow:dust_0"); w3.put(2, 1, 0, "copperflow:conduit_0"); w3.step(3)
    check(w3.get(1, 1, 0) == "copperflow:dust_15" and w3.get(2, 1, 0) == "copperflow:conduit_28", "dust 15 feeds conduit 28, got " .. w3.get(2, 1, 0))
end

-- 14. analyzer: compare and subtract
do
    local w = new_world()
    -- analyzer at (5,1,0) facing east (meta 1): rear = west (4), sides = north (z-1) and south (z+1)
    for x = 0, 8 do w.put(x, 0, 0, "stone") end
    w.put(5, 1, 0, "copperflow:analyzer_c_0", 1)
    w.put(1, 1, 0, "copperflow:switch_on")
    for x = 2, 4 do w.put(x, 1, 0, "copperflow:dust_0") end        -- rear gets 15-3 = 12
    w.put(6, 1, 0, "copperflow:lamp_off")
    w.step(6)
    check(w.get(5, 1, 0) == "copperflow:analyzer_c_13", "analyzer passes rear 13, got " .. w.get(5, 1, 0))
    -- a stronger side signal blocks it in compare mode
    w.put(5, 0, 1, "stone"); w.put(5, 1, 1, "copperflow:charged"); w.step(6)
    check(w.get(5, 1, 0) == "copperflow:analyzer_c_0", "side 15 > rear 13: nothing")
    w.core.on_use(5, 1, 0); w.step(6)
    check(w.get(5, 1, 0) == "copperflow:analyzer_s_0", "subtract mode: 13 - 15 -> 0")
    w.put(5, 1, 1, "air"); w.put(5, 1, -1, "copperflow:dust_0"); w.put(5, 0, -1, "stone"); w.put(6, 1, -1, "air")
    w.step(4)
    -- side dust fed by a switch for exactly 5: three dust after the switch next to the analyzer's north side
    local w2 = new_world()
    for x = 0, 8 do for z = -6, 2 do w2.put(x, 0, z, "stone") end end
    w2.put(5, 1, 0, "copperflow:analyzer_s_0", 1)
    w2.put(1, 1, 0, "copperflow:switch_on")
    for x = 2, 4 do w2.put(x, 1, 0, "copperflow:dust_0") end        -- rear 12
    w2.put(5, 1, -1, "copperflow:dust_0")
    w2.put(5, 1, -2, "copperflow:dust_0"); w2.put(5, 1, -3, "copperflow:dust_0"); w2.put(5, 1, -4, "copperflow:dust_0")
    w2.put(5, 1, -5, "copperflow:switch_on")                         -- side: dust at -4 has 14... walk down to 11
    w2.step(8)
    local side = tonumber(w2.get(5, 1, -1):match("dust_(%d+)"))
    local out = tonumber(w2.get(5, 1, 0):match("analyzer_s_(%d+)"))
    check(side ~= nil and out == math.max(13 - side, 0), "subtract: 13 - " .. tostring(side) .. " = " .. tostring(out))
end

-- 15. router: split and rotate
do
    local w = new_world()
    -- router at (5,1,5) facing north (meta 0): back = south (z+1), outputs front (z-1), left (x-1), right (x+1)
    for x = 0, 10 do for z = 0, 8 do w.put(x, 0, z, "stone") end end
    w.put(5, 1, 5, "copperflow:router_1_0_off", 0)
    w.put(5, 1, 6, "copperflow:switch_off")
    w.put(5, 1, 4, "copperflow:lamp_off"); w.put(4, 1, 5, "copperflow:lamp_off"); w.put(6, 1, 5, "copperflow:lamp_off")
    w.step(3)
    w.core.on_use(5, 1, 6); w.step(6)
    check(w.get(5, 1, 4) == "copperflow:lamp_on" and w.get(4, 1, 5) == "copperflow:lamp_on" and w.get(6, 1, 5) == "copperflow:lamp_on", "split mode: all three outputs")
    w.core.on_use(5, 1, 6); w.step(10)
    check(w.get(5, 1, 4) == "copperflow:lamp_off", "off again")
    w.core.on_use(5, 1, 5); w.step(2)                                  -- rotate mode
    check(w.get(5, 1, 5):match("router_2_") ~= nil, "router switched to rotate mode, got " .. w.get(5, 1, 5))
    local function lit() return { w.get(5, 1, 4) == "copperflow:lamp_on", w.get(4, 1, 5) == "copperflow:lamp_on", w.get(6, 1, 5) == "copperflow:lamp_on" } end
    w.core.on_use(5, 1, 6); w.step(6); local a = lit()
    check(a[1] and not a[2] and not a[3], "first pulse: front only")
    w.core.on_use(5, 1, 6); w.step(10)
    w.core.on_use(5, 1, 6); w.step(6); local b = lit()
    check(b[2] and not b[1] and not b[3], "second pulse: left only")
    w.core.on_use(5, 1, 6); w.step(10)
    w.core.on_use(5, 1, 6); w.step(6); local c = lit()
    check(c[3] and not c[1] and not c[2], "third pulse: right only")
end

-- 16. echo sensor
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:echo_off"); w.put(1, 1, 0, "copperflow:lamp_off"); w.step(3)
    check(w.core.vibration(20, 1, 0) == 0, "too far to hear")
    check(w.core.vibration(5, 1, 0) == 1, "heard a block break 5 away")
    w.step(3)
    check(w.get(1, 1, 0) == "copperflow:lamp_on", "echo powers the lamp")
    w.step(14)
    check(w.get(0, 1, 0) == "copperflow:echo_off" and w.get(1, 1, 0) == "copperflow:lamp_off", "echo pulse ends")
end

-- 17. signal plate latches on each step
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:signalplate_off"); w.put(1, 1, 0, "copperflow:lamp_off"); w.step(6)
    w.standing["0,1,0"] = true; w.step(8)
    check(w.get(1, 1, 0) == "copperflow:lamp_on", "stepping on latches it on")
    w.standing["0,1,0"] = false; w.step(10)
    check(w.get(1, 1, 0) == "copperflow:lamp_on", "stepping off does nothing")
    w.standing["0,1,0"] = true; w.step(8)
    check(w.get(0, 1, 0) == "copperflow:signalplate_off", "second step latches it off")
end

-- 18. tripline: a player crossing the line trips both hooks
do
    local w = new_world()
    for x = 0, 8 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:tripline_off"); w.put(6, 1, 0, "copperflow:tripline_off")
    w.put(0, 1, 1, "copperflow:lamp_off"); w.step(8)
    check(w.get(0, 1, 0) == "copperflow:tripline_off", "line is quiet")
    w.players[1] = { 3.5, 1, 0.5 }; w.step(8)
    check(w.get(0, 1, 0) == "copperflow:tripline_on" and w.get(6, 1, 0) == "copperflow:tripline_on", "crossing trips both hooks")
    check(w.get(0, 1, 1) == "copperflow:lamp_on", "a lamp beside a hook lights")
    w.players[1] = nil; w.step(8)
    check(w.get(0, 1, 0) == "copperflow:tripline_off", "released")
    w.put(3, 1, 0, "stone"); w.players[1] = { 3.5, 1, 0.5 }; w.step(8)
    check(w.get(0, 1, 0) == "copperflow:tripline_off", "a block in the way: no line")
end

-- 19. heavy actuator pushes 36, a normal one only 12; rotary turns a block
do
    local w = new_world()
    w.put(0, 1, 0, "copperflow:switch_on"); w.put(1, 1, 0, "copperflow:heavy", 1)
    for x = 2, 37 do w.put(x, 1, 0, "stone") end                      -- 36 blocks
    w.step(5)
    check(w.get(1, 1, 0) == "copperflow:heavy_ext" and w.get(38, 1, 0) == "stone", "heavy actuator pushes 36 blocks")
    local w2 = new_world()
    w2.put(0, 1, 0, "copperflow:switch_on"); w2.put(1, 1, 0, "copperflow:heavy", 1)
    for x = 2, 38 do w2.put(x, 1, 0, "stone") end                    -- 37
    w2.step(5)
    check(w2.get(1, 1, 0) == "copperflow:heavy", "37 is too many")
    local w3 = new_world()
    w3.put(0, 1, 0, "copperflow:switch_off"); w3.put(1, 1, 0, "copperflow:rotary_off", 1); w3.put(2, 1, 0, "stairs", 0); w3.put(3, 1, 0, "stone")
    w3.step(3); w3.core.on_use(0, 1, 0); w3.step(4)
    check(w3.core and (w3.get(2, 1, 0) == "stairs") and select(2, (function() return 0, w3.blocks["2,1,0"][2] end)()) == 1, "rotary turned the stairs a quarter")
    w3.core.on_use(0, 1, 0); w3.step(3); w3.core.on_use(0, 1, 0); w3.step(4)
    check(w3.blocks["2,1,0"][2] == 2, "and again")
    check(w3.blocks["3,1,0"][2] == 0 and w3.get(3, 1, 0) == "stone", "a block that cannot turn is left alone")
end

-- 20. beacon and warning lamps flash while powered
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:switch_off"); w.put(1, 1, 0, "copperflow:beacon_off"); w.put(0, 1, 1, "copperflow:warning_off")
    w.put(0, 0, 1, "stone"); w.step(3)
    w.core.on_use(0, 1, 0); w.step(3)
    check(w.get(1, 1, 0) == "copperflow:beacon_lit", "beacon lights when powered")
    w.step(15)
    check(w.get(1, 1, 0) == "copperflow:beacon_dim", "beacon blinks off after 14 ticks")
    w.step(15)
    check(w.get(1, 1, 0) == "copperflow:beacon_lit", "and on again")
    local seen = {}
    for _ = 1, 24 do w.step(1); seen[w.get(0, 1, 1)] = true end
    check(seen["copperflow:warning_lit"] and seen["copperflow:warning_dim"], "warning lamp flashes quickly")
    w.core.on_use(0, 1, 0); w.step(20)
    check(w.get(1, 1, 0) == "copperflow:beacon_off" and w.get(0, 1, 1) == "copperflow:warning_off", "both off when power goes")
end

-- 21. hand controller: a whole channel on or off by remote
do
    local w = new_world()
    w.put(0, 0, 0, "stone"); w.put(0, 1, 0, "copperflow:lantern_4_off"); w.put(5, 0, 0, "stone"); w.put(5, 1, 0, "copperflow:receiver_4_off")
    w.put(6, 1, 0, "copperflow:lamp_off"); w.step(3)
    w.core.set_hand(4, true); w.step(4)
    check(w.get(0, 1, 0) == "copperflow:lantern_4_on" and w.get(6, 1, 0) == "copperflow:lamp_on", "hand controller lights channel 4")
    w.core.set_hand(4, false); w.step(8)
    check(w.get(0, 1, 0) == "copperflow:lantern_4_off", "and switches it off")
end

-- 14. note block: sounds once when it gets power, keeps its note, tunes on right-click
do
    local w = new_world()
    for x = 0, 10 do w.put(x, 0, 0, "stone") end
    w.put(4, 1, 0, "copperflow:note_off", 7)
    w.put(1, 1, 0, "copperflow:dust_0"); w.put(2, 1, 0, "copperflow:dust_0"); w.put(3, 1, 0, "copperflow:dust_0"); w.step(3)
    check((w.notes or 0) == 0 and w.get(4, 1, 0) == "copperflow:note_off", "unpowered note block is silent")
    w.put(0, 1, 0, "copperflow:switch_on"); w.step(4)
    check(w.get(4, 1, 0) == "copperflow:note_on" and w.notes == 1 and w.last_note == 7, "powered: note 7 plays once, got " .. tostring(w.notes))
    w.step(6); check(w.notes == 1, "and does not repeat while it stays powered")
    w.put(0, 1, 0, "copperflow:switch_off"); w.step(5)
    check(w.get(4, 1, 0) == "copperflow:note_off" and w.meta(4, 1, 0) == 7, "power off: back to off, note kept")
    w.put(0, 1, 0, "copperflow:switch_on"); w.step(5)
    check(w.notes == 2, "plays again on the next power-up")
    local w2 = new_world(); w2.put(0, 1, 0, "copperflow:note_off", 24)
    w2.core.on_use(0, 1, 0); check(w2.meta(0, 1, 0) == 0 and w2.last_note == 0, "right-click: 24 wraps to 0 and plays it")
    w2.core.on_use(0, 1, 0); check(w2.meta(0, 1, 0) == 1, "then 1")
end



-- 13d. Conduit Booster halfway along a dust line: full strength out of its front, never back into the line before it
do
    local w = new_world()
    for x = 0, 80 do w.put(x, 0, 0, "stone") end
    w.put(0, 1, 0, "copperflow:switch_off")
    for x = 1, 8 do w.put(x, 1, 0, "copperflow:dust_0") end
    w.put(9, 1, 0, "copperflow:booster_off", 1)                   -- meta 1 = facing +x
    for x = 10, 45 do w.put(x, 1, 0, "copperflow:conduit_0") end
    w.put(46, 1, 0, "copperflow:lamp_off")
    w.step(3); w.put(0, 1, 0, "copperflow:switch_on"); w.step(150)
    local function cl(x) return tonumber(w.get(x, 1, 0):match("conduit_(%d+)")) or -1 end
    check(w.get(9, 1, 0) == "copperflow:booster_on", "booster: on when its back is live, got " .. w.get(9, 1, 0))
    check(cl(10) == 30 and cl(39) == 1 and cl(40) == 0, "booster: 30 blocks of conduit after it, got " .. cl(10) .. "," .. cl(39) .. "," .. cl(40))
    w.put(0, 1, 0, "copperflow:switch_off"); w.step(300)
    local live = false
    for x = 1, 45 do local n = w.get(x, 1, 0); if (n:match("dust_") or n:match("conduit_")) and not n:match("_0$") then live = true end end
    check(not live and w.get(9, 1, 0) == "copperflow:booster_off", "booster: everything switches off with the source")
end

-- 12. wire climbs a step up and comes down again (the engine tells a wire about pieces one step up / down: update_diagonals)
do
    local w = new_world()
    w.put(0, 1, 0, "copperflow:switch_on")
    for x = 1, 4 do w.put(x, 1, 0, "copperflow:dust_0") end
    w.put(5, 1, 0, "stone")                                   -- the step
    for x = 5, 8 do w.put(x, 2, 0, "copperflow:dust_0") end   -- wire on top of it
    w.step(40)
    check(level(w, 4, 1, 0) == 12, "stairs: lower wire is 12")
    check(level(w, 5, 2, 0) == 11, "stairs: climbs the step (11), got " .. tostring(level(w, 5, 2, 0)))
    check(level(w, 8, 2, 0) == 8, "stairs: and carries on at the top (8)")
    w.put(5, 2, 0, "air"); w.step(40)
    check(level(w, 6, 2, 0) == 0, "stairs: breaking the piece on the step darkens the top wire, got " .. tostring(level(w, 6, 2, 0)))
    w.put(5, 2, 0, "copperflow:dust_0"); w.step(40)
    check(level(w, 8, 2, 0) == 8, "stairs: putting it back relights the top wire")
    w.put(4, 2, 0, "stone"); w.step(40)       -- a solid block above the lower piece blocks the climb
    check(level(w, 5, 2, 0) == 0, "stairs: a solid block above the lower piece stops it, got " .. tostring(level(w, 5, 2, 0)))
end
-- and down: the source is at the top
do
    local w = new_world()
    w.put(0, 2, 0, "copperflow:switch_on")
    for x = 1, 4 do w.put(x, 2, 0, "copperflow:dust_0") end
    w.put(5, 1, 0, "stone")
    w.put(5, 2, 0, "copperflow:dust_0")
    w.put(6, 2, 0, "air")
    w.put(6, 1, 0, "copperflow:dust_0"); w.put(7, 1, 0, "copperflow:dust_0")
    w.step(40)
    check(level(w, 5, 2, 0) == 11, "stairs down: top run reaches the edge")
    check(level(w, 6, 1, 0) == 10 and level(w, 7, 1, 0) == 9, "stairs down: steps down to the lower wire, got " .. tostring(level(w, 6, 1, 0)))
end

-- 13. wireless extensions: Relay Tower, Resonance Crystal, Ancient Network Core, World Signal Nexus, Dimensional Beacon + Rift Receiver
do
    local function setup(range)
        local w = new_world({ range = range or 20 })
        w.put(0, 1, 0, "copperflow:switch_off"); w.put(1, 1, 0, "copperflow:transmitter_3_off")
        return w
    end
    local function on(w, x, y, z) return w.get(x, y, z):match("_on$") ~= nil end
    -- range: a receiver 30 blocks away does not hear a transmitter with range 20 ...
    local w = setup(); w.put(31, 1, 0, "copperflow:receiver_3_off"); w.step(3)
    w.core.on_use(0, 1, 0); w.step(5)
    check(on(w, 1, 1, 0), "wireless: transmitter on")
    check(not on(w, 31, 1, 0), "wireless: out of range stays off")
    -- ... but a tower in the middle carries it
    w.put(16, 1, 0, "copperflow:tower"); w.step(6)
    check(on(w, 31, 1, 0), "tower: a receiver 30 away hears it through a tower in the middle, got " .. w.get(31, 1, 0))
    -- two towers chain, a third far one does not
    w.put(46, 1, 0, "copperflow:tower"); w.put(60, 1, 0, "copperflow:receiver_3_off"); w.step(6)
    check(not on(w, 60, 1, 0), "tower: 16 away from a tower that is itself not fed by a second hop... (46 is 30 from the tower at 16: no)")
    w.put(36, 1, 0, "copperflow:tower"); w.step(6)
    check(on(w, 60, 1, 0), "tower: chain 16 -> 36 -> 46 reaches the receiver at 60")
    w.put(36, 1, 0, "air"); w.core.network_changed(); w.step(6)
    check(not on(w, 60, 1, 0), "tower: breaking the middle tower cuts the chain again")
    check(on(w, 31, 1, 0), "tower: the near receiver still hears")
    -- a tower does not carry another channel
    w.put(31, 1, 2, "copperflow:receiver_4_off"); w.step(6)
    check(not on(w, 31, 1, 2), "tower: other channel stays off")
    -- crystal: doubles the reach of the transmitter it touches
    local c = setup(); c.put(35, 1, 0, "copperflow:receiver_3_off"); c.step(3); c.core.on_use(0, 1, 0); c.step(5)
    check(not on(c, 35, 1, 0), "crystal: 34 blocks is out of range 20")
    c.put(1, 2, 0, "copperflow:crystal"); c.step(3)
    check(on(c, 35, 1, 0), "crystal: touching the transmitter doubles the range to 40")
    -- network core: towers within its radius are one network
    local n = setup(); n.put(15, 1, 0, "copperflow:tower"); n.put(70, 1, 0, "copperflow:tower"); n.put(75, 1, 0, "copperflow:receiver_3_off"); n.step(3)
    n.core.on_use(0, 1, 0); n.step(6)
    check(not on(n, 75, 1, 0), "network core: without it the far tower is not reached")
    n.put(40, 1, 0, "copperflow:netcore"); n.step(6)
    check(on(n, 75, 1, 0), "network core: both towers are within 64 of it, so they are one network")
    n.put(40, 1, 0, "air"); n.core.network_changed(); n.step(6)
    check(not on(n, 75, 1, 0), "network core: gone, the link is gone")
    -- nexus: no range at all, same dimension only
    local x = new_world({ range = 20 })
    x.put(0, 1, 0, "copperflow:switch_off"); x.put(1, 1, 0, "copperflow:nexus_7_off"); x.put(900, 1, 5, "copperflow:receiver_7_off"); x.put(900, 1, 9, "copperflow:receiver_8_off")
    x.step(3); x.core.on_use(0, 1, 0); x.step(6)
    check(on(x, 1, 1, 0), "nexus: on while powered")
    check(on(x, 900, 1, 5), "nexus: a receiver 900 blocks away on its channel hears it")
    check(not on(x, 900, 1, 9), "nexus: other channels do not")
    x.core.on_use(0, 1, 0); x.step(6)
    check(not on(x, 900, 1, 5), "nexus: off again with the power")
    -- dimensional beacon + rift receiver
    local r = new_world({ range = 20 })
    r.in_dim("nether", function() r.put(0, 1, 0, "copperflow:switch_off"); r.put(1, 1, 0, "copperflow:dimbeacon_5_off"); r.put(3, 1, 3, "copperflow:receiver_5_off") end)
    r.put(400, 1, 400, "copperflow:rift_5_off"); r.put(401, 1, 400, "copperflow:receiver_5_off"); r.put(402, 1, 400, "copperflow:rift_6_off")
    r.step(5)
    r.in_dim("nether", function() r.core.on_use(0, 1, 0) end); r.step(30)
    check(r.in_dim("nether", function() return on(r, 1, 1, 0) end), "rift: the beacon is on in the nether")
    check(r.in_dim("nether", function() return on(r, 3, 1, 3) end), "rift: an ordinary receiver beside it in the nether hears it too")
    check(on(r, 400, 1, 400), "rift: the Rift Receiver in the overworld hears the beacon in the nether, got " .. r.get(400, 1, 400))
    check(not on(r, 401, 1, 400), "rift: an ordinary receiver in the overworld does not")
    check(not on(r, 402, 1, 400), "rift: another channel does not")
    r.in_dim("nether", function() r.core.on_use(0, 1, 0) end); r.step(30)
    check(not on(r, 400, 1, 400), "rift: off when the beacon goes off (within a second)")
    r.in_dim("nether", function() r.core.on_use(0, 1, 0) end); r.step(30)
    check(on(r, 400, 1, 400), "rift: on again")
    r.in_dim("nether", function() r.core.on_use(1, 1, 0) end); r.step(30)      -- retune the beacon to channel 6
    check(not on(r, 400, 1, 400) and on(r, 402, 1, 400), "rift: retuning the beacon moves the signal to the new channel")
    -- a transmitter (not a beacon) never reaches a rift
    local q = new_world({ range = 20 }); q.put(0, 1, 0, "copperflow:switch_off"); q.put(1, 1, 0, "copperflow:transmitter_5_off"); q.put(400, 1, 400, "copperflow:rift_5_off")
    q.step(4); q.core.on_use(0, 1, 0); q.step(6)
    check(not on(q, 400, 1, 400), "rift: an ordinary transmitter does not cross")
end

-- 14. the part API: a part from ANOTHER mod (its own prefix), a T flip-flop: every rising edge of its input flips its output
do
    C.register_kind("toggler", {
        prefix = "demo:",
        match = function(rest) if rest == "toggler_off" then return 0, false elseif rest == "toggler_on" then return 0, true end end,
        joins = true,
        out = function(ctx, x, y, z, d, v, on) if on then return 15, true end return 0, false end,
        on_change = function(ctx, x, y, z, info, v, on)
            local powered = ctx.input(x, y, z) > 0
            local was = ctx.latched and ctx.latched[x .. "," .. y .. "," .. z]
            ctx.latched = ctx.latched or {}
            ctx.latched[x .. "," .. y .. "," .. z] = powered
            if powered and not was then ctx.put(x, y, z, on and "demo:toggler_off" or "demo:toggler_on", ctx.W.meta(x, y, z)) end
        end,
    })
    check(C.kind("demo:toggler_on") == "toggler" and select(3, C.kind("demo:toggler_on")) == true, "api: a foreign prefix is recognised")
    check(C.kind("demo:other") == nil, "api: and only its own names")
    local w = new_world()
    w.put(0, 1, 0, "copperflow:switch_off"); w.put(1, 1, 0, "demo:toggler_off"); w.put(2, 1, 0, "copperflow:lamp_off")
    w.step(3)
    w.core.on_use(0, 1, 0); w.step(10)
    check(w.get(1, 1, 0) == "demo:toggler_on", "api: first rising edge turns it on")
    check(w.get(2, 1, 0) == "copperflow:lamp_on", "api: its out() powers the lamp beside it")
    w.core.on_use(0, 1, 0); w.step(10); w.core.on_use(0, 1, 0); w.step(10)
    check(w.get(1, 1, 0) == "demo:toggler_off", "api: the second rising edge turns it off again")
end
print(string.format("copperflow_test: %d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
