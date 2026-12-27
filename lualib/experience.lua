-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- experience.lua - experience points, levels, orbs and the bar. Off until a game calls experience.enable().
--
--   experience.enable{ orb_model = "orb.geo.json", orb_texture = "orb.png", orb_scale = 0.3,   -- without a model, points are given directly
--                      curve = function(level) return points_to_the_next end,  -- default: 2L+7, 5L-38, 9L-158
--                      on_collect = function(player, points) end,
--                      can_collect = function(player) return true end }   -- e.g. not while dead
--   experience.drop(x, y, z, points)          -- orbs that fly to the nearest player (where the world runs)
--   experience.add(player, points)  experience.add_levels(player, n)  experience.set(player, total)  experience.take_levels(player, n) -> true if they had them
--   experience.get(player) -> level, into_level, needed_for_next, total       experience.level_of(total) -> the first three
--   experience.death_drop(player, x, y, z)    -- loses everything; 7 points per level (at most 100) fall as orbs
--   experience.on_change(fn(player, total, level, gained))
--   experience.draw_bar(x, y, width, height, { image =, empty = {u0,v0,u1,v1}, full = {...} })   -- call from render_hud
--
-- A player is a name; nil means "me". Totals are kept where the world runs (saved with it) and each joined player is sent theirs,
-- so get() and draw_bar() work in every player's game; add / set / drop only work where the world runs.

local X = rawget(_G, "experience") or {}
_G.experience = X
X.enabled = X.enabled or false

local ORB = "experience:orb"
local CHANNEL = "experience"
local totals, world = {}, nil            -- player -> total (where the world runs)
local mirror = 0                         -- this player's total, as last heard (joined players)
local listeners = {}
local opts = {}

local function authority() return not engine.is_authority or engine.is_authority() end
local function me() return (engine.get_player_name and engine.get_player_name()) or "player" end
local function who(p) if p == nil or p == "" then return me() end return p end

local function default_curve(level)
    if level < 16 then return 2 * level + 7 end
    if level < 31 then return 5 * level - 38 end
    return 9 * level - 158
end

function X.level_of(total)
    local curve = opts.curve or default_curve
    local level, left = 0, math.max(0, math.floor(total or 0))
    while true do
        local need = math.max(1, math.floor(curve(level)))
        if left < need then return level, left, need end
        left, level = left - need, level + 1
    end
end

local function points_for_level(level)
    local curve, sum = opts.curve or default_curve, 0
    for l = 0, level - 1 do sum = sum + math.max(1, math.floor(curve(l))) end
    return sum
end

local function check_world()
    local w = engine.get_active_world and engine.get_active_world()
    if w ~= world then world, totals, mirror = w, {}, 0 end
end

local function total_of(player)
    check_world()
    if not authority() then return player == me() and mirror or 0 end
    if totals[player] == nil then
        totals[player] = tonumber(engine.get_storage and engine.get_storage("experience:" .. player)) or 0
    end
    return totals[player]
end

local function tell(player, total)
    if player ~= me() and engine.send_to_player then pcall(engine.send_to_player, player, CHANNEL, tostring(total)) end
end

function X.get(player)
    local total = total_of(who(player))
    local level, into, need = X.level_of(total)
    return level, into, need, total
end

function X.set(player, total)
    if not authority() then return false end
    player = who(player)
    local before = total_of(player)
    total = math.max(0, math.floor(tonumber(total) or 0))
    totals[player] = total
    if engine.set_storage then engine.set_storage("experience:" .. player, tostring(total)) end
    tell(player, total)
    local level = X.level_of(total)
    for _, fn in ipairs(listeners) do pcall(fn, player, total, level, total - before) end
    return true
end
function X.add(player, points)
    player = who(player)
    return X.set(player, total_of(player) + (tonumber(points) or 0))
end
-- add (or, below zero, take) whole levels; the part of the way to the next one is kept
function X.add_levels(player, n)
    player = who(player)
    local level, into = X.get(player)
    if not authority() then return false end
    local to = math.max(0, math.min(10000, level + math.floor(tonumber(n) or 0)))
    local need = select(3, X.level_of(points_for_level(to)))
    return X.set(player, points_for_level(to) + math.min(into, need - 1))
end
function X.take_levels(player, n)
    player = who(player)
    local level, into = X.get(player)
    if level < n or not authority() then return false end
    return X.set(player, points_for_level(level - n) + into)
end
function X.on_change(fn) listeners[#listeners + 1] = fn end

-- ---- orbs -----------------------------------------------------------------------------------------------------------
local function collect(player, points)
    X.add(player, points)
    if opts.on_collect then pcall(opts.on_collect, player, points) end
end

function X.drop(x, y, z, points)
    points = math.floor(tonumber(points) or 0)
    if not (X.enabled and authority()) or points <= 0 then return false end
    if not opts.orb_model then
        local name = entities.nearest_player(x, y, z, 16)
        if name then collect(name, points) end
        return true
    end
    local orbs = math.min(6, points)                 -- a few orbs that share the points between them
    for i = 1, orbs do
        local value = points // orbs + (i <= points % orbs and 1 or 0)
        local orb = entities.spawn(ORB, x + (math.random() - 0.5) * 0.4, y + 0.2, z + (math.random() - 0.5) * 0.4)
        if orb then
            orb.data.value, orb.age = value, 0     -- (self.data is saved with the world)
            orb:set_velocity((math.random() - 0.5) * 3, 3 + math.random() * 2, (math.random() - 0.5) * 3)
        end
    end
    return true
end

function X.death_drop(player, x, y, z)
    player = who(player)
    local level = X.get(player)
    X.set(player, 0)
    return X.drop(x, y, z, math.min(100, level * 7))
end

local function orb_step(self, dt)
    self.age = (self.age or 0) + dt
    if self.age > 300 then self:remove() return end
    local x, y, z = self:get_pos()
    local name, px, py, pz, d = entities.nearest_player(x, y, z, 8)
    if not name or (opts.can_collect and not opts.can_collect(name)) then return end
    self:look_at(px, pz)                             -- the flat picture faces whoever it is flying to
    if self.age < 0.6 then return end
    local dx, dy, dz = px - x, py + 0.8 - y, pz - z
    local far = math.sqrt(dx * dx + dy * dy + dz * dz)
    if far < 1.1 then
        local value = tonumber(self.data.value) or 1
        self:remove()
        collect(name, value)
        return
    end
    local speed = 3 + (8 - math.min(8, far)) * 1.2
    self:set_velocity(dx / far * speed, dy / far * speed + 1, dz / far * speed)
end

function X.enable(o)
    opts = o or {}
    if X.enabled then return end
    X.enabled = true
    if opts.orb_model then
        entities.register(ORB, { hitbox = { 0.25, 0.25 }, health = 1000, model = opts.orb_model, texture = opts.orb_texture, scale = opts.orb_scale,
            on_step = orb_step, on_punch = function() return true end })
    end
    local ev = rawget(_G, "events") or require("events")
    ev.on("player_join", function(e) totals[e.player] = nil; tell(e.player, total_of(e.player)) end)
    local previous = on_server_message
    function on_server_message(channel, data, ...)
        if channel == CHANNEL then
            if not authority() then check_world(); mirror = tonumber(data) or 0 end
            return
        end
        if previous then return previous(channel, data, ...) end
    end
end

-- ---- the bar ----------------------------------------------------------------------------------------------------------
function X.draw_bar(x, y, w, h, art)
    if not X.enabled then return end
    local level, into, need = X.get()
    local part = into / need
    if art and art.image then
        local e, f = art.empty, art.full
        ui.draw_image(art.image, x, y, w, h, e[1], e[2], e[3], e[4])
        if part > 0 then ui.draw_image(art.image, x, y, w * part, h, f[1], f[2], f[1] + (f[3] - f[1]) * part, f[4]) end
    else
        ui.draw_rect(x, y, w, h, 0.1, 0.1, 0.1, 0.8)
        ui.draw_rect(x, y, w * part, h, 0.45, 0.9, 0.2, 1)
    end
    if level > 0 and ui.draw_text then
        -- (a text scale: 1 is normal text. art.text_scale makes the number bigger or smaller)
        local text, size = tostring(level), math.max(0.6, h / 12) * (art and art.text_scale or 1)
        local tw = ui.text_width and ui.text_width(text, size) or #text * size * 9
        local tx, ty = x + (w - tw) / 2, y - math.max(2, h * 0.2)          -- (its foot just above the bar)
        for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do ui.draw_text(text, tx + o[1] * 2, ty + o[2] * 2, size, 0, 0, 0, 1) end
        ui.draw_text(text, tx, ty, size, 0.5, 1.0, 0.13, 1)
    end
end

return X
