-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/demo.lua - the MACHINE HALL: six working machines built from Copperflow parts, each with a sign, and a self-test that
-- runs them and tells you what worked. Loaded by init.lua with X.
--
--   /copperflow_hall          builds the hall in front of you (east of where you stand) - walk along it and watch
--   /copperflow_check         builds it, runs every machine for ~35 seconds and reports PASS / FAIL for each in the chat
--
--   copperflow.demo.build(x0, y0, z0)      -> list of machines { name, what, check = function() -> ok, detail }
--   copperflow.demo.run_check(x0, y0, z0, say)   the same as /copperflow_check, with your own `say(text)`
--
-- The machines (bay by bay, 14 blocks apart along +x):
--   1 Item conveyor   clock -> dropper (fed by a funnel from a chest) -> belt -> funnel -> chest. A Minecraft "item transport".
--   2 Auto smelter    ore chest -> funnel -> furnace <- funnel <- coal chest;  furnace -> funnel -> result chest
--   3 Fill meter      chest filling through a funnel; a Fill Gauge reads it and lights lamps (the comparator)
--   4 Toggle lamp     button -> dust -> toggler -> dust -> lamp: press once = on, press again = off (a T flip-flop)
--   5 Breathing bridge clock -> drawbridge: the bridge grows and shrinks by itself
--   6 Dispenser clock clock -> dispenser placing blocks in a row of cells, fed from a chest by a funnel
local X = ...
local D = {}
copperflow.demo = D

local function put(x, y, z, name, meta) engine.set_block_meta(x, y, z, name, meta or 0) end
local function handler(x, y, z, side) return capabilities and capabilities.get and capabilities.get({ x = x, y = y, z = z }, "item", side) end
local function stock(x, y, z, item, count)
    local h = handler(x, y, z)
    if h then return h.insert({ name = item, count = count }) end
end
local function count_in(x, y, z, item)
    local h = handler(x, y, z)
    if not h then return -1 end
    local n = 0
    for s = 1, h.size() do local st = h.get(s); if st and st.count > 0 and (not item or st.name == item) then n = n + st.count end end
    return n
end
D.count_in = count_in
local function sign(x, y, z, title, l2, l3)
    local name
    for _, n in ipairs({ "sign_oak", "sign_spruce", "sign_birch" }) do if (engine.get_block_id(n) or 0) ~= 0 then name = n; break end end
    if not name then return end
    put(x, y, z, name, 0)
    if engine.set_block_text then pcall(engine.set_block_text, x, y, z, { front = { lines = { title, l2 or "", l3 or "" } } }) end
end
local function funnel(x, y, z, meta) put(x, y, z, "copperflow:funnel_open", 0) end

-- The ground and the air of the hall: x 0..83, z -4..4 around the line z0, from y0-3 to y0+5.
local function room(x0, y0, z0, width)
    engine.without_updates(function()
        for x = -1, width do for z = -4, 4 do
            for y = -3, -2 do put(x0 + x, y0 + y, z0 + z, "stone") end
            put(x0 + x, y0 - 1, z0 + z, "stone")
            for y = 0, 6 do put(x0 + x, y0 + y, z0 + z, "air") end
        end end
    end)
end

function D.build(x0, y0, z0)
    local W = 14
    room(x0, y0, z0, W * 6)
    local list = {}
    local function bay(i) return x0 + (i - 1) * W end
    local Y = y0
    -- ---- 1. item conveyor ----------------------------------------------------------------------------------------------------
    do
        local bx = bay(1)
        put(bx + 2, Y + 2, z0, "chest"); put(bx + 2, Y + 1, z0, "copperflow:funnel_open", 0)
        put(bx + 2, Y, z0, "copperflow:dropper_off", 1)                       -- faces east
        put(bx + 1, Y, z0, "copperflow:clock_10_off")                          -- (right-click the clock: another speed)
        for x = 3, 8 do put(bx + x, Y, z0, "copperflow:belt", 1) end
        put(bx + 9, Y - 1, z0, "copperflow:funnel_open", 0); put(bx + 9, Y - 2, z0, "chest")
        stock(bx + 2, Y + 2, z0, "cobble", 40)
        sign(bx + 1, Y, z0 + 2, "1 ITEM CONVEYOR", "clock > dropper > belt", "> funnel > chest")
        list[#list + 1] = { name = "item conveyor", what = "cobble travels dropper > belt > funnel > chest",
            check = function() local n = count_in(bx + 9, Y - 2, z0, "cobble"); return n >= 3, n .. " cobble arrived" end }
    end
    -- ---- 2. auto smelter -------------------------------------------------------------------------------------------------------
    do
        local bx = bay(2)
        local furnace = (engine.get_block_id("furnace") or 0) ~= 0 and "furnace" or "blacksmith:furnace"
        put(bx + 2, Y + 3, z0, "chest"); put(bx + 2, Y + 2, z0, "copperflow:funnel_open", 0); put(bx + 2, Y + 1, z0, furnace)
        put(bx + 3, Y + 1, z0, "copperflow:funnel_side_open", 1); put(bx + 3, Y + 2, z0, "chest")       -- spout west: into the furnace's side (fuel)
        put(bx + 2, Y, z0, "copperflow:funnel_open", 0); put(bx + 2, Y - 1, z0, "chest")                   -- from the bottom: only the result
        stock(bx + 2, Y + 3, z0, "ore_iron", 8); stock(bx + 3, Y + 2, z0, "coal", 8)
        sign(bx + 1, Y, z0 + 2, "2 AUTO SMELTER", "ore on top, coal beside,", "ingots below")
        list[#list + 1] = { name = "auto smelter", what = "ore_iron + coal become iron_ingot in the chest below",
            check = function() local n = count_in(bx + 2, Y - 1, z0, "iron_ingot"); return n >= 1, n .. " ingots made" end }
    end
    -- ---- 3. fill meter -----------------------------------------------------------------------------------------------------------
    do
        local bx = bay(3)
        put(bx + 2, Y + 3, z0, "chest"); put(bx + 2, Y + 2, z0, "copperflow:funnel_open", 0); put(bx + 2, Y + 1, z0, "chest")
        put(bx + 3, Y + 1, z0, "copperflow:gauge_0", 3)                                  -- faces west: reads the chest
        put(bx + 4, Y + 1, z0, "copperflow:dust_0"); put(bx + 5, Y + 1, z0, "copperflow:lamp_off")
        put(bx + 3, Y + 2, z0, "copperflow:lamp_off")                                     -- lights as soon as there is something
        stock(bx + 2, Y + 3, z0, "cobble", 60)
        sign(bx + 1, Y, z0 + 2, "3 FILL METER", "the gauge reads the chest", "0 empty .. 15 full")
        list[#list + 1] = { name = "fill meter", what = "the gauge shows how full the chest is and lights the lamp",
            check = function()
                local n = engine.get_block_name(bx + 3, Y + 1, z0)
                local lv = tonumber(n:match("gauge_(%d+)")) or -1
                return lv >= 1 and engine.get_block_name(bx + 3, Y + 2, z0) == "copperflow:lamp_on", n .. ", lamp " .. engine.get_block_name(bx + 3, Y + 2, z0) end }
    end
    -- ---- 4. toggle lamp ------------------------------------------------------------------------------------------------------------
    do
        local bx = bay(4)
        put(bx + 1, Y, z0, "copperflow:button_off"); put(bx + 2, Y, z0, "copperflow:dust_0"); put(bx + 3, Y, z0, "copperflow:toggler_off", 1)
        put(bx + 4, Y, z0, "copperflow:dust_0"); put(bx + 5, Y, z0, "copperflow:lamp_off")
        sign(bx + 1, Y, z0 + 2, "4 TOGGLE LAMP", "press the button: on", "press again: off")
        D.toggle_pos = { bx + 1, Y, z0 }
        list[#list + 1] = { name = "toggle lamp", what = "one press switches the lamp on, the next switches it off",
            check = function() return D.toggle_ok == true, tostring(D.toggle_note) end,
            script = {
                { t = 3, fn = function() copperflow.core.on_use(bx + 1, Y, z0) end },
                { t = 8, fn = function() D.toggle_on = engine.get_block_name(bx + 5, Y, z0) == "copperflow:lamp_on" end },
                { t = 11, fn = function() copperflow.core.on_use(bx + 1, Y, z0) end },
                { t = 20, fn = function()
                    local off = engine.get_block_name(bx + 5, Y, z0) == "copperflow:lamp_off"
                    D.toggle_ok = D.toggle_on and off
                    D.toggle_note = "after press 1 lamp on=" .. tostring(D.toggle_on) .. ", after press 2 lamp off=" .. tostring(off)
                end } } }
    end
    -- ---- 5. breathing bridge ----------------------------------------------------------------------------------------------------------
    do
        local bx = bay(5)
        put(bx + 1, Y, z0, "copperflow:clock_20_off"); put(bx + 2, Y, z0, "copperflow:drawbridge_8_off", 1)
        sign(bx + 1, Y, z0 + 2, "5 BREATHING BRIDGE", "a clock drives the", "drawbridge in and out")
        local seen_on, seen_off = false, false
        list[#list + 1] = { name = "breathing bridge", what = "the bridge extends and retracts by itself",
            check = function() return seen_on and seen_off, "extended seen=" .. tostring(seen_on) .. " retracted seen=" .. tostring(seen_off) end,
            sample = function()
                local n = 0
                for x = 3, 10 do if engine.get_block_name(bx + x, Y, z0) == "copperflow:bridge" then n = n + 1 end end
                if n >= 5 then seen_on = true end
                if seen_on and n == 0 then seen_off = true end
            end }
    end
    -- ---- 6. dispenser clock --------------------------------------------------------------------------------------------------------------
    do
        local bx = bay(6)
        put(bx + 2, Y + 3, z0, "chest"); put(bx + 2, Y + 2, z0, "copperflow:funnel_open", 0)
        put(bx + 2, Y + 1, z0, "copperflow:dispenser_off", 1)                         -- faces east
        put(bx + 1, Y + 1, z0, "copperflow:clock_4_off")
        stock(bx + 2, Y + 3, z0, "planks_oak", 12)
        sign(bx + 1, Y, z0 + 2, "6 DISPENSER CLOCK", "a funnel feeds the dispenser,", "it puts a plank down each pulse")
        list[#list + 1] = { name = "dispenser", what = "the dispenser puts planks down when the clock pulses",
            check = function()
                local placed = engine.get_block_name(bx + 3, Y + 1, z0) == "planks_oak"
                return placed, "block in front: " .. engine.get_block_name(bx + 3, Y + 1, z0) end }
    end
    return list
end

-- Build, run for 35 s and report. say(text) shows a line to the player.
function D.run_check(x0, y0, z0, say)
    local list = D.build(x0, y0, z0)
    local t, done, steps = 0, false, {}
    for _, m in ipairs(list) do for _, s in ipairs(m.script or {}) do steps[#steps + 1] = { t = s.t, fn = s.fn, done = false } end end
    say("Copperflow check: six machines built east of you. Results in about 35 seconds.")
    local id
    id = events.on("update", function(e)
        if done then return end
        t = t + e.dt
        for _, s in ipairs(steps) do if not s.done and t >= s.t then s.done = true; pcall(s.fn) end end
        for _, m in ipairs(list) do if m.sample then pcall(m.sample) end end
        if t >= 35 then
            done = true
            local pass = 0
            for _, m in ipairs(list) do
                local ok, res, detail = pcall(m.check)
                local good = ok and res
                if good then pass = pass + 1 end
                say((good and "PASS " or "FAIL ") .. m.name .. ": " .. (ok and tostring(detail) or tostring(res)))
            end
            say("Copperflow check: " .. pass .. " of " .. #list .. " machines work.")
            D.last_result = pass .. "/" .. #list
        end
    end, { name = "copperflow_check_run" })
    return list
end

chat.register_command("copperflow_hall", "/copperflow_hall", "Build the Copperflow machine hall: six working machines with signs")
chat.register_command("copperflow_check", "/copperflow_check", "Build the machine hall, run it and report which machines work")
events.on("chat_command", function(e)
    local cmd = e.text:match("^(%S+)")
    if cmd ~= "copperflow_hall" and cmd ~= "copperflow_check" then return end
    e:handle()
    local me = engine.get_player_info(e.player)
    if not me then return end
    local x0, y0, z0 = math.floor(me.x) + 4, math.floor(me.y), math.floor(me.z)
    if cmd == "copperflow_hall" then
        D.build(x0, y0, z0)
        e.reply("Machine hall built to the east: six machines, each with a sign. Press the button at bay 4 (toggle lamp), right-click a clock to change its speed. /copperflow_check tests them all.")
    else
        D.run_check(x0, y0, z0, function(text) if chat and chat.send then chat.send(text, 0.6, 1, 0.8) else print(text) end end)
    end
end, { name = "copperflow_hall_commands" })
return D
