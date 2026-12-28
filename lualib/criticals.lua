-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- criticals.lua - critical hits: hitting a mob while falling hurts more. Off until a game calls criticals.enable().
--
--   criticals.enable{ multiplier = 1.5, particle = "mymod:crit", on_critical = function(player, mob_id, damage) end }
--       call it after the game has set its weapons (it wraps entities.get_attack_damage)
--   criticals.falling(player) -> true while that player is falling through the air (where the world runs)
--
-- Falling means: the feet are going down, with nothing solid just under them, and not in water or on a ladder. Flying does not count.

local C = rawget(_G, "criticals") or {}
_G.criticals = C

local opts = {}
local seen = {}          -- player -> { y, fell = seconds since it was last going down }

local function open(x, y, z)
    local n = engine.get_block_name(math.floor(x), math.floor(y), math.floor(z))
    return n == "air"
end

local function watch(dt)
    if engine.is_authority and not engine.is_authority() then return end
    for _, p in ipairs(entities.get_players() or {}) do
        local s = seen[p.name] or { y = p.y, fell = 9 }
        seen[p.name] = s
        if p.y < s.y - 0.005 then s.fell = 0 elseif p.y > s.y + 0.005 then s.fell = 9 else s.fell = s.fell + dt end
        s.y, s.x, s.z = p.y, p.x, p.z
    end
end

function C.falling(player)
    local s = seen[player]
    if not s or s.fell > 0.15 or not s.x then return false end
    local mine = engine.get_player_name and player == engine.get_player_name() and engine.get_player_state and engine.get_player_state()
    if mine and (mine.on_ground or mine.flying or mine.feet_fluid) then return false end
    local at = engine.get_block_name(math.floor(s.x), math.floor(s.y + 0.1), math.floor(s.z))
    return at ~= "ladder" and at ~= "water" and at ~= "lava" and open(s.x, s.y - 0.15, s.z)
end

function C.enable(o)
    opts = o or {}
    if C.enabled then return end
    C.enabled = true
    local ev = rawget(_G, "events") or require("events")
    ev.on("update", function(e) watch(e.dt or 0) end)
    local previous = entities.get_attack_damage
    function entities.get_attack_damage(item, player, id, ...)
        local damage = previous(item, player, id, ...)
        local charge = ...                              -- (engine.set_attack_speed: a half-recovered swing can't crit)
        if type(damage) ~= "number" or not id or (charge or 1) < 0.9 or not C.falling(player) then return damage end
        damage = damage * (opts.multiplier or 1.5)
        local mob = entities.get(id)
        if mob then
            local x, y, z = mob:get_pos()
            if opts.particle and particles and particles.emit then pcall(particles.emit, opts.particle, { pos = { x, y + 1.0, z } }) end
            if opts.on_critical then pcall(opts.on_critical, player, id, damage) end
        end
        return damage
    end
end

return C
