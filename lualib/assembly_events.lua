-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- assembly_events.lua - what happens to assemblies, as ordinary events a game listens to.
--   require("assembly_events").enable()          once, where the world runs (safe to call twice)
--   events.on("assembly:created", function(e) ... end)   e.id, e.assembly (the handle)
--   events.on("assembly:removed", ...)   events.on("assembly:docked", ...)   (docked: it was set down into the world; removed follows)
--   events.on("assembly:blocked", function(e) ... end)   e.axis "x"|"y"|"z": it stopped against something (a game: damage, a crash sound, a landing)
-- Nothing here decides anything: it only tells. (The engine keeps the list; assembly.poll() is the raw form.)

local M = {}
local enabled = false

local DESCRIBE = {
    created = "an assembly was made (assembly.lift / create)", removed = "an assembly is gone (removed or docked)",
    docked = "an assembly was set down into the world", blocked = "an assembly stopped against something (axis x, y or z)",
}

function M.enable()
    if enabled then return end
    enabled = true
    for kind, text in pairs(DESCRIBE) do
        pcall(events.register, "assembly:" .. kind, { description = text, fields = { id = "its id", assembly = "the assembly (nil once removed)", axis = "blocked: x, y or z" } })
    end
    events.on("update", function()
        if not (engine.is_authority and engine.is_authority()) or not assembly or not assembly.poll then return end
        for _, ev in ipairs(assembly.poll()) do
            ev.assembly = assembly.get(ev.id)
            events.emit("assembly:" .. ev.kind, ev)
        end
    end)
end

return M
