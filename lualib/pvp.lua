-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- pvp.lua: the rules for players hitting players, in Lua. The ENGINE only does the hit detection and the checks (they
-- are in the same dimension, within reach, not faster than engine.set_pvp{ min_interval }) and then calls your
-- on_player_hit(attacker, victim, info). What happens next is up to the game; this library is a ready-made answer
-- (Minecraft-like) that a game can use as it is, or change piece by piece, or replace.
--
--   local pvp = require("pvp")
--   pvp.install()                                       -- defines on_player_hit (chained) with the rules below
--
--   pvp.enabled = true                                  -- false: nobody can hurt anybody
--   pvp.damage = 1                                      -- a hit with an empty hand or an item with no value of its own
--   pvp.set_damage("sword_iron", 6)                     -- damage of a held item (or pvp.set_damage{ sword_iron = 6, ... })
--   pvp.knockback = 5                                   -- how hard they are pushed away (0 = not at all)
--   pvp.protect_creative = true                         -- hitting a player in creative mode does nothing
--   pvp.filter(function(attacker, victim, info) return false end)     -- veto: return false (or false, "why") to cancel
--   pvp.modify(function(hit, attacker, victim, info) hit.damage = hit.damage * 2 end)    -- change damage / knockback / reason
--   pvp.on_hurt(function(attacker, victim, hit) ... end)             -- after the damage was dealt (kill feed, scores...)
--   pvp.hit(attacker, victim, item)                     -- do the whole thing by hand (a mod's own weapon, a ranged hit)
--
-- info (what the engine gives on_player_hit): item, distance, dimension, attacker_pos {x,y,z}, victim_pos {x,y,z}.
local pvp = {
    enabled = true,
    damage = 1,
    knockback = 5,
    protect_creative = true,
}
local damages, filters, modifiers, hurts = {}, {}, {}, {}

function pvp.set_damage(item, amount)
    if type(item) == "table" then for k, v in pairs(item) do damages[k] = v end
    else damages[item] = amount end
end
function pvp.get_damage(item) return damages[item] or pvp.damage end
function pvp.filter(fn) filters[#filters + 1] = fn end
function pvp.modify(fn) modifiers[#modifiers + 1] = fn end
function pvp.on_hurt(fn) hurts[#hurts + 1] = fn end

-- Does the whole hit: checks, damage, knockback. Returns true when the victim was hurt.
function pvp.hit(attacker, victim, item, info)
    info = info or {}
    info.item = info.item or item or ""
    if not pvp.enabled then return false end
    if pvp.protect_creative and engine.get_player_mode and engine.get_player_mode(victim) == "creative" then return false end
    for _, fn in ipairs(filters) do
        local ok, keep = pcall(fn, attacker, victim, info)
        if ok and keep == false then return false end
    end
    local hit = { damage = pvp.get_damage(info.item), knockback = pvp.knockback, reason = "was slain by " .. attacker }
    for _, fn in ipairs(modifiers) do pcall(fn, hit, attacker, victim, info) end
    if hit.damage and hit.damage > 0 then engine.damage_player(victim, hit.damage, hit.reason) end
    local a, v = info.attacker_pos, info.victim_pos
    if hit.knockback and hit.knockback > 0 and a and v then
        local dx, dz = v.x - a.x, v.z - a.z
        local len = math.sqrt(dx * dx + dz * dz)
        if len > 0.001 then
            dx, dz = dx / len, dz / len
            engine.push_player(victim, dx * hit.knockback * 0.5, hit.knockback * 0.06, dz * hit.knockback * 0.5)
        end
    end
    for _, fn in ipairs(hurts) do pcall(fn, attacker, victim, hit) end
    return true
end

-- Makes on_player_hit use these rules (another mod's on_player_hit still runs first: it can veto with false)
function pvp.install()
    local previous = on_player_hit
    function on_player_hit(attacker, victim, info)
        if previous and previous(attacker, victim, info) == false then return false end
        pvp.hit(attacker, victim, info.item, info)
    end
    _G.on_player_hit = on_player_hit
end

return pvp
