-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- setblock.lua - a flag on engine.set_block and engine.set_block_meta: change a block WITHOUT telling the neighbours.
--
--   engine.set_block(x, y, z, "stone", { update = false })              nobody is notified (no on_neighbor_change / events)
--   engine.set_block_meta(x, y, z, "lever", 1, { update = false })
--   engine.set_block(x, y, z, "stone", { update = true })               the default: same as leaving the flag out
--
-- It is the one-call form of engine.without_updates(function() ... end), which stays the way to do many edits at once:
--   engine.without_updates(function() for x = 1, 100 do engine.set_block(x, 5, 5, "stone") end end)
-- The flag only silences the block update queue (neighbour callbacks, on_state_change, the block_changed event); the world still
-- lights, meshes and saves the change. Where the engine has no update queue (the world generators' own Lua states) the flag is ignored.

--   engine.set_block(x, y, z, "stone", { emit = true })                also fires the "block_placed" event (player = nil: a mod did it)
--   engine.set_meta(x, y, z, meta [, flags])                           change only the meta: no need to repeat the block's name
--   engine.update_around(x, y, z [, radius])                           wake the neighbours; radius 2 also reaches through the solid ones
--
local setblock = {}
setblock.version = 1

local wrappers = rawget(_G, "__setblock_wrappers") or setmetatable({}, { __mode = "k" })     -- our own wrappers (kept across a reload of this file)
rawset(_G, "__setblock_wrappers", wrappers)
local function wrap(name)
    local raw = engine[name]
    if type(raw) ~= "function" or wrappers[raw] then return end
    local arity = name == "set_block_meta" and 5 or 4
    local f
    f = function(...)
        local n = select("#", ...)
        local flags = n > arity and select(arity + 1, ...) or nil
        local res
        if type(flags) == "table" and flags.update == false and engine.without_updates then
            local args = { ... }
            res = engine.without_updates(function() return raw(table.unpack(args, 1, arity)) end)
        else
            res = raw(...)
        end
        if type(flags) == "table" and flags.emit and rawget(_G, "events") then
            local x, y, z = ...
            local block = select(4, ...)
            events.emit("block_placed", { x = x, y = y, z = z, pos = { x = x, y = y, z = z }, block = block })
        end
        return res
    end
    wrappers[f] = true
    engine[name] = f
end

wrap("set_block")
wrap("set_block_meta")

-- engine.set_meta(x, y, z, meta [, flags]): the meta of the block that is already there
function engine.set_meta(x, y, z, meta, flags)
    local name = engine.get_block_name(x, y, z)
    if not name or name == "air" or name == "" then return false end
    return engine.set_block_meta(x, y, z, name, meta, flags)
end

-- engine.update_around(x, y, z [, radius]): radius 1 (default) = engine.update_neighbors; radius 2 also wakes the neighbours of
-- every SOLID neighbour (what a lever on a block needs to reach a torch on the far side of that block)
function engine.update_around(x, y, z, radius)
    engine.update_neighbors(x, y, z)
    if (radius or 1) < 2 then return end
    for _, d in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do
        local nx, ny, nz = x + d[1], y + d[2], z + d[3]
        if engine.is_opaque and engine.is_opaque(nx, ny, nz) then engine.update_neighbors(nx, ny, nz) end
    end
end

_G.setblock = setblock
return setblock
