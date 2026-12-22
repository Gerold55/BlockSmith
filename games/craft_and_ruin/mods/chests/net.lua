-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Chests on a server (loaded by init.lua). The chest's slots live in the block's data, which only the server has, so a joined
-- player's game and the server talk in mod messages (engine.send_to_server / send_to_player):
--
--   player -> server   chests:open   "x,y,z"                       I right-clicked this chest
--                      chests:set    "x,y,z|slot|old|new"           I changed one slot: it held `old`, now `new`
--                      chests:close  "x,y,z"                        I closed the screen
--   server -> player   chests:screen "x,y,z|size|title|s1;s2;..."   open the screen with these slots
--                      chests:slot   "x,y,z|slot|stack"             a slot changed (someone else's move, or a refusal: the truth)
--                      chests:gone   "x,y,z"                        the chest was broken: close the screen
--
-- A stack is  name,count,meta  (name and meta %-encoded; an empty slot is nothing). The server checks everything: the block is a
-- chest, the player is close, has it open, the slot exists, the slot held what the player says it held (two players at one chest
-- cannot both take the same stack: the second move is refused and the screen shows what is really there), the item exists and the
-- count is sane. What a player's game then does with its own inventory is its own business (inventories live in the player's game).

return function(C, X)
    local halves, title_for, info, block_at, SINGLE = X.halves, X.title_for, X.info, X.block_at, X.SINGLE
    local REACH = 8
    local viewers = {}        -- "x,y,z" -> { [player] = true }  (every player whose screen shows this chest, the host's own included)
    local LOCAL = "\0local"   -- the player of this very game when it is the world (singleplayer / host)

    local function key(x, y, z) return x .. "," .. y .. "," .. z end
    local function esc(s) return (tostring(s or ""):gsub("[%%|;,\n]", function(c) return string.format("%%%02X", c:byte()) end)) end
    local function unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
    local function pack(s) if not s or not s.name or (s.count or 0) <= 0 then return "" end return esc(s.name) .. "," .. s.count .. "," .. esc(s.meta) end
    local function unpack_stack(t)
        if not t or t == "" then return nil end
        local name, count, meta = t:match("^([^,]*),(%d+),?(.*)$")
        if not name or name == "" then return nil end
        return { name = unesc(name), count = tonumber(count), meta = (meta ~= "") and unesc(meta) or nil }
    end
    C._pack, C._unpack = pack, unpack_stack
    local function same(a, b) return (a == nil and b == nil) or (a and b and a.name == b.name and a.count == b.count and (a.meta or "") == (b.meta or "")) end

    -- slot i (1..27 or 1..54) of the chest at x, y, z as a stack table, and writing one
    local function read_slot(hs, i)
        local h = hs[math.floor((i - 1) / SINGLE) + 1]
        if not h then return nil end
        local item, count, meta = h:stack("main", (i - 1) % SINGLE + 1)
        if not item then return nil end
        return { name = item, count = count, meta = meta }
    end
    local function write_slot(hs, i, s)
        local h = hs[math.floor((i - 1) / SINGLE) + 1]
        if not h then return end
        local slot = (i - 1) % SINGLE + 1
        if s and s.count > 0 then h:set_stack("main", slot, s.name, s.count, s.meta) else h:set_stack("main", slot) end
    end
    C._read_slot, C._write_slot = read_slot, write_slot

    local function send(name, channel, data)
        if name == LOCAL then return end
        if engine.send_to_player then engine.send_to_player(name, channel, data) end
    end

    -- ---------------------------------------------------------------- the world's side
    -- Who has this chest open (the lid stays open while anybody does)
    function C.viewer_add(x, y, z, who)
        local k = key(x, y, z)
        local v = viewers[k]
        if not v then v = {}; viewers[k] = v end
        local first = next(v) == nil
        v[who] = true
        if first then C.animate_lid(x, y, z, 2) end
    end
    function C.viewer_remove(x, y, z, who)
        local k = key(x, y, z)
        local v = viewers[k]
        if not v or not v[who] then return end
        v[who] = nil
        if next(v) == nil then
            viewers[k] = nil
            if info[block_at(x, y, z)] then C.animate_lid(x, y, z, 0) end
        end
    end
    -- Tell the other viewers that slot i changed (not `except`)
    function C.broadcast_slot(x, y, z, i, except)
        local v = viewers[key(x, y, z)]
        if not v then return end
        local hs = halves(x, y, z)
        if not hs then return end
        local msg = x .. "," .. y .. "," .. z .. "|" .. i .. "|" .. pack(read_slot(hs, i))
        for who in pairs(v) do if who ~= except then send(who, "chests:slot", msg) end end
    end

    local function parse_pos(s)
        local x, y, z = s:match("^(-?%d+),(-?%d+),(-?%d+)")
        if not x then return nil end
        return tonumber(x), tonumber(y), tonumber(z)
    end
    local function near(name, x, y, z)
        local p = engine.get_player_info and engine.get_player_info(name)
        if not p then return true end                                -- (no way to tell: the host's own game)
        local dx, dy, dz = p.x - (x + 0.5), p.y + 1 - (y + 0.5), p.z - (z + 0.5)
        return dx * dx + dy * dy + dz * dz <= REACH * REACH
    end

    local function snapshot(x, y, z)
        local hs = halves(x, y, z)
        if not hs then return nil end
        local n = #hs * SINGLE
        local parts = {}
        for i = 1, n do parts[i] = pack(read_slot(hs, i)) end
        return hs, n, table.concat(parts, ";")
    end

    local function on_message(name, channel, data)
        if type(data) ~= "string" then return end
        if channel == "chests:open" then
            local x, y, z = parse_pos(data)
            if not x or not info[block_at(x, y, z)] or not near(name, x, y, z) then return end
            local hs, n, slots = snapshot(x, y, z)
            if not hs then return end
            C.viewer_add(x, y, z, name)
            send(name, "chests:screen", x .. "," .. y .. "," .. z .. "|" .. n .. "|" .. esc(title_for(block_at(x, y, z), n)) .. "|" .. slots)
        elseif channel == "chests:close" then
            local x, y, z = parse_pos(data)
            if x then C.viewer_remove(x, y, z, name) end
        elseif channel == "chests:set" then
            local pos, slot, old, new = data:match("^([^|]*)|(%d+)|([^|]*)|([^|]*)$")
            if not pos then return end
            local x, y, z = parse_pos(pos)
            local v = x and viewers[key(x, y, z)]
            if not v or not v[name] or not info[block_at(x, y, z)] or not near(name, x, y, z) then return end
            local hs = halves(x, y, z)
            local i = tonumber(slot)
            if not hs or i < 1 or i > #hs * SINGLE then return end
            local now_stack, want = read_slot(hs, i), unpack_stack(new)
            if not same(now_stack, unpack_stack(old)) then            -- someone else changed it first: the truth goes back
                send(name, "chests:slot", x .. "," .. y .. "," .. z .. "|" .. i .. "|" .. pack(now_stack))
                return
            end
            if want and (want.count > 64 or (engine.get_block_id and (engine.get_block_id(want.name) or 0) == 0)) then
                send(name, "chests:slot", x .. "," .. y .. "," .. z .. "|" .. i .. "|" .. pack(now_stack))
                return
            end
            write_slot(hs, i, want)
            C.broadcast_slot(x, y, z, i, name)
        end
    end
    C._on_message = on_message

    local prev_msg = _G.on_mod_message
    _G.on_mod_message = function(name, channel, data, ...)
        if type(channel) == "string" and channel:sub(1, 7) == "chests:" then
            local ok, err = pcall(on_message, name, channel, data)
            if not ok then print("[Chests] message from " .. tostring(name) .. ": " .. tostring(err)) end
            return
        end
        if prev_msg then return prev_msg(name, channel, data, ...) end
    end

    local prev_leave = _G.on_player_leave
    _G.on_player_leave = function(name, ...)
        for k, v in pairs(viewers) do
            if v[name] then
                local x, y, z = parse_pos(k)
                C.viewer_remove(x, y, z, name)
            end
        end
        if prev_leave then return prev_leave(name, ...) end
    end

    -- A chest broken while somebody looks into it: their screen closes
    function C.chest_gone(x, y, z)
        local k = key(x, y, z)
        local v = viewers[k]
        if not v then return end
        viewers[k] = nil
        for who in pairs(v) do send(who, "chests:gone", x .. "," .. y .. "," .. z) end
    end

    -- ---------------------------------------------------------------- the joined player's side
    local remote = nil        -- { key, x, y, z, view = { [slot] = stack }, size }

    function C.open_remote(x, y, z)
        if not engine.send_to_server then return false end
        engine.send_to_server("chests:open", x .. "," .. y .. "," .. z)
        return true
    end

    local function on_server_message(channel, data)
        if channel == "chests:screen" then
            local pos, n, title, slots = data:match("^([^|]*)|(%d+)|([^|]*)|(.*)$")
            if not pos then return end
            local x, y, z = parse_pos(pos)
            local inv = survival and survival.inventory
            if not x or not (inv and inv.open_container) then return end
            local r = { key = key(x, y, z), x = x, y = y, z = z, view = {}, size = tonumber(n) }
            local i = 0
            for part in (slots .. ";"):gmatch("([^;]*);") do i = i + 1; r.view[i] = unpack_stack(part) end
            remote = r
            local opened = inv.open_container({
                title = unesc(title), size = r.size,
                get = function(slot) local s = r.view[slot]; if s then return { name = s.name, count = s.count, meta = s.meta } end end,
                set = function(slot, s)
                    local old = r.view[slot]
                    local new = (s and s.count > 0) and { name = s.name, count = s.count, meta = s.meta } or nil
                    r.view[slot] = new
                    engine.send_to_server("chests:set", r.key .. "|" .. slot .. "|" .. pack(old) .. "|" .. pack(new))
                end,
                on_close = function()
                    if remote == r then remote = nil; engine.send_to_server("chests:close", r.key) end
                end,
            })
            if not opened then remote = nil; engine.send_to_server("chests:close", r.key) end
        elseif channel == "chests:slot" then
            local pos, slot, stack = data:match("^([^|]*)|(%d+)|(.*)$")
            if remote and pos and pos == remote.key then remote.view[tonumber(slot)] = unpack_stack(stack) end
        elseif channel == "chests:gone" then
            if remote and data == remote.key then
                local r = remote
                remote = nil
                local inv = survival and survival.inventory
                if inv and inv.set_open then inv.set_open(false) end
            end
        end
    end
    C._on_server_message = on_server_message

    local prev_srv = _G.on_server_message
    _G.on_server_message = function(channel, data, ...)
        if type(channel) == "string" and channel:sub(1, 7) == "chests:" then
            local ok, err = pcall(on_server_message, channel, tostring(data))
            if not ok then print("[Chests] server message: " .. tostring(err)) end
            return
        end
        if prev_srv then return prev_srv(channel, data, ...) end
    end
end
