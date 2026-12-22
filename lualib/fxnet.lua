-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- fxnet.lua - how effects (particles, sounds) travel from a server mod to the players' games.
-- Used by particles_ext.lua and sounds.lua; mods rarely call it directly.
--
--   fxnet.authority()                       -> true where the game rules run (a server, hosting, singleplayer)
--   fxnet.recipients(to, pos, near, dim)    -> { player names }: to = "*" / a name / a list of names (nil = everyone);
--                                              pos + near: only players within `near` blocks; dim: only that dimension
--   fxnet.send(channel, names, message)     -> how many were sent to (message: a table of strings, numbers, booleans)
--   fxnet.listen(channel, fn)               -> fn(message) runs in a player's game for each message from the server
--   fxnet.clean_name(s)                     -> s if it is a safe picture / sound file name, else nil
--   fxnet.num(v, lo, hi, default)           -> v as a finite number between lo and hi
--
-- Everything sent is data (text, numbers, booleans, tables of them); a server never sends code, and the receiving
-- game checks every field (numbers are clamped, names must look like file names).

local M = {}

function M.authority()
    return not engine.is_authority or engine.is_authority()
end

local function codec()
    -- hud.lua's data-only text format (the base mod loads it)
    if type(hud) == "table" and hud.encode and hud.decode then return hud.encode, hud.decode end
    error("fxnet: the hud library is missing", 3)
end

function M.num(v, lo, hi, default)
    if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return default end
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function M.clean_name(s)
    if type(s) ~= "string" or #s == 0 or #s > 128 then return nil end
    if s:find("..", 1, true) or s:sub(1, 1) == "/" or s:sub(1, 1) == "\\" or s:find("[^%w_%-%./:@ ]") then return nil end
    return s
end

function M.recipients(to, pos, near, dim)
    local out = {}
    local players = engine.get_online_players and engine.get_online_players() or {}
    local wanted
    if type(to) == "string" and to ~= "*" then wanted = { [to] = true }
    elseif type(to) == "table" then wanted = {}; for _, n in ipairs(to) do wanted[n] = true end end
    for _, p in ipairs(players) do
        if (not wanted or wanted[p.name]) and (not dim or p.dimension == dim) then
            local ok = true
            if pos and near and near > 0 then
                local dx, dy, dz = (p.x or 0) - pos[1], (p.y or 0) - pos[2], (p.z or 0) - pos[3]
                ok = dx * dx + dy * dy + dz * dz <= near * near
            end
            if ok then out[#out + 1] = p.name end
        end
    end
    return out
end

function M.send(channel, names, msg)
    local encode = codec()
    local text = encode(msg)
    if #text > 8000 then return 0 end
    local n = 0
    for _, name in ipairs(names) do
        if engine.send_to_player and engine.send_to_player(name, channel, text) then n = n + 1 end
    end
    return n
end

local listeners = {}
local hooked = false
function M.listen(channel, fn)
    listeners[channel] = fn
    if hooked then return end
    hooked = true
    local prev = on_server_message
    function on_server_message(ch, data, ...)
        local f = listeners[ch]
        if f then
            local _, decode = codec()
            local msg = decode(data)
            if type(msg) == "table" then
                local ok, err = pcall(f, msg)
                if not ok then print("[fx] " .. tostring(ch) .. ": " .. tostring(err)) end
            end
            return
        end
        if prev then return prev(ch, data, ...) end
    end
end

return M
