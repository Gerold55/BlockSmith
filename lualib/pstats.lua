-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
--
-- pstats: a player's hunger kept by the server (opt-in: pstats.enable(), after pinv.enable()). Eating takes the food out of the
-- player's server-held inventory (lualib/pinv.lua), so food cannot be duplicated and a joined player's hunger survives a restart.
--
--   pstats.enable()                              pstats.enabled()
--   pstats.register_food(item, food, saturation) -- food 2 = one drumstick; right-click eats it (server side)
--   pstats.get(name) -> { food, saturation, exhaustion, hp, dead } (a copy) or nil
--   pstats.feed(name, food, saturation) -> true if it was taken       pstats.exhaust(name, amount)
--   pstats.set(name, food, saturation)           pstats.on_change(fn(name, food, saturation))
--   pstats.max_food (20)
-- Hunger drains as in Minecraft: exhaustion collects (0.005 per block broken, more with pstats.exhaust) and at 4 it costs 1 saturation, or 1 food
-- once the saturation is gone. Health, damage and starvation are not here yet: the survival mod still owns them.
-- If the game has a `survival` mod, its survival.register_food calls are picked up too (the mod itself is not changed).
-- The player's game gets the numbers as pstats.mirror = { food, saturation } (channel pstats:snap) and pstats.on_snapshot(fn).
-- Test: tests/pstats_test.lua. Docs: docs/guides/pstats.md.

local pstats = rawget(_G, "pstats") or {}
_G.pstats = pstats
pstats.max_food = 20
pstats.max_hp = 20
pstats.keep_inventory = true      -- false: everything falls where they die
pstats.starve_to = 1             -- starving stops here (0 = can starve to death)
pstats.fall_safe = 3             -- blocks one can fall without harm
pstats.fall_damage = true        -- the server watches how far a player falls (approximate: it sees positions, not the ground)
pstats.hud_icons = nil            -- { heart_full = "heart_full.png" | { names }, heart_half, heart_empty, hunger_full, hunger_half, hunger_empty }: pictures the players' HUD uses
pstats.spawn_provider = nil      -- function(name) -> x, y, z where they come back (nil: the world's spawn / where they are)

local on = false
local states, foods, change_cbs, snap_cbs, dirty, saving = {}, {}, {}, {}, {}, {}
local function is_server() return not engine or not engine.is_authority or engine.is_authority() end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

function pstats.enabled() return on end
function pstats.on_change(fn) change_cbs[#change_cbs + 1] = fn end
function pstats.on_snapshot(fn) snap_cbs[#snap_cbs + 1] = fn end

local function fresh() return { food = pstats.max_food, saturation = 5, exhaustion = 0, hp = pstats.max_hp, dead = false, inv_t = 0, regen_t = 0, starve_t = 0, fall = 0, last_y = nil, last_x = nil, last_z = nil } end

local function send(name, text)
    if engine and engine.send_to_player then pcall(engine.send_to_player, name, "pstats:snap", text) end
end
function pstats.set_hud_icons(t) pstats.hud_icons = t end
local function icons_text()
    local out = {}
    for k, v in pairs(pstats.hud_icons or {}) do
        local names = type(v) == "table" and table.concat(v, ",") or tostring(v)
        out[#out + 1] = k .. "=" .. names
    end
    table.sort(out)
    return table.concat(out, ";")
end
local function snap_text(s) return string.format("%.2f|%.2f|%.2f|%d", s.food, s.saturation, s.hp, s.dead and 1 or 0) end

local function changed(name)
    dirty[name] = true; saving[name] = true
    local s = states[name]
    for _, fn in ipairs(change_cbs) do pcall(fn, name, s.food, s.saturation) end
end

function pstats.get(name)
    local s = states[name]
    if not s then return nil end
    return { food = s.food, saturation = s.saturation, exhaustion = s.exhaustion, hp = s.hp, dead = s.dead }
end

function pstats.set(name, food, saturation)
    local s = states[name]; if not s then return false end
    s.food = clamp(tonumber(food) or s.food, 0, pstats.max_food)
    s.saturation = clamp(tonumber(saturation) or s.saturation, 0, s.food)
    changed(name)
    return true
end

function pstats.feed(name, food, saturation)
    local s = states[name]; if not s then return false end
    if s.food >= pstats.max_food then return false end
    s.food = clamp(s.food + (food or 0), 0, pstats.max_food)
    s.saturation = clamp(s.saturation + (saturation or 0), 0, s.food)
    changed(name)
    return true
end

function pstats.exhaust(name, amount)
    local s = states[name]; if not s or not amount or amount <= 0 then return end
    s.exhaustion = s.exhaustion + amount
    local moved = false
    while s.exhaustion >= 4 do
        s.exhaustion = s.exhaustion - 4
        if s.saturation > 0 then s.saturation = math.max(0, s.saturation - 1) else s.food = math.max(0, s.food - 1) end
        moved = true
    end
    if moved then changed(name) end
end

local function managed_mode(name)
    local mode = engine and engine.get_player_mode and engine.get_player_mode(name)
    return mode ~= "creative" and mode ~= "spectator"
end

function pstats.register_food(item, food, saturation)
    if food == nil then foods[item] = nil; if rawget(_G, "pinv") and pinv.unregister_use then pinv.unregister_use(item) end return end
    saturation = saturation or food * 0.6
    foods[item] = { food = food, saturation = saturation }
    if rawget(_G, "pinv") and pinv.register_use then
        pinv.register_use(item, function(player, pointed)
            local f = foods[item]
            if not f or not on or not managed_mode(player) then return false end
            local s = states[player]
            if not s then return false end
            if s.food >= pstats.max_food then return true end                   -- full: cannot eat (like Minecraft)
            local inv = pinv.get(player)
            if not inv then return false end
            local held = inv:held()
            if not held or held.name ~= item then return false end
            if not pstats.feed(player, f.food, f.saturation) then return true end
            inv.m:set("h" .. inv:active(), held.count > 1 and { name = held.name, count = held.count - 1, meta = held.meta } or nil)
            return true
        end)
    end
end
function pstats.is_food(item) return foods[item] ~= nil end

-- Storage ---------------------------------------------------------------------------------------------------------
local function save(name)
    local s = states[name]
    if s and engine and engine.set_storage then
        engine.set_storage("pstats:" .. name, string.format("%.2f|%.2f|%.3f|%.2f|%d", s.food, s.saturation, s.exhaustion, s.hp, s.dead and 1 or 0))
    end
end
local function load_player(name)
    local s = fresh()
    local text = engine and engine.get_storage and engine.get_storage("pstats:" .. name)
    if type(text) == "string" then
        local f, sa, ex, hp, dead = text:match("^([%d%.]+)|([%d%.]+)|([%d%.]+)|?([%d%.]*)|?(%d?)")
        if f then s.food, s.saturation, s.exhaustion = clamp(tonumber(f), 0, pstats.max_food), tonumber(sa), tonumber(ex) end
        if hp and hp ~= "" then s.hp = clamp(tonumber(hp), 0, pstats.max_hp) end
        s.dead = dead == "1"
        s.saturation = clamp(s.saturation, 0, s.food)
    end
    states[name] = s
    send(name, snap_text(s))
    if pstats.hud_icons and engine and engine.send_to_player then pcall(engine.send_to_player, name, "pstats:icons", icons_text()) end
end
pstats._load = load_player


-- Health --------------------------------------------------------------------------------------------------------------
local function emit(name, e) local ev = rawget(_G, "events"); if ev and ev.emit then e.player = name; pcall(ev.emit, e.event, e) end end
function pstats._managed(name) return on and is_server() and states[name] ~= nil end
pstats.damage_modifier = nil          -- function(name, amount, reason) -> amount (armour, resistance ...); return 0 to cancel
local death_cbs, respawn_cbs = {}, {}
function pstats.on_death(fn) death_cbs[#death_cbs + 1] = fn end
function pstats.on_respawn(fn) respawn_cbs[#respawn_cbs + 1] = fn end

local function die(name, reason)
    local s = states[name]
    s.hp, s.dead = 0, true
    local info = engine and engine.get_player_info and engine.get_player_info(name)
    local inv = rawget(_G, "pinv") and pinv.get(name)
    if inv and not pstats.keep_inventory and pinv.drop_all then pinv.drop_all(name) end
    if engine and engine.send_to_player then pcall(engine.send_to_player, name, "pstats:died", tostring(reason or "")) end
    for _, fn in ipairs(death_cbs) do pcall(fn, name, reason) end
    emit(name, { event = "player_died", reason = reason or "", x = info and info.x, y = info and info.y, z = info and info.z })
    changed(name)
end

function pstats.damage(name, amount, reason)
    local s = states[name]
    if not s or s.dead or not managed_mode(name) then return false end
    amount = tonumber(amount) or 0
    if amount <= 0 or s.inv_t > 0 then return false end
    if pstats.damage_modifier then
        local ok, a = pcall(pstats.damage_modifier, name, amount, reason)
        if ok and type(a) == "number" then amount = a end
        if amount <= 0 then return false end
    end
    local before = s.hp
    s.hp = math.max(0, s.hp - amount)
    s.inv_t = 0.5                                              -- Minecraft's half second after a hit
    pstats.exhaust(name, 0.1)
    emit(name, { event = "player_hpchange", change = s.hp - before, hp = s.hp, reason = reason or "" })
    if s.hp <= 0 then die(name, reason) else changed(name) end
    return true
end
pstats._hurt = pstats.damage

function pstats.heal(name, amount)
    local s = states[name]
    if not s or s.dead then return false end
    local before = s.hp
    s.hp = clamp(s.hp + (tonumber(amount) or 0), 0, pstats.max_hp)
    if s.hp ~= before then
        emit(name, { event = "player_hpchange", change = s.hp - before, hp = s.hp, reason = "heal" })
        changed(name)
    end
    return s.hp ~= before
end

function pstats.kill(name, reason)
    local s = states[name]
    if not s or s.dead or not managed_mode(name) then return false end
    die(name, reason or "was killed")
    return true
end

function pstats.respawn(name)
    local s = states[name]
    if not s or not s.dead then return false end
    local fresh_s = fresh()
    for k, v in pairs(fresh_s) do s[k] = v end
    s.inv_t = 1                                                -- a moment's grace
    local x, y, z
    if pstats.spawn_provider then local ok, a, b, c = pcall(pstats.spawn_provider, name); if ok then x, y, z = a, b, c end end
    if not x and engine and engine.get_world_spawn then local ok, a, b, c = pcall(engine.get_world_spawn); if ok and type(a) == "number" then x, y, z = a, b, c end end
    if x and engine and engine.teleport_player then pcall(engine.teleport_player, name, x, y, z) end
    for _, fn in ipairs(respawn_cbs) do pcall(fn, name) end
    emit(name, { event = "player_respawned", x = x, y = y, z = z })
    changed(name)
    return true
end

-- every tick: invulnerability, regeneration, starvation, falling
local function tick_player(name, s, dt)
    s.inv_t = math.max(0, s.inv_t - dt)
    if s.dead or not managed_mode(name) then return end
    if s.food >= 18 and s.hp < pstats.max_hp then
        local every = (s.food >= pstats.max_food and s.saturation > 0) and 0.5 or 4
        s.regen_t = s.regen_t + dt
        if s.regen_t >= every then s.regen_t = 0; pstats.heal(name, 1); pstats.exhaust(name, 6) end
    else s.regen_t = 0 end
    if s.food <= 0 then
        s.starve_t = s.starve_t + dt
        if s.starve_t >= 4 then
            s.starve_t = 0
            if s.hp > pstats.starve_to then pstats.damage(name, 1, "starved") end
        end
    else s.starve_t = 0 end
    if pstats.fall_damage and engine and engine.get_player_info then
        local info = engine.get_player_info(name)
        if info and type(info.y) == "number" then
            if s.last_y then
                local dy = info.y - s.last_y
                local dxz = math.abs(info.x - (s.last_x or info.x)) + math.abs(info.z - (s.last_z or info.z))
                if dy < -6 or dy > 6 or dxz > 12 then s.fall = 0                    -- placed somewhere: not a fall
                elseif dy < -0.02 then s.fall = s.fall + (-dy)
                elseif s.fall > 0 then
                    local dist = s.fall; s.fall = 0
                    local fluid = false
                    if engine.get_block then
                        local ok, b = pcall(engine.get_block, math.floor(info.x), math.floor(info.y), math.floor(info.z))
                        if ok and type(b) == "string" and (b:find("water") or b:find("lava")) then fluid = true end
                    end
                    if dist > pstats.fall_safe and not fluid then pstats.damage(name, math.ceil(dist - pstats.fall_safe), "fell from a high place") end
                end
            end
            s.last_y, s.last_x, s.last_z = info.y, info.x, info.z
        end
    end
end
pstats._tick_player = tick_player

-- the player's game asks to come back
local prev_msg = _G.on_mod_message
_G.on_mod_message = function(name, channel, data, ...)
    if channel == "pstats:respawn" then if on and is_server() then pstats.respawn(name) end return end
    if prev_msg then return prev_msg(name, channel, data, ...) end
end

function pstats.enable() on = true; return true end

-- The player's game ---------------------------------------------------------------------------------------------------
local function apply_icons(text)
    local ok, hud = pcall(require, "pstats_hud")
    if not ok or type(hud) ~= "table" then return end
    local icons = {}
    for pair in tostring(text):gmatch("[^;]+") do
        local k, v = pair:match("^([%w_]+)=(.*)$")
        if k then
            local list = {}
            for n in v:gmatch("[^,]+") do list[#list + 1] = n end
            icons[k] = #list == 1 and list[1] or list
        end
    end
    hud.icons = icons
end
pstats._apply_icons = apply_icons

local function apply_snapshot(text)
    local f, s, hp, dead = tostring(text):match("^([%d%.%-]+)|([%d%.%-]+)|?([%d%.%-]*)|?(%d?)")
    if not f then return end
    pstats.mirror = { food = tonumber(f), saturation = tonumber(s), hp = tonumber(hp) or pstats.max_hp, dead = dead == "1" }
    if not rawget(_G, "survival") then pcall(require, "pstats_hud") end        -- (the HUD, unless the game draws its own)
    for _, fn in ipairs(snap_cbs) do pcall(fn, pstats.mirror.food, pstats.mirror.saturation, pstats.mirror.hp, pstats.mirror.dead) end
end
pstats._apply_snapshot = apply_snapshot

-- Picking up the survival mod's foods, without changing it: `survival` appears as a global while mods load; when it does, its
-- register_food is wrapped so every food it registers is also known here. (Only when _G has no metatable of its own.)
local function wrap_survival(sv)
    if type(sv) ~= "table" or sv._pstats_wrapped then return end
    sv._pstats_wrapped = true
    local orig = sv.register_food
    sv.register_food = function(item, food, saturation, ...)
        if orig then orig(item, food, saturation, ...) end
        pstats.register_food(item, food, saturation)
    end
end
pstats._wrap_survival = wrap_survival
if not pstats._installed then
    pstats._installed = true
    local mt = getmetatable(_G)
    if rawget(_G, "survival") then
        wrap_survival(survival)
    elseif not mt then
        setmetatable(_G, { __newindex = function(t, k, v)
            rawset(t, k, v)
            if k == "survival" then
                setmetatable(t, nil)
                -- the table is filled in right after it is assigned: wrap on first use of register_food
                local ok = pcall(function()
                    local proxy = v
                    local pending = true
                    local meta = getmetatable(proxy)
                    if type(proxy) == "table" and not meta then
                        setmetatable(proxy, { __newindex = function(tt, kk, vv)
                            rawset(tt, kk, vv)
                            if kk == "register_food" then
                                setmetatable(tt, nil)
                                wrap_survival(tt)
                            end
                        end })
                    end
                end)
            end
        end })
    end

    local prev_msg = _G.on_server_message
    _G.on_server_message = function(channel, data, ...)
        if channel == "pstats:snap" then pcall(apply_snapshot, data); return end
        if channel == "pstats:icons" then pcall(apply_icons, data); return end
        if channel == "pstats:died" then
            local ok, hud = pcall(require, "pstats_hud"); if ok and type(hud) == "table" then hud.reason = tostring(data) end
            return
        end
        if prev_msg then return prev_msg(channel, data, ...) end
    end
    local ev = rawget(_G, "events")
    if ev and ev.on then
        ev.on("player_join", function(e) if on and is_server() then load_player(e.player) end end)
        ev.on("player_leave", function(e) if on and is_server() then save(e.player); states[e.player] = nil; dirty[e.player] = nil; saving[e.player] = nil end end)
        ev.on("block_broken", function(e) if on and is_server() and states[e.player] and managed_mode(e.player) then pstats.exhaust(e.player, 0.005) end end)
        ev.on("server_stop", function() if on and is_server() then for n in pairs(states) do save(n) end end end)
        local clock = 0
        ev.on("update", function(e)
            if not (on and is_server()) then return end
            local dt = type(e) == "table" and e.dt or 0.05
            for n, st in pairs(states) do tick_player(n, st, dt) end
            clock = clock + dt
            if clock >= 0.25 then
                clock = 0
                for n in pairs(dirty) do if states[n] then send(n, snap_text(states[n])) end; dirty[n] = nil end
            end
            if pstats._save_clock == nil then pstats._save_clock = 0 end
            pstats._save_clock = pstats._save_clock + (type(e) == "table" and e.dt or 0.05)
            if pstats._save_clock >= 2 then pstats._save_clock = 0; for n in pairs(saving) do save(n); saving[n] = nil end end
        end)
    end
end

return pstats
