-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- playerdata.lua - what a player owns, kept by the server between visits.
--
-- Inventories, health and hunger live in each player's own game. On a server that used to mean they vanished when you left: mod storage is
-- memory-only for a joined game. This library keeps them where the world is kept, the way Minecraft keeps playerdata on the server:
--
--   local playerdata = require("playerdata")
--   playerdata.register("mymod:pouch", {
--       save  = function() return playerdata.encode{ coins = tostring(coins), hat = hat_name } end,   -- text (or nil: nothing to keep)
--       load  = function(text) local t = playerdata.decode(text); coins = tonumber(t.coins) or 0 end,    -- what the server kept
--       ready = function() return my_mod_started end,       -- optional: false until your mod could take the data
--   })
--
--   * JOINED GAME   once every registered piece is ready the game says hello to the server, the server sends back what it kept for this
--                   player (load(text) for each piece it has), and from then on the game sends any piece that changed (checked every
--                   2 seconds, and at once with playerdata.touch(id)). A player with nothing kept yet just keeps what they have.
--   * THE WORLD'S SIDE   (dedicated server, or a LAN host's game for its guests) stores the text per player with the world
--                   (engine.set_storage "playerdata:<name>:<id>"), so it survives restarts and works for every game that joins.
--   * SINGLEPLAYER / THE HOST'S OWN GAME   nothing to do: those games save their own storage with the world.
--
-- Limits: a piece is up to 64 KB, a player has up to 24 pieces; the server drops anything else. The text is only ever data.
-- A player's game is trusted with its own things (it holds them), so a modified game can write anything into its own pieces: do not
-- keep anything here that other players must be able to rely on. ids: letters, digits and _ : . -  (your mod's name first).
--
--   playerdata.register(id, def)   playerdata.touch(id)   playerdata.synced() -> true once the server's data has been loaded
--   playerdata.encode(table) / decode(text)         a flat table of strings <-> text (escaped, one line per key)
--   playerdata.stack(s) / playerdata.unstack(text)  an item stack { name, count, meta } <-> "name,count,meta" (escaped)
--   playerdata.get(player, id) / set(player, id, text)   the world's side: read or write a player's piece (nil removes it)
--   playerdata.on_synced(fn)   fn() when the server's data has been loaded (or the server has none / does not answer)
--   playerdata.ids() -> the registered ids        playerdata.status() -> "idle" | "waiting" | "synced" | "off"
-- Docs: docs/guides/playerdata.md.  Test: tests/playerdata_test.lua

local P = rawget(_G, "playerdata") or {}
_G.playerdata = P
P.version = 1

local parts, order = {}, {}
local synced_cbs = {}
local CHUNK = 3000                 -- characters of a piece per message (a player's message is at most 4 KB)
local MAX_PIECE, MAX_PIECES, MAX_CHUNKS = 64 * 1024, 24, 24
local POLL = 2.0                   -- seconds between looks at what changed
local HELLO_TIMEOUT = 20.0         -- seconds to wait for the server before giving up (a server without this library)

-- ---------------------------------------------------------------------------
-- Text helpers
-- ---------------------------------------------------------------------------
local function esc(s) return (tostring(s or ""):gsub("[%%\t\n\r;,=|]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
P.esc, P.unesc = esc, unesc

function P.encode(t)
    local keys = {}
    for k in pairs(t or {}) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local lines = {}
    for _, k in ipairs(keys) do lines[#lines + 1] = esc(k) .. "=" .. esc(t[k]) end
    return table.concat(lines, "\n")
end
function P.decode(text)
    local t = {}
    for line in ((text or "") .. "\n"):gmatch("(.-)\n") do
        local k, v = line:match("^([^=]*)=(.*)$")
        if k and k ~= "" then t[unesc(k)] = unesc(v) end
    end
    return t
end
function P.stack(s)
    if not s or not s.name or s.name == "" or (s.count or 0) <= 0 then return "" end
    return esc(s.name) .. "," .. math.floor(s.count) .. "," .. esc(s.meta)
end
function P.unstack(text)
    if not text or text == "" then return nil end
    local name, count, meta = text:match("^([^,]*),(%d+),?(.*)$")
    if not name or name == "" then return nil end
    return { name = unesc(name), count = tonumber(count), meta = (meta ~= "") and unesc(meta) or nil }
end

local function valid_id(id) return type(id) == "string" and #id >= 1 and #id <= 48 and id:match("^[%w_:%.%-]+$") ~= nil end

local function is_server() return engine.is_server and engine.is_server() end
local function is_authority() return not engine.is_authority or engine.is_authority() end

-- ---------------------------------------------------------------------------
-- The world's side: what is kept for a player
-- ---------------------------------------------------------------------------
local function pkey(player, id) return "playerdata:" .. tostring(player):lower() .. ":" .. id end
local function index_key(player) return "playerdata:" .. tostring(player):lower() .. ":@ids" end

local function index_of(player)
    local list = {}
    local raw = engine.get_storage and engine.get_storage(index_key(player))
    if raw and raw ~= "" then for id in raw:gmatch("[^,]+") do list[#list + 1] = id end end
    return list
end

function P.get(player, id)
    if not valid_id(id) or not engine.get_storage then return nil end
    return engine.get_storage(pkey(player, id))
end

function P.set(player, id, text)
    if not valid_id(id) or not engine.set_storage then return false end
    local list = index_of(player)
    local at
    for i, v in ipairs(list) do if v == id then at = i end end
    if text == nil then
        engine.set_storage(pkey(player, id), nil)
        if at then table.remove(list, at) end
    else
        if #text > MAX_PIECE then return false end
        if not at then
            if #list >= MAX_PIECES then return false end
            list[#list + 1] = id
        end
        engine.set_storage(pkey(player, id), text)
    end
    engine.set_storage(index_key(player), (#list > 0) and table.concat(list, ",") or nil)
    return true
end

local incoming = {}            -- "player|id" -> { total, got, parts }

local function server_message(name, channel, data)
    if type(data) ~= "string" then return end
    if channel == "playerdata:hello" then
        local sent = 0
        for _, id in ipairs(index_of(name)) do
            local text = P.get(name, id)
            if text then
                if engine.send_to_player(name, "playerdata:item", id .. "\n" .. text) then sent = sent + 1 end
            end
        end
        engine.send_to_player(name, "playerdata:end", tostring(sent))
    elseif channel == "playerdata:put" then
        local id, seq, total, chunk = data:match("^([^|]+)|(%d+)|(%d+)|(.*)$")
        seq, total = tonumber(seq), tonumber(total)
        if not id or not valid_id(id) or not seq or not total or total < 1 or total > MAX_CHUNKS or seq < 1 or seq > total then return end
        local k = tostring(name):lower() .. "|" .. id
        local inc = incoming[k]
        if not inc or inc.total ~= total or seq == 1 then inc = { total = total, got = 0, parts = {} }; incoming[k] = inc end
        if not inc.parts[seq] then inc.parts[seq] = chunk; inc.got = inc.got + 1 end
        if inc.got == total then
            incoming[k] = nil
            local text = table.concat(inc.parts)
            if text == "" then P.set(name, id, nil) else P.set(name, id, text) end
        end
    end
end
P._server_message = server_message

-- ---------------------------------------------------------------------------
-- The player's game
-- ---------------------------------------------------------------------------
local state = "idle"           -- idle | waiting (hello sent) | synced | off (the server does not answer)
local waited, poll, last, queue = 0, 0, {}, {}
local pending = {}             -- items received before "end"
local dirty = {}

function P.register(id, def)
    if not valid_id(id) then error("playerdata.register: id must be letters, digits and _ : . -", 2) end
    if type(def) ~= "table" or type(def.save) ~= "function" or type(def.load) ~= "function" then
        error("playerdata.register('" .. id .. "', { save = fn, load = fn [, ready = fn] })", 2)
    end
    if not parts[id] then order[#order + 1] = id end
    parts[id] = def
end
function P.ids() local out = {}; for i, id in ipairs(order) do out[i] = id end; return out end
function P.touch(id) dirty[id] = true; poll = POLL end
function P.synced() return state == "synced" end
function P.status() return state end
function P.on_synced(fn) synced_cbs[#synced_cbs + 1] = fn end

local function joined()
    if is_server() or is_authority() then return false end
    if not (engine.is_in_game and engine.is_in_game()) then return false end
    local st = engine.get_connection_status and engine.get_connection_status()
    return st ~= nil and st.state == "joined"
end

local function all_ready()
    if #order == 0 then return false end
    for _, id in ipairs(order) do
        local r = parts[id].ready
        if r then
            local ok, yes = pcall(r)
            if not ok or not yes then return false end
        end
    end
    return true
end

local function finish(loaded_ids)
    state = "synced"
    last = {}
    for id, def in pairs(parts) do
        if loaded_ids[id] then                    -- the server's text is what we have now: nothing to send
            local ok, text = pcall(def.save)
            last[id] = ok and (text or "") or ""
        end                                       -- (the server had nothing for this piece: it is sent with the next look)
    end
    poll = POLL
    for _, fn in ipairs(synced_cbs) do pcall(fn) end
end

local function apply(items)
    local loaded_ids = {}
    for _, it in ipairs(items) do
        local def = parts[it.id]
        if def then
            local ok, err = pcall(def.load, it.text)
            if ok then loaded_ids[it.id] = true else print("[PlayerData] load of '" .. it.id .. "' failed: " .. tostring(err)) end
        end
    end
    finish(loaded_ids)
end

local function queue_piece(id, text)
    local n = math.max(1, math.ceil(#text / CHUNK))
    if n > MAX_CHUNKS then print("[PlayerData] '" .. id .. "' is too big to keep (" .. #text .. " characters)"); return end
    for i = 1, n do
        queue[#queue + 1] = { id = id, msg = id .. "|" .. i .. "|" .. n .. "|" .. text:sub((i - 1) * CHUNK + 1, i * CHUNK) }
    end
end

local function client_message(channel, data)
    if channel == "playerdata:item" then
        local id, text = data:match("^([^\n]+)\n(.*)$")
        if id then pending[#pending + 1] = { id = id, text = text } end
    elseif channel == "playerdata:end" then
        if state == "waiting" then apply(pending); pending = {} end
    end
end
P._client_message = client_message

local function client_tick(dt)
    if not joined() then
        if state ~= "idle" then state, waited, queue, pending, last = "idle", 0, {}, {}, {} end
        return
    end
    if state == "idle" then
        if all_ready() and engine.send_to_server then
            if engine.send_to_server("playerdata:hello", "1") then state, waited, pending = "waiting", 0, {} end
        end
        return
    end
    if state == "waiting" then
        waited = waited + dt
        if waited > HELLO_TIMEOUT then state = "off"; print("[PlayerData] the server did not answer: your inventory is not kept on it") end
        return
    end
    if state ~= "synced" then return end
    poll = poll + dt
    if poll >= POLL then
        poll = 0
        for _, id in ipairs(order) do
            local ok, text = pcall(parts[id].save)
            text = ok and (text or "") or nil
            if text and text ~= last[id] then last[id] = text; queue_piece(id, text) end
        end
        for id in pairs(dirty) do dirty[id] = nil end
    end
    local budget = 6                                       -- messages a tick (the server accepts 40 at once, then 20 a second)
    while budget > 0 and #queue > 0 do
        if not engine.send_to_server("playerdata:put", queue[1].msg) then break end
        table.remove(queue, 1)
        budget = budget - 1
    end
end
P._tick = client_tick

-- ---------------------------------------------------------------------------
-- Hooks (chained with the ones other mods made)
-- ---------------------------------------------------------------------------
if not P._installed then
    P._installed = true
    local prev_msg = _G.on_mod_message
    _G.on_mod_message = function(name, channel, data, ...)
        if type(channel) == "string" and channel:sub(1, 11) == "playerdata:" then
            local ok, err = pcall(server_message, name, channel, data)
            if not ok then print("[PlayerData] " .. tostring(channel) .. " from " .. tostring(name) .. ": " .. tostring(err)) end
            return
        end
        if prev_msg then return prev_msg(name, channel, data, ...) end
    end
    local prev_srv = _G.on_server_message
    _G.on_server_message = function(channel, data, ...)
        if type(channel) == "string" and channel:sub(1, 11) == "playerdata:" then
            local ok, err = pcall(client_message, channel, tostring(data))
            if not ok then print("[PlayerData] " .. tostring(channel) .. ": " .. tostring(err)) end
            return
        end
        if prev_srv then return prev_srv(channel, data, ...) end
    end
    if not is_server() then
        local last_t
        local function step(dt) local ok, err = pcall(client_tick, dt or 0.05); if not ok then print("[PlayerData] " .. tostring(err)) end end
        local events = rawget(_G, "events")
        if events and events.on then
            events.on("update", function(e) step(type(e) == "table" and e.dt or 0.05) end)
        else
            local prev_up = _G.on_update
            _G.on_update = function(dt, ...) step(dt); if prev_up then return prev_up(dt, ...) end end
        end
    end
end

return P
