-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- players.lua - player objects: one handle per player, instead of passing names around.
--
--   local players = require("players")           (the base mod also puts it in the global `players`)
--   local p = players.get("Gerold")              -- nil when nobody has that name online
--   p.name                                       -- "Gerold"
--   p:pos() -> x, y, z      p:position() -> { x=, y=, z= }      p:look() -> { x=, y=, z= } (where the head points)
--   p:dimension()   p:mode() ("survival"/"creative"/...)   p:is_operator()   p:is_online()
--   p:message("text")       p:kick("why")          p:teleport(x, y, z)
--   players.list() -> every online player object          players.names() -> { "Gerold", ... }
--   players.each(function(p) ... end)
--
-- In events the object is e.who:   events.on("block_broken", function(e) e.who:message("you broke " .. e.block) end)
-- (e.player stays the plain name, as before). Handles are cheap and always ask the engine, so they never go stale: p:pos() is
-- where the player is NOW. On a joined game (no server API) get/list return nil/{} - the server is the one that knows its players.
--
-- Everything comes from the server API (engine.get_online_players, get_player_info, message_player, kick_player...); a function the
-- engine lacks returns nil instead of failing.

local players = {}
local P = {}
P.__index = P
local cache = setmetatable({}, { __mode = "v" })

local function info(name) return engine.get_player_info and engine.get_player_info(name) or nil end

function P:is_online() return info(self.name) ~= nil end
function P:pos() local i = info(self.name); if i then return i.x, i.y, i.z end end
function P:position() local i = info(self.name); if i then return { x = i.x, y = i.y, z = i.z } end end
function P:look()
    local i = info(self.name)
    if i then return i.look and { x = i.look.x, y = i.look.y, z = i.look.z } or nil end
end
function P:dimension() return engine.get_player_dimension and engine.get_player_dimension(self.name) or nil end
function P:mode() return engine.get_player_mode and engine.get_player_mode(self.name) or nil end
function P:is_operator() return engine.is_player_operator and engine.is_player_operator(self.name) or false end
function P:message(text) if engine.message_player then engine.message_player(self.name, tostring(text)) end end
function P:kick(reason) if engine.kick_player then return engine.kick_player(self.name, reason or "") end end
function P:teleport(x, y, z) if engine.teleport_player then return engine.teleport_player(self.name, x, y, z) end end
P.__tostring = function(self) return "player(" .. self.name .. ")" end
P.__eq = function(a, b) return a.name == b.name end

function players.get(name)
    if type(name) ~= "string" or name == "" then return nil end
    if not info(name) then return nil end
    local p = cache[name]
    if not p then p = setmetatable({ name = name }, P); cache[name] = p end
    return p
end

function players.names()
    local out = {}
    for _, p in ipairs((engine.get_online_players and engine.get_online_players()) or {}) do out[#out + 1] = p.name end
    return out
end

function players.list()
    local out = {}
    for _, n in ipairs(players.names()) do out[#out + 1] = players.get(n) or setmetatable({ name = n }, P) end
    return out
end

function players.each(fn) for _, p in ipairs(players.list()) do fn(p) end end

_G.players = players
return players
