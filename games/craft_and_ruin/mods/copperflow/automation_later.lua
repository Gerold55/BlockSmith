-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/automation_later.lua - blocks and recipes of the Pulse Clock, Toggler and Fill Gauge (rules: automation.lua). Loaded by init.lua with X.
local X = ...
local C = X.C
local env = { W = X.W, cap = rawget(_G, "capabilities"), say = function(m) if engine.send_chat then pcall(engine.send_chat, m) end end }
copperflow.automation = dofile(X.modPath .. "/automation.lua")(C, env)
copperflow.automation_env = env
local A = copperflow.automation

X.DISPLAY.clock, X.DISPLAY.toggler, X.DISPLAY.gauge = "Pulse Clock", "Toggler", "Fill Gauge"
local function desc(p, text) p.description = text; return p end

for _, n in ipairs(A.clock_periods) do
    for _, st in ipairs({ "off", "on" }) do
        local name = "copperflow:clock_" .. n .. "_" .. st
        local base = (n == A.clock_periods[1] and st == "off") and nil or "copperflow:clock_" .. A.clock_periods[1] .. "_off"
        X.cube(name, "copperflow_clock_" .. n .. "_" .. st .. ".png", desc({ light = st == "on" and 5 or 0 }, "Pulse Clock (" .. n .. " ticks)"), base)
    end
end
for _, st in ipairs({ "off", "on" }) do
    X.model("copperflow_toggler_" .. st, { top = "copperflow_toggler_" .. st, side = "copperflow_relay_side" }, { X.box({ 0, 0, 0 }, { 16, 4, 16 }, X.tops("#top", "#side")) })
    local p = X.callbacks({ rotation = "facing", walkable = true })
    p.light = st == "on" and 5 or 0
    p.description = "Toggler"
    X.reg("copperflow:toggler_" .. st, "copperflow_toggler_" .. st, p, st == "on" and "copperflow:toggler_off" or nil)
end
for level = 0, 15 do
    local p = desc({ rotation = "facing_all" }, "Fill Gauge")
    X.cube("copperflow:gauge_" .. level, "copperflow_gauge_" .. level .. ".png", p, level > 0 and "copperflow:gauge_0" or nil)
end

-- after a load: clocks and gauges start again (their schedule is not saved)
local names = {}
for _, n in ipairs(A.clock_periods) do for _, st in ipairs({ "off", "on" }) do names[#names + 1] = "copperflow:clock_" .. n .. "_" .. st end end
for level = 0, 15 do names[#names + 1] = "copperflow:gauge_" .. level end
engine.register_lbm({ name = "copperflow:automation_start", nodenames = names, run_at_every_load = true,
    action = function(x, y, z) X.core().on_change(x, y, z, nil) end })

local done = false
events.on("update", function()
    if done then return end
    done = true
    if not (survival and survival.register_craft) then return end
    local function have(...) for _, n in ipairs({ ... }) do if engine.get_block_id(n) == 0 then return false end end return true end
    local Cu, Cb, Co = "ore_copper", "cobble", "ore_coal"
    local Rl, T = "copperflow:relay_1_off", "copperflow:torch_on"
    if have(Rl, T) then survival.register_craft({ id = "copperflow:clock", output = "copperflow:clock_1_off", count = 1, recipe = { { T, Rl, T }, { Cb, Cu, Cb } } }) end
    if have(T) then survival.register_craft({ id = "copperflow:toggler", output = "copperflow:toggler_off", count = 1, recipe = { { T, Cb }, { Cu, Cb } } }) end
    if have(Co) and (engine.get_block_id("chest") or 0) ~= 0 then
        survival.register_craft({ id = "copperflow:gauge", output = "copperflow:gauge_0", count = 1, recipe = { { Cu, Co, Cu }, { Cb, "chest", Cb } } })
    end
end, { name = "copperflow_recipes_automation" })
