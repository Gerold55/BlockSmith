-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- pinv.lua - a player's inventory kept BY THE SERVER (opt-in, additive). Needs lualib/invcore.lua.
--
-- Until now a player's inventory lived in their own game (see playerdata.lua). With pinv the server holds it: storage (27), hotbar (9),
-- offhand, equipment; it is saved with the world, survives restarts and cannot be edited from a modified game. The player's game keeps
-- only a MIRROR of the hotbar and offhand (so the hand, the bar and the held item work), updated by the server.
--
--   pinv.enable()                       -- on the server, from a game or mod: switch it on (nothing happens until then)
--   local inv = pinv.get("Alex")        -- server side; nil if they are not online / not loaded
--   inv:add("cobble", 70, meta)         -> how many did not fit (hotbar first, then storage)
--   inv:take("cobble", 10)              -> how many were taken        inv:count("cobble")
--   inv:stack("h1") / inv:set("s3", { name = "iron", count = 2 }) / inv:set("s3", nil)     ids: s1..s27, h1..h9, o, e:<slot>
--   inv:held() -> the stack in the selected hotbar slot, inv:active() -> 1..9
--   inv:contents() -> { {id, name, count, meta}, ... }          inv:clear()
--   pinv.register_equipment(item, slot)                          what each equipment slot accepts (default slots: pinv.equipment_slots)
--   pinv.stack_max(name) -> 64 (tools: 1); pinv.set_stack_size(name, n)
--   pinv.open_screen("Alex")            -- the survival screen as a form (storage, hotbar, equipment, 2x2 crafting): the server runs every click
--   pinv.on_change(fn)                  -- fn(player, id, stack_or_nil) after any slot changed
--   pinv.enabled() -> bool       pinv.status() -> "off" | "server" | "mirror"
-- Client side (automatic): the server's snapshots fill hotbar.set_slot / set_offhand; the game tells the server which slot is selected.
-- Test: tests/pinv_test.py. Docs: docs/guides/pinv.md.

local invcore = require("invcore")

local pinv = rawget(_G, "pinv") or {}
_G.pinv = pinv
pinv.version = 1
pinv.equipment_slots = pinv.equipment_slots or { "pet", "head", "glove_left", "chest", "glove_right", "feet", "legs", "backpack" }

local STORAGE, HOTBAR = 27, 9
local on = false
local models, dirty, change_cbs = {}, {}, {}
local saving = {}                          -- players whose inventory changed since the last save
local equip_ok = {}                         -- [slot][item] = true
local stack_sizes = {}
local last_flush, push_clock = 0, 0

local function is_server() return not engine or not engine.is_authority or engine.is_authority() end
local function is_remote_client() return engine and engine.is_authority and not engine.is_authority() end

function pinv.enabled() return on end
function pinv.status() if not on then return "off" end return is_server() and "server" or "mirror" end
function pinv.set_stack_size(name, n) stack_sizes[name] = math.max(1, math.floor(n)) end
function pinv.stack_max(name)
    if stack_sizes[name] then return stack_sizes[name] end
    local def = engine and engine.get_block_def and engine.get_block_def(name)
    if def and def.tool_type and def.tool_type ~= "" then return 1 end
    return 64
end
function pinv.register_equipment(item, slot) equip_ok[slot] = equip_ok[slot] or {}; equip_ok[slot][item] = true end
function pinv.on_change(fn) change_cbs[#change_cbs + 1] = fn end

-- ---------------------------------------------------------------------------------------------------------------------
-- Text (saving and the snapshot): one line per slot  id|name|count|meta   (escaped)
-- ---------------------------------------------------------------------------------------------------------------------
local function esc(s) return (tostring(s or ""):gsub("[%%\t\n\r|;]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function all_ids(extra)
    local ids = {}
    for i = 1, STORAGE do ids[#ids + 1] = "s" .. i end
    for i = 1, HOTBAR do ids[#ids + 1] = "h" .. i end
    ids[#ids + 1] = "o"
    for _, e in ipairs(pinv.equipment_slots) do ids[#ids + 1] = "e:" .. e end
    return ids
end

local function encode(m, only_mirror)
    local lines = { "pinv1", "active|" .. tostring(m.active or 1) }
    for _, id in ipairs(all_ids()) do
        local s = m.slots[id]
        if s and (not only_mirror or id:sub(1, 1) == "h" or id == "o") then
            lines[#lines + 1] = table.concat({ esc(id), esc(s.name), tostring(s.count), esc(s.meta) }, "|")
        end
    end
    return table.concat(lines, "\n")
end

local function decode(text)
    if type(text) ~= "string" or text:sub(1, 5) ~= "pinv1" then return nil end
    local slots, active = {}, 1
    for line in text:gmatch("[^\n]+") do
        local a, b, c, d = line:match("^([^|]*)|([^|]*)|?([^|]*)|?(.*)$")
        if a == "active" then active = math.max(1, math.min(HOTBAR, tonumber(b) or 1))
        elseif a and a ~= "pinv1" and b and b ~= "" then
            local id = unesc(a)
            local n = math.floor(tonumber(c) or 0)
            if n > 0 and n <= 1000 and #id <= 24 then
                slots[id] = { name = unesc(b), count = n, meta = (d and d ~= "") and unesc(d) or nil }
            end
        end
    end
    return slots, active
end
pinv._encode, pinv._decode = encode, decode

-- ---------------------------------------------------------------------------------------------------------------------
-- The model of one player
-- ---------------------------------------------------------------------------------------------------------------------
local function make_rules(name)
    local r = {}
    r.max = function(item, id) if id and id:sub(1, 2) == "e:" then return 1 end return pinv.stack_max(item) end
    r.accepts = function(id, s)
        if id:sub(1, 2) == "e:" then local t = equip_ok[id:sub(3)]; return t ~= nil and t[s.name] == true end
        return true
    end
    r.shift_to = function(id, s, m)
        if id:sub(1, 1) == "s" then
            local t = {}
            for i = 1, HOTBAR do t[#t + 1] = "h" .. i end
            return t
        end
        local t = {}
        for i = 1, STORAGE do t[#t + 1] = "s" .. i end
        return t
    end
    r.on_change = function(id, s)
        dirty[name] = true; saving[name] = true
        for _, fn in ipairs(change_cbs) do pcall(fn, name, id, s) end
    end
    return r
end

local Inv = {}
Inv.__index = Inv

local function new_model(name)
    local m = invcore.new(make_rules(name))
    m.active, m.owner = 1, name
    return m
end

function Inv:stack(id) local s = self.m.slots[id]; return s and { name = s.name, count = s.count, meta = s.meta } or nil end
function Inv:set(id, stack) self.m:set(id, stack) end
function Inv:active() return self.m.active or 1 end
function Inv:held() return self:stack("h" .. self:active()) end
function Inv:count(name)
    local n = 0
    for _, id in ipairs(all_ids()) do
        local s = self.m.slots[id]
        if s and s.name == name and id:sub(1, 2) ~= "e:" then n = n + s.count end
    end
    return n
end
function Inv:contents()
    local out = {}
    for _, id in ipairs(all_ids()) do
        local s = self.m.slots[id]
        if s then out[#out + 1] = { id = id, name = s.name, count = s.count, meta = s.meta } end
    end
    return out
end
function Inv:clear() for _, id in ipairs(all_ids()) do if self.m.slots[id] then self.m:set(id, nil) end end end

function Inv:add(name, count, meta)
    count = math.floor(tonumber(count) or 0)
    if count <= 0 then return 0 end
    local max = pinv.stack_max(name)
    local order = {}
    for i = 1, HOTBAR do order[#order + 1] = "h" .. i end
    for i = 1, STORAGE do order[#order + 1] = "s" .. i end
    for pass = 1, 2 do
        for _, id in ipairs(order) do
            if count <= 0 then break end
            local s = self.m.slots[id]
            if pass == 1 and s and s.name == name and (s.meta or "") == (meta or "") and s.count < max then
                local n = math.min(count, max - s.count)
                self.m:set(id, { name = name, count = s.count + n, meta = s.meta }); count = count - n
            elseif pass == 2 and not s then
                local n = math.min(count, max)
                self.m:set(id, { name = name, count = n, meta = meta }); count = count - n
            end
        end
    end
    return count
end

function Inv:take(name, count)
    count = math.floor(tonumber(count) or 0)
    local taken = 0
    for _, id in ipairs(all_ids()) do
        if taken >= count then break end
        local s = self.m.slots[id]
        if s and s.name == name and id:sub(1, 2) ~= "e:" then
            local n = math.min(count - taken, s.count)
            self.m:set(id, n < s.count and { name = s.name, count = s.count - n, meta = s.meta } or nil)
            taken = taken + n
        end
    end
    return taken
end

local handles = {}
function pinv.get(name)
    local m = models[name]
    if not m then return nil end
    local h = handles[name]
    if not h or h.m ~= m then h = setmetatable({ m = m, name = name }, Inv); handles[name] = h end
    return h
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Saving and the mirror
-- ---------------------------------------------------------------------------------------------------------------------
local function send(name, channel, text)
    if engine and engine.send_to_player then engine.send_to_player(name, channel, text) end
end

local function push(name)
    local m = models[name]
    if m then send(name, "pinv:snap", encode(m, true)) end
end
pinv.push = push

local function save(name)
    local m = models[name]
    if m and engine and engine.set_storage then engine.set_storage("pinv:" .. name, encode(m, false)) end
end

local function load_player(name)
    local m = new_model(name)
    local text = engine and engine.get_storage and engine.get_storage("pinv:" .. name)
    local slots, active = decode(text)
    if slots then
        local f = m.rules.on_change; m.rules.on_change = nil           -- (loading is not a change)
        for id, s in pairs(slots) do m:set(id, s) end
        m.rules.on_change = f
        m.active = active
    end
    models[name] = m
    dirty[name] = nil
    push(name)
    return m
end
pinv._load = load_player

local function flush_push()               -- the mirror: at most ten times a second, so a quick change shows at once
    for name in pairs(dirty) do push(name); dirty[name] = nil end
end
local function flush_save()
    for name in pairs(saving) do save(name); saving[name] = nil end
end

local function server_message(name, channel, data)
    local m = models[name]
    if not m then return end
    if channel == "pinv:active" then
        local n = math.floor(tonumber(data) or 0)
        if n >= 1 and n <= HOTBAR then m.active = n end
    elseif channel == "pinv:use" and pinv._handle_use then
        pinv._handle_use(name, data)
    end
end
pinv._server_message = server_message

local function apply_snapshot(text)
    local slots, active = decode(text)
    if not slots or not hotbar then return end
    pinv.mirror = { slots = slots, active = active }
    for i = 1, HOTBAR do
        local s = slots["h" .. i]
        if hotbar.set_slot then hotbar.set_slot(i, s and s.name or "", s and s.count or 0, s and s.meta or "") end
    end
    local o = slots["o"]
    if hotbar.set_offhand then hotbar.set_offhand(o and o.name or "", o and o.count or 0, o and o.meta or "") end
end
pinv._apply_snapshot = apply_snapshot

-- Singleplayer (and the host of a LAN game): this game IS the server, so the hotbar the player sees is right here. Nobody sends "pinv:active"
-- (client_tick below only runs for a guest), so the server's idea of the selected slot stayed at 1: placing a block took nothing from the real
-- slot, and the next snapshot gave the client back what it had put down. The local player's slot is read straight from the hotbar instead.
local function sync_local_active()
    if not (hotbar and hotbar.get_active_slot and engine and engine.get_player_name) then return end
    local ok, name = pcall(engine.get_player_name)
    local m = ok and name and models[name]
    if not m then return end
    local okh, a = pcall(hotbar.get_active_slot)
    a = okh and math.floor(tonumber(a) or 0) + (pinv.active_base or 0) or nil
    if a and a >= 1 and a <= HOTBAR and m.active ~= a then m.active = a end
end
pinv._sync_local_active = sync_local_active

local sent_active
local function client_tick(dt)
    if not pinv.mirror or not hotbar or not hotbar.get_active_slot or not engine.send_to_server then return end
    local a = hotbar.get_active_slot()                      -- (0-based or 1-based as the engine gives it)
    if a ~= sent_active then
        if engine.send_to_server("pinv:active", tostring(a + (pinv.active_base or 0))) then sent_active = a end
    end
end


-- ---------------------------------------------------------------------------------------------------------------------
-- The survival screen as a form: every click is decided here (invcore); the player's game only draws and reports.
-- ---------------------------------------------------------------------------------------------------------------------
local GRID = 2
local function grid_ids(n) n = n or GRID; local t = {}; for i = 1, n * n do t[i] = "g" .. i end; return t end

local function range(prefix, n) local t = {}; for i = 1, n do t[i] = prefix .. i end; return t end

-- what the crafting grid makes now: the recipe table of lualib/recipes.lua, or nil
local function grid_recipe(m)
    local recipes = rawget(_G, "recipes")
    if not recipes or not recipes.match then return nil end
    local GRID = m.grid_n or GRID                       -- (a workbench screen has a 3x3 grid: pinv.open_screen(name, { grid = 3, station = "workbench" }))
    local cells, minr, maxr, minc, maxc = {}, GRID + 1, 0, GRID + 1, 0
    for r = 1, GRID do for c = 1, GRID do
        local st = m.slots["g" .. ((r - 1) * GRID + c)]
        cells[(r - 1) * GRID + c] = st and st.name or ""
        if st then minr, maxr, minc, maxc = math.min(minr, r), math.max(maxr, r), math.min(minc, c), math.max(maxc, c) end
    end end
    if maxr == 0 then return nil end
    local w, h, flat = maxc - minc + 1, maxr - minr + 1, {}
    for r = minr, maxr do for c = minc, maxc do flat[#flat + 1] = cells[(r - 1) * GRID + c] end end
    return recipes.match({ w = w, h = h, cells = flat, station = m.station or "inventory" })
end

local function use_up(inv, r)
    local m = inv.m
    for _, id in ipairs(grid_ids(m.grid_n)) do
        local st = m.slots[id]
        if st then
            local leaves = r.replacements and r.replacements[st.name]
            m:set(id, st.count > 1 and { name = st.name, count = st.count - 1, meta = st.meta } or nil)
            if leaves then inv:add(leaves, 1) end
        end
    end
end

local function craft_output(inv)
    return function(m, button, shift)
        local r = grid_recipe(m)
        if not r then return false end
        local item, n = r.output.item, r.output.count or 1
        local function done()
            local ev = rawget(_G, "events")
            if ev and ev.emit then pcall(ev.emit, "item_crafted", { player = inv.name, item = item, count = n, recipe = r.id }) end
        end
        if shift then
            local any = false
            for _ = 1, 64 do
                local rr = grid_recipe(m)
                if not rr or rr.id ~= r.id then break end
                if inv:add(item, n) > 0 then break end                -- no room: stop (what was added stays)
                use_up(inv, rr); done(); any = true
            end
            return any
        end
        local held = m.cursor
        if held and (held.name ~= item or held.count + n > pinv.stack_max(item)) then return false end
        m.cursor = { name = item, count = (held and held.count or 0) + n }
        use_up(inv, r); done()
        return true
    end
end

function pinv.open_screen(name, opts)
    local inv = pinv.get(name)
    local F = rawget(_G, "forms")
    if not inv or not F then return nil end
    local m = inv.m
    opts = type(opts) == "table" and opts or {}
    local gridn = opts.grid == 3 and 3 or GRID
    m.grid_n = gridn ~= GRID and gridn or nil              -- (the crafting grid of this screen, and which recipes it may make)
    m.station = opts.station
    local eq = {}
    for _, e in ipairs(pinv.equipment_slots) do eq[#eq + 1] = "e:" .. e end
    local groups = { equip = eq, grid = grid_ids(gridn), out = { "out" }, store = range("s", STORAGE), bar = range("h", HOTBAR) }
    m.rules.output = { out = craft_output(inv) }
    local function refresh(form)
        local r = grid_recipe(m)
        m.slots.out = r and { name = r.output.item, count = r.output.count or 1 } or nil
        for gid, ids in pairs(groups) do form:set(gid, { items = invcore.items(m, ids) }) end
        local c = m.cursor
        form:set("cursor", { text = c and ("Holding: " .. c.count .. " x " .. c.name) or "" })
    end
    local function widget(id, cols) return F.slots{ id = id, items = invcore.items(m, groups[id]), columns = cols, size = opts.slot_size or 2.2, action = id } end
    m.slots.out = nil
    local form
    form = F.open(name, {
        title = opts.title or "Inventory", background = opts.background,
        -- (kept flat: the HUD text format the forms travel in allows 8 levels)
        body = (function()
            local rows = { gap = 0.5 }
            if opts.header then rows[#rows + 1] = opts.header end                          -- (a game's own top strip: title, tabs, buttons)
            local top = { gap = 1.5, opts.no_equipment and F.label("") or widget("equip", opts.equip_columns or 2) }
            if opts.middle then top[#top + 1] = opts.middle end                            -- (e.g. a picture of the player)
            top[#top + 1] = widget("grid", gridn); top[#top + 1] = widget("out", 1)
            rows[#rows + 1] = F.row(top)
            rows[#rows + 1] = F.label("", { id = "cursor" })
            rows[#rows + 1] = widget("store", 9)
            rows[#rows + 1] = widget("bar", 9)
            return F.column(rows)
        end)(),
        on_action = function(player, action, values, f, extra)
            if not groups[action] and opts.on_other then return opts.on_other(player, action, values, f, extra, refresh) end   -- (the game's own buttons)
            local ids = groups[action]
            if not ids or type(extra) ~= "table" then return end
            local id = ids[extra.slot]
            if not id then return end
            invcore.click(m, id, extra.button == "right" and "right" or "left", extra.shift == true)
            refresh(f)
        end,
        on_close = function(player, f, reason)
            for _, id in ipairs(grid_ids(gridn)) do             -- what lies on the grid and the pointer goes back
                local st = m.slots[id]
                if st then inv:add(st.name, st.count, st.meta); m:set(id, nil) end
            end
            if m.cursor then
                local left = inv:add(m.cursor.name, m.cursor.count, m.cursor.meta)
                if left > 0 then print("[pinv] no room for " .. left .. " " .. m.cursor.name .. " (" .. player .. ")") end
                m.cursor = nil
            end
            m.rules.output = nil
            m.slots.out = nil
            m.grid_n, m.station = nil, nil
        end,
    })
    if form then refresh(form) end
    return form
end
pinv._grid_recipe = grid_recipe

-- ---------------------------------------------------------------------------------------------------------------------
-- What the engine asks the server about a managed player's items (called from C++; see docs/guides/pinv.md)
-- ---------------------------------------------------------------------------------------------------------------------
local function split_item(full)                  -- "name|data" (a tool with wear) -> name, data
    local n, m = tostring(full):match("^([^|]*)|?(.*)$")
    return n, (m ~= "" and m or nil)
end

local function drop_at_feet(name, item, count)
    local info = engine.get_player_info and engine.get_player_info(name)
    if info and rawget(_G, "entities") and entities.drop_item then entities.drop_item(item, count, info.x, info.y + 0.5, info.z) end
end
local function give_or_drop(name, inv, item, count)
    local n, meta = split_item(item)
    local left = inv:add(n, count, meta)
    if left > 0 then drop_at_feet(name, item, left) end   -- no room: it lies at their feet (picked up again when there is room)
    return left
end

-- give / clear. Returns 1 (done), 0 (managed, but nothing fit), -1 (not managed: do it the old way)
function pinv._action(name, action, a, b)
    if action == "damage" then                          -- hurting a player whose health the server keeps (lualib/pstats.lua)
        local ps = rawget(_G, "pstats")
        if is_server() and ps and ps._managed and ps._managed(name) then ps._hurt(name, tonumber(a) or 0, b); return 1 end
        return -1
    end
    if not (on and is_server()) then return -1 end
    local inv = pinv.get(name)
    if not inv then return -1 end
    if action == "give" then
        local count = math.max(1, math.min(4096, math.floor(tonumber(b) or 1)))
        local n, meta = split_item(a)
        local left = inv:add(n, count, meta)
        if left >= count then return 0 end                -- nothing fit (a dropped item stays where it is and is tried again)
        if left > 0 then drop_at_feet(name, a, left) end
        return 1
    elseif action == "clear" then
        inv:clear(); inv.m.cursor = nil
        return 1
    end
    return -1
end

-- Everything they carry falls at their feet (death without keepInventory). Returns how many stacks.
function pinv.drop_all(name)
    local inv = pinv.get(name)
    if not inv then return 0 end
    local n = 0
    for _, c in ipairs(inv:contents()) do
        drop_at_feet(name, c.name .. ((c.meta and c.meta ~= "") and ("|" .. c.meta) or ""), c.count); n = n + 1
    end
    inv:clear(); inv.m.cursor = nil
    return n
end

-- A player's game says it dropped something (Q, or any C_DROP): the server only lets it happen if the items are really theirs.
-- Returns true to let the world spawn the item.
function pinv._drop(name, item, count, returned)
    if not (on and is_server()) then return true end
    local inv = pinv.get(name)
    if not inv then return true end
    local n = split_item(item)
    count = math.floor(tonumber(count) or 0)
    if returned or count <= 0 or inv:count(n) < count then
        push(name)                                       -- their screen shows something that isn't true: correct it
        return false
    end
    inv:take(n, count)
    return true
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The hand shim: game code written for the player's own game (hotbar.get_slot, hotbar.set_slot, engine.give_item ...) runs unchanged
-- on the server, acting on that player's server-held inventory.   pinv.as(player, fn, ...) -> fn's results
-- ---------------------------------------------------------------------------------------------------------------------
local function shim_tables(name, inv)
    local m = inv.m
    local function sid(i) return "h" .. math.floor(tonumber(i) or 0) end
    local function mk(item, count, meta) return { name = item, count = math.floor(count), meta = (meta and meta ~= "") and meta or nil } end
    local hb = {}
    hb.get_active_slot = function() return inv:active() end
    hb.set_active_slot = function(i) i = math.floor(tonumber(i) or 0); if i >= 1 and i <= HOTBAR then m.active = i end end
    hb.get_slot = function(i) local s = m.slots[sid(i)]; if s then return s.name, s.count end return "", 0 end
    hb.get_slot_count = function(i) local s = m.slots[sid(i)]; return s and s.count or 0 end
    hb.get_slot_meta = function(i) local s = m.slots[sid(i)]; return s and s.meta or "" end
    hb.set_slot = function(i, item, count, meta)
        local id = sid(i)
        if not item or item == "" or not count or count <= 0 then m:set(id, nil); return end
        local old = m.slots[id]
        if meta == nil and old and old.name == item then meta = old.meta end
        m:set(id, mk(item, count, meta))
    end
    hb.set_slot_meta = function(i, meta)
        local id = sid(i); local s = m.slots[id]
        if s then m:set(id, mk(s.name, s.count, meta)) end
    end
    hb.get_offhand = function() local s = m.slots["o"]; if s then return s.name, s.count, s.meta or "" end return "", 0, "" end
    hb.set_offhand = function(item, count, meta)
        if not item or item == "" or not count or count <= 0 then m:set("o", nil) else m:set("o", mk(item, count, meta)) end
    end
    local eng = {}
    eng.give_item = function(item, count, meta)
        local left = inv:add(item, count or 1, meta)
        if left > 0 then drop_at_feet(name, item, left) end
        return true
    end
    eng.get_player_name = function() return name end
    eng.is_creative = function() return false end
    eng.swing_hand = function() end
    return hb, eng
end

function pinv.as(player, fn, ...)
    local inv = pinv.get(player)
    if not inv then return fn(...) end
    local hb, eng = shim_tables(player, inv)
    local real_hb = rawget(_G, "hotbar")
    local patched = {}
    if real_hb then for k, v in pairs(real_hb) do patched[k] = v end end
    for k, v in pairs(hb) do patched[k] = v end
    local saved = {}
    _G.hotbar = patched
    if engine then for k, v in pairs(eng) do saved[k] = rawget(engine, k); engine[k] = v end end
    local res = table.pack(pcall(fn, ...))
    _G.hotbar = real_hb
    if engine then for k in pairs(eng) do engine[k] = saved[k] end end
    if not res[1] then error(res[2], 0) end
    return table.unpack(res, 2, res.n)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Using items on the server.  engine.register_item_use(item, fn(pointed)) handlers (the ones a game already has) are kept here too;
-- when a remote player right-clicks, the server runs them through pinv.as.  New games can also use pinv.register_use(item, fn(player, pointed)).
-- The player's game is told which items have a server use and sends the click (pinv:use) instead of acting on it itself.
-- ---------------------------------------------------------------------------------------------------------------------
local uses = {}                                  -- [item] = fn(player, pointed) -> true when used
local use_clock, last_use, sent_uses = 0, {}, {}
function pinv.register_use(item, fn) uses[item] = fn end
function pinv.unregister_use(item) uses[item] = nil end
function pinv.uses() local l = {}; for k in pairs(uses) do l[#l + 1] = k end; table.sort(l); return l end

if engine and not pinv._wrapped then       -- (not engine._x: a server's engine table answers any name with a stub)
    pinv._wrapped = true
    local orig = engine.register_item_use
    engine.register_item_use = function(item, fn, opts)
        if type(item) == "string" and type(fn) == "function" then uses[item] = function(player, pointed) return fn(pointed) end end
        if orig then return orig(item, fn, opts) end
    end
end

local function num(v) return tonumber(v) or 0 end
function pinv._handle_use(name, data)
    local inv = pinv.get(name)
    if not inv then return end
    local f = {}
    for part in (data .. "|"):gmatch("(.-)|") do f[#f + 1] = unesc(part) end
    local item, slot, sneak = f[1], math.floor(num(f[2])), f[10] == "1"
    if not item or not uses[item] or slot < 1 or slot > HOTBAR then return end
    if (use_clock - (last_use[name] or -1)) < 0.15 then return end       -- a click, not a flood
    last_use[name] = use_clock
    inv.m.active = slot
    local held = inv:held()
    if not held or held.name ~= item then push(name); return end        -- they are not holding it: show what is true
    local pointed = { item = item, slot = slot, count = held.count, sneaking = sneak, ["repeat"] = false, repeat_click = false,
                      player = { x = 0, y = 0, z = 0 } }
    local known = false
    if engine and engine.get_player_pos then
        local ok, x, y, z = pcall(engine.get_player_pos, name)
        if ok and type(x) == "table" then x, y, z = x.x, x.y, x.z end
        if ok and x then pointed.player = { x = x, y = y, z = z }; known = true end
    end
    if f[3] and f[3] ~= "" then
        local ux, uy, uz = num(f[3]), num(f[4]), num(f[5])
        local dx, dy, dz = ux - pointed.player.x, uy - pointed.player.y, uz - pointed.player.z
        if not known or dx * dx + dy * dy + dz * dz <= 12 * 12 then           -- a block too far away is a lie
            pointed.under = { x = ux, y = uy, z = uz, name = (f[6] and f[6] ~= "") and f[6] or "air" }
            pointed.above = { x = num(f[7]), y = num(f[8]), z = num(f[9]) }
        end
    end
    local ok, err = pcall(pinv.as, name, uses[item], name, pointed)
    if not ok then print("[pinv] item use '" .. item .. "': " .. tostring(err)) end
    push(name)
end
function pinv._set_clock(t) use_clock = t end

local function send_uses(name)
    local list = table.concat(pinv.uses(), ";")
    if sent_uses[name] ~= list then
        sent_uses[name] = list
        send(name, "pinv:uses", list)
    end
end

-- The player's game: forward the click of every item the server handles.
local forwarded = {}
local function forward_use(item)
    if forwarded[item] or not engine or not engine.register_item_use then return end
    forwarded[item] = true
    engine.register_item_use(item, function(pointed)
        if pointed["repeat_click"] or not engine.send_to_server then return false end
        local u, a = pointed.under, pointed.above
        local parts = { item, tostring(pointed.slot or 1),
            u and tostring(u.x) or "", u and tostring(u.y) or "", u and tostring(u.z) or "", u and (u.name or "") or "",
            a and tostring(a.x) or "0", a and tostring(a.y) or "0", a and tostring(a.z) or "0", pointed.sneaking and "1" or "0" }
        for i = 1, #parts do parts[i] = esc(parts[i]) end
        engine.send_to_server("pinv:use", table.concat(parts, "|"))
        return true
    end)
end
function pinv._apply_uses(text) for item in tostring(text):gmatch("[^;]+") do forward_use(item) end end

-- What breaking a block gives a managed player. A game can replace the rule: pinv.drop_rule = function(player, e, inv) -> { {item, count}, ... }
-- The default follows the engine's own: loot tables (loot._block_drops), else the block's `drops`; a block that needs a tool gives nothing
-- without the right tool type in hand.
pinv.drop_rule = nil
local function default_drops(player, e, inv)
    local held = inv:held()
    local def = engine.get_block_def and engine.get_block_def(e.block)
    if not def then return {} end
    local hd = held and engine.get_block_def and engine.get_block_def(held.name)
    local tool = (hd and hd.tool_type) or ""
    local loot = rawget(_G, "loot")
    if def.needs_tool and tool ~= def.tool then return {} end
    if loot and loot._block_drops then
        local ok, list = pcall(loot._block_drops, e.x, e.y, e.z, e.block, e.meta or 0, held and held.name or "")
        if ok and type(list) == "table" then return list end
    end
    local drop = def.drops
    if drop and drop ~= "" then return { { drop, 1 } } end
    return {}
end

local function on_broken(e)
    if not (on and is_server()) then return end
    if e.player == (engine and engine.get_player_name and engine.get_player_name()) then pinv._sync_local_active() end
    local inv = pinv.get(e.player)
    local mode = engine and engine.get_player_mode and engine.get_player_mode(e.player)
    if not inv or mode == "creative" or mode == "spectator" then return end
    local rule = pinv.drop_rule or default_drops
    local ok, list = pcall(rule, e.player, e, inv)
    if not ok then print("[pinv] drop rule: " .. tostring(list)); return end
    -- A tool the games' tools API knows wears (and its enchantments act) exactly as in the player's own game.
    local held = inv:held()
    local tl = rawget(_G, "tools")
    if held and tl and tl._dig and pinv.tool_wear ~= false and (tl.max_wear and tl.max_wear(held.name) or 0) > 0 then
        local okd, harvest, handled = pcall(pinv.as, e.player, tl._dig, e.x, e.y, e.z, e.block, held.name)
        if okd then
            if harvest == false or handled then list = {} end   -- no harvest, or a hook already dropped the items
        else print("[pinv] tool wear: " .. tostring(harvest)) end
    end
    for _, d in ipairs(list or {}) do
        local item, n = d[1] or d.item, d[2] or d.count or 1
        if item and item ~= "" and n > 0 then give_or_drop(e.player, inv, item, n) end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Switching on
-- ---------------------------------------------------------------------------------------------------------------------
function pinv.enable()
    on = true
    return true
end

-- The same two entry points as plain globals, for a host that reaches Lua by name (the LAN host: source/EngineLua.cpp)
_G._pinv_action = function(name, action, a, b) return pinv._action(name, action, a, b) end
_G._pinv_drop = function(name, item, count, returned) return pinv._drop(name, item, count, returned) end

if not pinv._installed then
    pinv._installed = true
    local prev_msg = _G.on_mod_message
    _G.on_mod_message = function(name, channel, data, ...)
        if type(channel) == "string" and channel:sub(1, 5) == "pinv:" then
            if on and is_server() then pcall(server_message, name, channel, tostring(data)) end
            return
        end
        if prev_msg then return prev_msg(name, channel, data, ...) end
    end
    local prev_srv = _G.on_server_message
    _G.on_server_message = function(channel, data, ...)
        if channel == "pinv:uses" then pcall(pinv._apply_uses, data); return end
        if channel == "pinv:snap" then
            local ok, err = pcall(apply_snapshot, tostring(data))
            if not ok then print("[pinv] " .. tostring(err)) end
            return
        end
        if prev_srv then return prev_srv(channel, data, ...) end
    end
    local ev = rawget(_G, "events")
    if ev and ev.on then
        ev.on("player_join", function(e)
            if not (on and is_server()) then return end
            -- Singleplayer fires the join again whenever the world is entered again; the inventory in memory is newer than the saved one,
            -- so it is kept (and shown again) instead of being replaced by what was last saved.
            if models[e.player] then push(e.player) else load_player(e.player) end
        end)
        ev.on("player_leave", function(e) if on and is_server() then sent_uses[e.player] = nil; save(e.player); models[e.player] = nil; dirty[e.player] = nil; saving[e.player] = nil end end)
        ev.on("block_placed", function(e)       -- survival: the server takes the block out of the player's hand
            if not (on and is_server()) then return end
            if e.player == (engine and engine.get_player_name and engine.get_player_name()) then sync_local_active() end
            local inv = pinv.get(e.player)
            local mode = engine and engine.get_player_mode and engine.get_player_mode(e.player)
            if not inv or mode == "creative" or mode == "spectator" then return end
            local h = inv:held()
            if h and h.name == e.block then inv.m:set("h" .. inv:active(), h.count > 1 and { name = h.name, count = h.count - 1, meta = h.meta } or nil) end
        end)
        ev.on("block_broken", function(e) local ok, err = pcall(on_broken, e); if not ok then print("[pinv] " .. tostring(err)) end end)
        ev.on("server_stop", function() if on and is_server() then for n in pairs(models) do save(n) end end end)
        ev.on("update", function(e)
            if not on then return end
            local dt = type(e) == "table" and e.dt or 0.05
            if is_server() then
                sync_local_active()
                last_flush = last_flush + dt
                use_clock = use_clock + dt
                push_clock = push_clock + dt
                if push_clock >= 0.1 then push_clock = 0; flush_push() end
                if last_flush >= 1 then last_flush = 0; flush_save(); for n in pairs(models) do send_uses(n) end end
            else
                client_tick(dt)
            end
        end)
    end
end

return pinv
