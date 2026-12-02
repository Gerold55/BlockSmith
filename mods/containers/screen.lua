-- The container screen: open a chest or furnace, see its slots above your inventory, move stacks with the mouse.
--
-- How it works (nothing to do for a mod that only uses containers.register):
--   * right-click a container -> your game asks the server to open it ("containers:open"). The server checks the block and the
--     reach, remembers you as a viewer and answers with the container's slots ("containers:state").
--   * you click a container slot -> your game works out the result with the stack on your pointer, and asks the server to make
--     that exact change ("containers:set": slot X holds A, make it B). The server only does it if the slot still holds A (someone
--     else may have used the chest), answers "ok" or "deny" with the real contents, and tells the other viewers.
--   * singleplayer and a hosted game use the same messages (they reach your own world on the next frame), so there is one path.
-- Your own inventory (storage and hotbar) belongs to your game, as everywhere in this engine: the server guards the container (reach,
-- the slot's content, what a slot accepts), not what a modified game does with its own stacks.
--
-- A container's screen can be set in containers.register: screen = { title = "Chest", slots = { { list, i, x, y }, ... } (picture
-- units, 18 apart), draw = function(ctx) end }. Without slots, every list is laid out as rows of 9. ctx = { x, y, s, ui = state.ui }.
-- accepts = { list = function(item) return true/false end } says what a list takes (a furnace's output takes nothing).

local containers = require("containers")

local SLOT, STEP = 16, 18
local PIC_W = 176
local is_server = engine.is_server and engine.is_server() or false

-- --- messages as text: fields joined with "|", values percent-escaped ---
local function esc(s) return (tostring(s):gsub("[%%|~;:,=\n]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
local function split(s, sep)
    local out, from = {}, 1
    while true do
        local i = s:find(sep, from, true)
        if not i then out[#out + 1] = s:sub(from); break end
        out[#out + 1] = s:sub(from, i - 1); from = i + #sep
    end
    return out
end

local function encode_state(x, y, z, block, data, ui, open)
    local lists = {}
    for name, l in pairs(data.lists) do
        local slots = {}
        for i, s in ipairs(l) do slots[i] = (s.item ~= "" and s.count > 0) and (esc(s.item) .. "," .. s.count .. "," .. esc(s.meta or "")) or "" end
        lists[#lists + 1] = esc(name) .. ":" .. table.concat(slots, ";")
    end
    table.sort(lists)
    local vals = {}
    for k, v in pairs(ui or {}) do vals[#vals + 1] = esc(k) .. "=" .. esc(v) end
    table.sort(vals)
    return table.concat({ open and "1" or "0", x .. "," .. y .. "," .. z, esc(block), table.concat(lists, "~"), table.concat(vals, ";") }, "|")
end

local function decode_state(msg)
    local f = split(msg, "|")
    local st = { open = f[1] == "1", block = unesc(f[3] or ""), lists = {}, ui = {} }
    local p = split(f[2] or "0,0,0", ",")
    st.x, st.y, st.z = tonumber(p[1]) or 0, tonumber(p[2]) or 0, tonumber(p[3]) or 0
    if f[4] and f[4] ~= "" then
        for _, ls in ipairs(split(f[4], "~")) do
            local name, rest = ls:match("^([^:]*):(.*)$")
            if name then
                local slots = {}
                for i, sv in ipairs(split(rest, ";")) do
                    if sv == "" then slots[i] = { item = "", count = 0 }
                    else local a = split(sv, ","); slots[i] = { item = unesc(a[1]), count = tonumber(a[2]) or 0, meta = a[3] ~= "" and unesc(a[3] or "") or nil } end
                end
                st.lists[unesc(name)] = slots
            end
        end
    end
    if f[5] and f[5] ~= "" then for _, kv in ipairs(split(f[5], ";")) do local k, v = kv:match("^([^=]*)=(.*)$"); if k then st.ui[unesc(k)] = tonumber(unesc(v)) or unesc(v) end end end
    return st
end

local function pos_of(s) local p = split(s, ","); return tonumber(p[1]), tonumber(p[2]), tonumber(p[3]) end

-- ===========================================================================
-- The server's half (where the world runs)
-- ===========================================================================
local viewers = {}          -- player -> { x, y, z, block }
local REACH = 8

local function player_pos(name)
    for _, p in ipairs(engine.get_online_players and engine.get_online_players() or {}) do
        if p.name == name then return p.x, p.y, p.z end
    end
end

local function in_reach(name, x, y, z)
    local px, py, pz = player_pos(name)
    if not px then return true end                         -- (unknown: don't block)
    local dx, dy, dz = px - (x + 0.5), py + 1 - (y + 0.5), pz - (z + 0.5)
    return dx * dx + dy * dy + dz * dz <= REACH * REACH
end

local function ui_state(x, y, z, block)
    local def = containers.defs[block]
    if def and def.ui_state then return def.ui_state(x, y, z) end
    return {}
end

local function send_state(name, x, y, z, open)
    local block = engine.get_block_name(x, y, z)
    local data = engine.get_block_data(x, y, z) or { values = {}, lists = {} }
    engine.send_to_player(name, "containers:state", encode_state(x, y, z, block, data, ui_state(x, y, z, block), open))
end

local function others_see(x, y, z, except)
    for name, v in pairs(viewers) do
        if name ~= except and v.x == x and v.y == y and v.z == z then send_state(name, x, y, z, false) end
    end
end

local function valid_container(x, y, z)
    local block = engine.get_block_name(x, y, z)
    return containers.defs[block] and block or nil
end

local function server_open(name, msg)
    local x, y, z = pos_of(msg)
    if not (x and y and z) or not valid_container(x, y, z) or not in_reach(name, x, y, z) then return end
    viewers[name] = { x = x, y = y, z = z }
    local h = containers.at(x, y, z)
    local def = containers.defs[engine.get_block_name(x, y, z)]
    for list, n in pairs(def.lists) do if h:size(list) == 0 then h:resize(list, n) end end
    send_state(name, x, y, z, true)
end

-- containers:set  "x,y,z|list|i|exp_item,exp_count|new_item,new_count,new_meta|rid"
local function server_set(name, msg)
    local f = split(msg, "|")
    local x, y, z = pos_of(f[1] or "")
    local list, i = unesc(f[2] or ""), tonumber(f[3])
    local rid = f[6] or "0"
    local function answer(ok) engine.send_to_player(name, "containers:result", rid .. "|" .. (ok and "ok" or "deny") .. "|" .. (function()
        local block = engine.get_block_name(x or 0, y or 0, z or 0)
        local data = engine.get_block_data(x or 0, y or 0, z or 0) or { values = {}, lists = {} }
        return encode_state(x or 0, y or 0, z or 0, block, data, ui_state(x or 0, y or 0, z or 0, block), false)
    end)()) end
    local block = x and y and z and valid_container(x, y, z)
    if not block or not i or not in_reach(name, x, y, z) then return answer(false) end
    local def = containers.defs[block]
    local h = containers.at(x, y, z)
    local cur_item, cur_count = h:stack(list, i)
    local e = split(f[4] or ",0", ",")
    if (cur_item or "") ~= unesc(e[1] or "") or (cur_count or 0) ~= (tonumber(e[2]) or 0) then return answer(false) end   -- someone else changed it
    local n = split(f[5] or ",0,", ",")
    local new_item, new_count, new_meta = unesc(n[1] or ""), math.floor(tonumber(n[2]) or 0), (n[3] and n[3] ~= "") and unesc(n[3]) or nil
    if new_item ~= "" and new_count > 0 then
        if (engine.get_block_id(new_item) or 0) == 0 or new_count > math.max(containers.max_stack(new_item), 1) then return answer(false) end
        local accepts = def.accepts and def.accepts[list]
        if accepts and new_item ~= (cur_item or "") and not accepts(new_item) then return answer(false) end
        if accepts and new_item == cur_item and new_count > (cur_count or 0) and not accepts(new_item) then return answer(false) end
    end
    if not h:set_stack(list, i, new_item, new_count, new_meta) then return answer(false) end
    answer(true)
    others_see(x, y, z, name)
end

local function server_close(name) viewers[name] = nil end

-- furnaces and other things that change by themselves: viewers get the state twice a second
local push_timer = 0
local function server_tick(dt)
    if next(viewers) == nil then return end
    push_timer = push_timer + dt
    if push_timer < 0.5 then return end
    push_timer = 0
    for name, v in pairs(viewers) do
        if not valid_container(v.x, v.y, v.z) then viewers[name] = nil; engine.send_to_player(name, "containers:state", encode_state(v.x, v.y, v.z, "air", { lists = {} }, {}, false))
        else send_state(name, v.x, v.y, v.z, false) end
    end
end

-- ===========================================================================
-- Your game's half
-- ===========================================================================
local S = nil              -- the open screen: { x, y, z, block, lists, ui, held, rid, pending }
local rid_counter = 0

local function stack_max(item)
    if survival and survival.inventory and survival.inventory.stack_max then return survival.inventory.stack_max(item) end
    return containers.max_stack(item)
end

-- your own inventory: storage 1..27 (survival) and the hotbar "h1".. : id -> { name, count } or nil
local function p_get(id)
    if type(id) == "number" then
        local n, c = survival.inventory.get(id)
        if n and n ~= "" and c > 0 then return { name = n, count = c } end
        return nil
    end
    local n, c = hotbar.get_slot(tonumber(id:sub(2)))
    if n and n ~= "" and c > 0 then return { name = n, count = c } end
end
local function p_set(id, s)
    if s and s.count <= 0 then s = nil end
    if type(id) == "number" then survival.inventory.set(id, s and s.name or "", s and s.count or 0)
    else hotbar.set_slot(tonumber(id:sub(2)), s and s.name or "", s and s.count or 0) end
end
local function has_storage() return survival and survival.inventory and survival.inventory.size and survival.inventory.get end

-- hotbar first, then storage; returns what did not fit
local function give(item, count)
    for i = 1, hotbar.get_slot_count() do
        local s = p_get("h" .. i)
        if count > 0 and (not s or (s.name == item and s.count < stack_max(item))) then
            local n = math.min(count, stack_max(item) - (s and s.count or 0))
            p_set("h" .. i, { name = item, count = (s and s.count or 0) + n }); count = count - n
        end
    end
    if count > 0 and has_storage() then count = survival.inventory.add(item, count) end
    return count
end
local function room_for(item, count)
    local free = 0
    local function scan(id) local s = p_get(id); if not s then free = free + stack_max(item) elseif s.name == item then free = free + (stack_max(item) - s.count) end end
    for i = 1, hotbar.get_slot_count() do scan("h" .. i) end
    if has_storage() then for i = 1, survival.inventory.size() do scan(i) end end
    return math.min(count, free)
end

local function c_slot(list, i) local l = S.lists[list]; local s = l and l[i]; if s and s.item ~= "" and s.count > 0 then return { name = s.item, count = s.count, meta = s.meta } end end
local function c_accepts(list, item)
    local def = containers.defs[S.block]
    local fn = def and def.accepts and def.accepts[list]
    return not fn or fn(item)
end

-- what a click does with the stack on the pointer: returns new slot, new held (or nil, nil when nothing changes)
local function compute(slot, held, button, accepts)
    local function copy(s) return s and { name = s.name, count = s.count, meta = s.meta } end
    slot, held = copy(slot), copy(held)
    local before = (slot and slot.name or "") .. (slot and slot.count or 0) .. (held and held.name or "") .. (held and held.count or 0)
    if button == "left" then
        if not held then if slot then held, slot = slot, nil end
        elseif not slot then
            if not accepts(held.name) then return end
            local n = math.min(held.count, stack_max(held.name)); slot = { name = held.name, count = n, meta = held.meta }; held.count = held.count - n
            if held.count <= 0 then held = nil end
        elseif slot.name == held.name and (slot.meta or "") == (held.meta or "") then
            if not accepts(held.name) then return end
            local n = math.min(held.count, stack_max(slot.name) - slot.count)
            if n <= 0 then return end
            slot.count, held.count = slot.count + n, held.count - n
            if held.count <= 0 then held = nil end
        else
            if not accepts(held.name) or held.count > stack_max(held.name) then return end
            slot, held = held, slot
        end
    else
        if not held then
            if slot then local take = math.ceil(slot.count / 2); held = { name = slot.name, count = take, meta = slot.meta }; slot.count = slot.count - take; if slot.count <= 0 then slot = nil end end
        elseif not slot then
            if not accepts(held.name) then return end
            slot = { name = held.name, count = 1, meta = held.meta }; held.count = held.count - 1; if held.count <= 0 then held = nil end
        elseif slot.name == held.name and (slot.meta or "") == (held.meta or "") and slot.count < stack_max(slot.name) then
            if not accepts(held.name) then return end
            slot.count = slot.count + 1; held.count = held.count - 1; if held.count <= 0 then held = nil end
        else return end
    end
    local after = (slot and slot.name or "") .. (slot and slot.count or 0) .. (held and held.name or "") .. (held and held.count or 0)
    if before == after then return end
    return slot, held, true
end

local function send_set(list, i, old, new)
    rid_counter = rid_counter + 1
    local msg = table.concat({ S.x .. "," .. S.y .. "," .. S.z, esc(list), tostring(i),
        esc(old and old.name or "") .. "," .. (old and old.count or 0),
        esc(new and new.name or "") .. "," .. (new and new.count or 0) .. "," .. esc(new and new.meta or ""), tostring(rid_counter) }, "|")
    if engine.send_to_server("containers:set", msg) then S.pending = rid_counter; return true end
    return false
end

-- --- clicks on the container's slots ---
local function click_container(list, i, button, shift)
    if S.pending then return end                              -- one change at a time
    local slot = c_slot(list, i)
    if shift then                                              -- to your inventory
        if not slot then return end
        local n = room_for(slot.name, slot.count)
        if n <= 0 then return end
        local left = slot.count - n
        S.snapshot = { held = S.held and { name = S.held.name, count = S.held.count, meta = S.held.meta }, quick = { name = slot.name, count = n } }
        S.lists[list][i] = left > 0 and { item = slot.name, count = left, meta = slot.meta } or { item = "", count = 0 }
        send_set(list, i, slot, left > 0 and { name = slot.name, count = left, meta = slot.meta } or nil)
        return
    end
    local ns, nh = compute(slot, S.held, button, function(item) return c_accepts(list, item) end)
    if ns == nil and nh == nil and not slot and not S.held then return end
    local ok_change = (ns ~= nil or nh ~= nil) or false
    if not ok_change then return end
    S.snapshot = { held = S.held and { name = S.held.name, count = S.held.count, meta = S.held.meta } }
    S.held = nh
    S.lists[list][i] = ns and { item = ns.name, count = ns.count, meta = ns.meta } or { item = "", count = 0 }
    send_set(list, i, slot, ns)
end

-- shift-click one of your own stacks: into the container (the list it belongs in, stacks merged first)
local function quick_to_container(id)
    if S.pending then return end
    local s = p_get(id)
    if not s then return end
    local def = containers.defs[S.block] or {}
    local order, first = {}, nil
    if def.quick_list then first = def.quick_list(s.name) end
    if first and S.lists[first] then order[1] = first end
    local rest = {}
    for name in pairs(S.lists) do if name ~= first then rest[#rest + 1] = name end end
    table.sort(rest)
    for _, name in ipairs(rest) do order[#order + 1] = name end
    for _, list in ipairs(order) do
        if c_accepts(list, s.name) then
            local l = S.lists[list]
            local target
            for i = 1, #l do local c = c_slot(list, i); if c and c.name == s.name and (c.meta or "") == (s.meta or "") and c.count < stack_max(s.name) then target = i; break end end
            if not target then for i = 1, #l do if not c_slot(list, i) then target = i; break end end end
            if target then
                local cur = c_slot(list, target)
                local n = math.min(s.count, stack_max(s.name) - (cur and cur.count or 0))
                if n > 0 then
                    S.snapshot = { held = S.held and { name = S.held.name, count = S.held.count, meta = S.held.meta }, removed = { id = id, stack = { name = s.name, count = s.count } } }
                    S.lists[list][target] = { item = s.name, count = (cur and cur.count or 0) + n, meta = s.meta }
                    S.moved = { id = id, n = n }
                    send_set(list, target, cur, { name = s.name, count = (cur and cur.count or 0) + n, meta = s.meta })
                    return
                end
            end
        end
    end
end

local function click_player(id, button, shift)
    if shift then return quick_to_container(id) end
    local s = p_get(id)
    local ns, nh = compute(s, S.held, button, function() return true end)
    if ns == nil and nh == nil then return end
    p_set(id, ns); S.held = nh
end

-- --- the window: a ui_kit form (lualib/ui_kit.lua), so it looks and behaves like the other engine screens ---
-- Slots are placed in picture units (16 = one slot, 18 apart) and drawn with f:item (1 kit unit = 16 picture units).
local kit = require("ui_kit")
local K = 1 / SLOT

local function layout()
    local def = containers.defs[S.block] or {}
    local sc = def.screen or {}
    local rects, top = {}, 4
    if sc.slots then
        top = 0
        for _, sl in ipairs(sc.slots) do rects[#rects + 1] = { kind = "c", list = sl[1], i = sl[2], x = sl[3], y = sl[4] }; top = math.max(top, sl[4] + SLOT + 4) end
        top = math.max(top, sc.height or 0)
    else
        local names = {}
        for name in pairs(S.lists) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local n = #S.lists[name]
            for i = 1, n do rects[#rects + 1] = { kind = "c", list = name, i = i, x = 8 + ((i - 1) % 9) * STEP, y = top + math.floor((i - 1) / 9) * STEP } end
            top = top + math.ceil(n / 9) * STEP + 4
        end
    end
    local sy = top + 11
    local storage = has_storage() and survival.inventory.size() or 0
    local rows = math.ceil(storage / 9)
    for i = 1, storage do rects[#rects + 1] = { kind = "p", id = i, x = 8 + ((i - 1) % 9) * STEP, y = sy + math.floor((i - 1) / 9) * STEP } end
    local hy = sy + rows * STEP + (rows > 0 and 4 or 0)
    for i = 1, math.min(9, hotbar.get_slot_count()) do rects[#rects + 1] = { kind = "p", id = "h" .. i, x = 8 + (i - 1) * STEP, y = hy } end
    return { rects = rects, sy = sy, h = hy + STEP }
end

local form
local function close_screen(tell_server)
    if not S then return end
    local was = S
    if S.held then local left = give(S.held.name, S.held.count); if left > 0 and engine.drop_item then engine.drop_item(S.held.name, left) end end
    if tell_server then engine.send_to_server("containers:close", S.x .. "," .. S.y .. "," .. S.z) end
    S = nil
    if form and form:is_open() then form:close() end
end

local function describe(name)
    return (engine.get_block_description and engine.get_block_description(name)) or (name:gsub("_", " "))
end

form = kit.form{
    id = "containers:screen", width = PIC_W * K, height = 10, title = nil, close_on_click_outside = false,
    on_close = function() if S then close_screen(true) end end,
    draw = function(f)
        if not S then f:close(); return end
        local def = containers.defs[S.block] or {}
        local sc = def.screen or {}
        local L = layout()
        f:label(0.5, 0, sc.title or def.description or S.block, { size = 0.55 })
        f:label(0.5, (L.sy - 11) * K, "Inventory", { size = 0.45 })
        local hover
        for _, r in ipairs(L.rects) do
            local stack
            if r.kind == "c" then stack = c_slot(r.list, r.i) else stack = p_get(r.id) end     -- (not "a and b or c": an empty slot is nil)
            local click = f:item(r.x * K, r.y * K, 1, stack and stack.name or nil,
                { id = (r.kind == "c" and (r.list .. r.i) or ("p" .. tostring(r.id))), count = stack and stack.count or nil,
                  tooltip = stack and describe(stack.name) or nil })
            if click then
                if r.kind == "c" then click_container(r.list, r.i, click.button, click.shift) else click_player(r.id, click.button, click.shift) end
            end
        end
        if sc.draw then
            local ox, oy = f:px(0, 0)
            sc.draw({ x = ox, y = oy, s = f.u * K, ui = S.ui })
        end
        if S.held then                                              -- the stack on the pointer
            local size = f.u * 0.9
            ui.draw_block_icon(S.held.name, f.mx - size / 2, f.my - size / 2, size)
            if S.held.count > 1 then ui.draw_text(tostring(S.held.count), f.mx + size * 0.1, f.my + size * 0.1, f.u * 0.016, 1, 1, 1) end
        end
    end,
}

local function show_screen()
    local L = layout()
    form.height = L.h * K + 0.5
    if not form:is_open() then form:open({}) end
end

-- --- messages ---
local function apply_state(st)
    if not S then return end
    S.lists, S.ui = st.lists, st.ui
    if not containers.defs[st.block] then close_screen(true) end
end

local previous_server_message = on_server_message
function on_server_message(channel, data, ...)
    if channel == "containers:state" then
        local st = decode_state(data)
        if st.open then
            if S then S.held = S.held else S = { held = nil } end
            S.x, S.y, S.z, S.block, S.pending, S.snapshot = st.x, st.y, st.z, st.block, nil, nil
            S.lists, S.ui = st.lists, st.ui
            show_screen()
        elseif S and st.x == S.x and st.y == S.y and st.z == S.z then
            if not S.pending then apply_state(st) end
        end
        return
    elseif channel == "containers:result" then
        local rid, verdict, rest = data:match("^(%d+)|(%a+)|(.*)$")
        if S and tonumber(rid) == S.pending then
            local st = decode_state(rest)
            if verdict == "ok" then
                if S.moved then local s = p_get(S.moved.id); if s then s.count = s.count - S.moved.n; p_set(S.moved.id, s.count > 0 and s or nil) end end
                if S.snapshot and S.snapshot.quick then give(S.snapshot.quick.name, S.snapshot.quick.count) end
            else
                if S.snapshot then S.held = S.snapshot.held end             -- the change did not happen: the pointer is as it was
            end
            S.pending, S.snapshot, S.moved = nil, nil, nil
            S.lists, S.ui = st.lists, st.ui
        end
        return
    end
    if previous_server_message then return previous_server_message(channel, data, ...) end
end

local previous_mod_message = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "containers:open" then return server_open(name, data)
    elseif channel == "containers:set" then return server_set(name, data)
    elseif channel == "containers:close" then return server_close(name) end
    if previous_mod_message then return previous_mod_message(name, channel, data, ...) end
end

local previous_update = on_update
function on_update(dt, ...)
    server_tick(dt)
    if previous_update then return previous_update(dt, ...) end
end

local previous_leave = on_player_leave
function on_player_leave(name, ...)
    viewers[name] = nil
    if previous_leave then return previous_leave(name, ...) end
end

-- right-click on a container: ask the server to open it (the plain "contents in chat" answer is not needed any more)
containers.on_open(function(x, y, z, block, player)
    if S then return true end
    return engine.send_to_server("containers:open", x .. "," .. y .. "," .. z) and true or false
end)

containers.screen_loaded = true
