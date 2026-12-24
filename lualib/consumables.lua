-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- consumables.lua - items you use by HOLDING right-click for a moment: food, drinks, bandages, potions.
--
--   local consumables = require("consumables")
--   consumables.register("mymod:bandage", {
--       seconds  = 1.6,                  -- how long the button has to be held
--       slow     = 0.2,                  -- walking speed while using it (1 = no change); sprinting is off meanwhile
--       crumbs   = true,                 -- bits of the item's picture fly off (needs the particles library)
--       pose     = true,                 -- the item is brought to the mouth and shaken in first person
--       bite_every = 0.2,                -- how often on_bite is called (for a chewing sound)
--       can_use  = function(item) return true end,            -- false: nothing happens
--       on_start = function(item) end,
--       on_bite  = function(item, progress) end,              -- progress 0..1
--       on_finish = function(item, slot, count) end,          -- it was held long enough: take one away, give the effect
--       on_stop  = function(item, finished) end,              -- ended, either way
--   })
--
-- Keeping the button down after one is finished starts the next. Letting go, changing slot or opening a screen cancels.
-- Put the require in a mod that runs on the server too, so that guests of a multiplayer game are slowed as well.

local M = { defs = {}, active = nil }
local CHANNEL, SOURCE = "consumables:using", "consumables"
local waited = 0          -- the hold time at which the next use may start

local function is_server() return engine.is_server and engine.is_server() end
local function authority() return not engine.is_authority or engine.is_authority() end

local function slow_player(player, speed)
    local ok, attributes = pcall(require, "attributes")
    if not ok or not attributes then return end
    if speed and speed < 1 then attributes.add_modifier(player, "speed", SOURCE, { op = "mul_total", value = speed - 1 })
    else attributes.remove_modifier(player, "speed", SOURCE) end
end

local function tell_world(speed)
    if authority() then slow_player(engine.get_player_name(), speed)
    elseif engine.send_to_server then engine.send_to_server(CHANNEL, tostring(speed or 1)) end
end

-- the item to the mouth: in from the side, then up and down as it is chewed
local function pose(t)
    if not engine.set_first_person_offset then return end
    local near = math.min(1, t / 0.2)
    local chew = t > 0.2 and math.abs(math.cos(t * math.pi * 5)) * 0.07 or 0
    engine.set_first_person_offset(-0.46 * near, 0.12 * near + chew, 0.02 * near, 10 * near, 55 * near, -15 * near)
end

local function crumbs(item)
    if not (particles and particles.spawn) then return end
    local x, y, z = engine.get_player_position()
    local yaw, pitch = engine.get_player_look()
    local a, b = math.rad(yaw), math.rad(pitch)
    local fx, fy, fz = math.cos(a) * math.cos(b), math.sin(b), math.sin(a) * math.cos(b)
    particles.spawn({ pos = { x + fx * 0.6, y + 1.36 + fy * 0.6, z + fz * 0.6 }, block = item,   -- (bits of its picture)
                      amount = 4, spread = { 0.06, 0.03, 0.06 }, velocity = { fx * 0.3, 0.5, fz * 0.3 },
                      velocity_spread = { 1.1, 0.5, 1.1 }, gravity = 8, life = 0.4, size = 0.035 })
end

local function stop(finished)
    local a = M.active
    if not a then return end
    M.active = nil
    if engine.set_first_person_offset then engine.set_first_person_offset() end
    if engine.set_player_controls and a.def.slow < 1 then engine.set_player_controls{ sprint = true } end
    if a.def.slow < 1 then tell_world(nil) end
    if a.def.on_stop then a.def.on_stop(a.item, finished) end
end

local function step()
    local hold = engine.get_item_hold and engine.get_item_hold() or 0
    if hold <= 0 then waited = 0 stop(false) return end
    local slot = hotbar.get_active_slot()
    local item, count = hotbar.get_slot(slot)
    local a = M.active
    if a and (a.item ~= item or a.slot ~= slot or hold < a.from) then stop(false) a = nil end
    local def = M.defs[item]
    if not def then return end
    if not a then
        if hold < waited or (def.can_use and not def.can_use(item)) then return end
        a = { item = item, slot = slot, def = def, from = hold, bite = 0.2 }
        M.active = a
        if def.slow < 1 then
            if engine.set_player_controls then engine.set_player_controls{ sprint = false } end
            tell_world(def.slow)
        end
        if def.on_start then def.on_start(item) end
    end
    local t = hold - a.from
    if def.pose then pose(t) end
    if t >= a.bite and t < def.seconds then
        a.bite = a.bite + def.bite_every
        if def.on_bite then def.on_bite(item, t / def.seconds) end
        if def.crumbs then crumbs(item) end
    end
    if t >= def.seconds then
        waited = hold + 0.05
        if def.on_finish then def.on_finish(item, slot, count) end
        stop(true)
    end
end

function M.register(item, def)
    local d = { seconds = 1.6, slow = 0.2, crumbs = true, pose = true, bite_every = 0.2 }
    for k, v in pairs(def or {}) do d[k] = v end
    M.defs[item] = d
    -- (having a release handler is what makes the engine time the held button)
    if not is_server() and engine.register_item_release then
        engine.register_item_release(item, function() waited = 0 stop(false) end)
    end
end

local ok, events = pcall(require, "events")
if ok and events and events.on then
    if not is_server() then events.on("update", step, { name = "consumables" }) end
    events.on("mod_message", function(e)          -- a guest says they started or stopped
        if e.channel ~= CHANNEL or not authority() then return end
        slow_player(e.player, math.max(0, math.min(1, tonumber(e.data) or 1)))
    end, { name = "consumables" })
end

return M
