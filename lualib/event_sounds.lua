-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- event_sounds.lua - play a sound event when something happens (a block is placed or broken, a creature is hurt or dies,
-- ...), on the server side, for every player who is near.
--
-- Why. A sound played by a game mod in the player's own game is only heard by that player, and not at all by someone who
-- joined a server. This listens to the events where the game rules run (singleplayer, a host, a dedicated server) and plays
-- through `sounds.play`, which sends the sound to everyone within hearing distance. Singleplayer and multiplayer share one path.
--
--   event_sounds.bind("mymod:creature_hurt", {
--       event = "entity_hurt",                -- any events.lua event (block_placed, block_broken, entity_hurt, entity_died, ...)
--       sound = "mymod:hurt",                 -- a sounds.register name (or a function(e) returning one, or nil for none)
--       kind = "cow",                         -- optional filters: kind (entity type, plain text), block (block name, plain text)
--       block = "chest",
--       when = function(e) return true end,   -- optional own test
--       chance = 1,                           -- 0..1, how often
--       gain = 1, pitch = nil,                -- passed on to sounds.play (pitch nil = the sound event's own range)
--       cooldown = 0.1,                       -- seconds before the same binding can play again (stops spam)
--   })
--   event_sounds.unbind(id) / event_sounds.list() / event_sounds.position(e) -> x, y, z (where the sound comes from)
--
-- Bindings are checked in the order they were made; every matching binding plays (give two bindings the same `group` and the
-- first one wins: event_sounds.bind(id, { group = "hurt", ... })).

local events = rawget(_G, "events") or require("events")
local E = rawget(_G, "event_sounds") or {}
event_sounds = E

local bindings, order, listening, clock = {}, {}, {}, 0
local function authority() return not engine.is_authority or engine.is_authority() end

-- Where did it happen? Events carry x,y,z (blocks sit on a whole number: use the middle), or the id of a creature.
function E.position(e)
    if type(e.x) == "number" and type(e.y) == "number" and type(e.z) == "number" then
        if e.block ~= nil then return e.x + 0.5, e.y + 0.5, e.z + 0.5 end
        return e.x, e.y, e.z
    end
    if e.id ~= nil and entities and entities.get then
        local ok, ent = pcall(entities.get, e.id)
        if ok and type(ent) == "table" then
            local p = ent.pos or ent
            if type(p) == "table" then
                local x, y, z = p.x or p[1], p.y or p[2], p.z or p[3]
                if type(x) == "number" and type(y) == "number" and type(z) == "number" then return x, y, z end
            end
        end
    end
end

local function matches(b, e)
    if b.kind and not tostring(e.kind or e.type or ""):find(b.kind, 1, true) then return false end
    if b.block and not tostring(e.block or ""):find(b.block, 1, true) then return false end
    if b.when then
        local ok, res = pcall(b.when, e)
        if not ok or not res then return false end
    end
    if b.chance and b.chance < 1 and math.random() > b.chance then return false end
    return true
end

local function handle(e)
    if not authority() or not (sounds and sounds.play) then return end
    local played = {}
    for _, id in ipairs(order) do
        local b = bindings[id]
        if b and b.event == e.event and not (b.group and played[b.group]) and matches(b, e) and (b.next or 0) <= clock then
            local name = b.sound
            if type(name) == "function" then local ok, r = pcall(name, e); name = ok and r or nil end
            local x, y, z = E.position(e)
            if name and x and sounds.has(name) then
                b.next = clock + (b.cooldown or 0)
                if b.group then played[b.group] = true end
                sounds.play(name, { pos = { x, y, z }, gain = b.gain, pitch = b.pitch })
            end
        end
    end
end

local function listen(event)
    if listening[event] then return end
    listening[event] = events.on(event, handle)
end

function E.bind(id, def)
    if type(id) ~= "string" or type(def) ~= "table" or type(def.event) ~= "string" then
        error("event_sounds.bind(id, { event = \"entity_died\", sound = \"mymod:sound\" })", 2)
    end
    if def.sound == nil then error("event_sounds.bind '" .. id .. "': give it sound = a sounds.register name", 2) end
    local b = {}
    for k, v in pairs(def) do b[k] = v end
    if not bindings[id] then order[#order + 1] = id end
    bindings[id] = b
    listen(def.event)
    return b
end

function E.unbind(id)
    if not bindings[id] then return false end
    bindings[id] = nil
    for i, v in ipairs(order) do if v == id then table.remove(order, i) break end end
    return true
end

function E.list() local out = {} for _, id in ipairs(order) do out[#out + 1] = id end return out end

events.on("update", function(e) clock = clock + (e.dt or 0) end)

return E
