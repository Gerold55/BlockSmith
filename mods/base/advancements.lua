-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- advancements.lua - the advancement (achievement) API
-- ---------------------------------------------------------------------------
-- An advancement is a goal with a title, an icon and one or more CRITERIA. A criterion is
-- met when something happens that matches it: a block is broken, an item is picked up, the
-- player enters a biome, or your own mod says so. When all are met (or enough, see
-- `requirements`) the advancement is done: a toast shows, the player may get a reward, and it
-- is remembered with the world. Advancements can have a parent, which makes a tree; the
-- /advancements screen shows the trees.
--
--   advancements.register(id, def)          -- id like "mymod:story/root"; def below
--   advancements.register_json(file [, id]) -- the same as a .json file in your mod (read while it loads)
--   advancements.trigger(player, trigger, data)
--        -- something happened. player: a name, or "*" / nil for the local player. data: a table
--           describing it. Every criterion with that trigger whose conditions fit is met.
--   advancements.grant(player, id [, criterion]) -> true if it newly completed
--   advancements.revoke(player, id [, criterion]), advancements.reset(player)
--   advancements.has(player, id) -> bool;  advancements.progress(player, id) -> done, total
--   advancements.completed(player) -> { id, ... };  advancements.list() -> { id, ... }
--   advancements.get(id) -> its definition
--   advancements.on_grant(function(player, id, def) end)
--   advancements.register_trigger(name [, function(conditions, data) -> bool])
--   advancements.open()                      -- the screen (also: /advancements)
--
-- The definition:
--   title, description, icon = "block_or_item", frame = "task" | "goal" | "challenge",
--   parent = "mymod:story/root", hidden = true (not shown until done), announce = false (no toast),
--   criteria = { name = { trigger = "block_broken", conditions = { block = "log_oak" } }, ... },
--   requirements = { { "a", "b" }, { "c" } }    (every group needs one of its criteria; default: all)
--   rewards = { items = { { "bread", 3 } }, callback = function(player, id) end }
--
-- Built-in triggers (data fields in brackets): block_broken [block, x, y, z], block_placed [block, x, y, z],
-- inventory_changed [item, count] (the hotbar), item_used [item, block] (right-click), location
-- [biome, dimension, x, y, z] (twice a second), tick [seconds] (once a second). Conditions: a value
-- must match; a list matches any of its values; a text with * matches any ending ("log_*");
-- { min = 3, max = 9 } is a range.
--
-- Works where the world runs (singleplayer, a hosted game, a dedicated server). Progress is
-- saved with the world, per player. On a server, a player's game receives the state to show the
-- screen. Rewards of items go to the local player; use rewards.callback for other players.

advancements = advancements or {}

local ok_json, json = pcall(require, "json")
if not ok_json then json = nil end
if rawget(engine, "read_mod_file") == nil and structure and structure.read_mod_file then engine.read_mod_file = structure.read_mod_file end

local defs, order = {}, {}
local by_trigger = {}            -- trigger -> { { id =, crit =, cond = }, ... }
local matchers = {}              -- trigger -> custom matcher
local listeners = {}
local progress = {}              -- player -> id -> { crit = { name = true }, done = bool }
local loaded = {}                -- player -> true once read from storage
local FRAMES = { task = true, goal = true, challenge = true }

-- texts in the player's language (lang.lua): the engine's in mods/base/lang/, a game's own as
-- "advancement.<id>.title" and "advancement.<id>.description" in its lang files
local function L(key, default, ...)
    if lang and lang.t_or then return lang.t_or(key, default, ...) end
    if select("#", ...) > 0 then return (default:gsub("%%d", tostring((...)))) end
    return default
end
local function title_of(d) return L("advancement." .. d.id .. ".title", d.title) end
local function desc_of(d) return L("advancement." .. d.id .. ".description", d.description) end

local function authority() return not engine.is_authority or engine.is_authority() end
local function local_name() return (engine.get_player_name and engine.get_player_name()) or "player" end
local function who(p) if p == nil or p == "*" then return local_name() end return p end

-- ---------------------------------------------------------------------------
-- Registering
-- ---------------------------------------------------------------------------
function advancements.register(id, def)
    if type(id) ~= "string" or id == "" or id:find("[|\n]") then error("advancements.register(id, def): an id like \"mymod:story/root\"", 2) end
    if type(def) ~= "table" then error("advancements.register " .. id .. ": a definition table", 2) end
    local d = {
        id = id, title = def.title or id, description = def.description or "", icon = def.icon or "stick",
        frame = FRAMES[def.frame] and def.frame or "task", parent = def.parent, hidden = def.hidden and true or false,
        announce = def.announce ~= false, criteria = {}, rewards = def.rewards or {},
    }
    local names = {}
    for name, c in pairs(def.criteria or {}) do
        if type(c) ~= "table" or type(c.trigger) ~= "string" then error("advancements.register " .. id .. ": criterion '" .. name .. "' needs a trigger", 2) end
        d.criteria[name] = { trigger = c.trigger, conditions = c.conditions or {} }
        names[#names + 1] = name
    end
    table.sort(names)
    if #names == 0 then d.criteria["done"] = { trigger = "never", conditions = {} }; names[1] = "done" end   -- granted by hand
    d.names = names
    d.requirements = def.requirements
    if not d.requirements then
        d.requirements = {}
        for i, n in ipairs(names) do d.requirements[i] = { n } end
    end
    if not defs[id] then order[#order + 1] = id end
    defs[id] = d
    -- the trigger index
    for _, list in pairs(by_trigger) do
        for i = #list, 1, -1 do if list[i].id == id then table.remove(list, i) end end
    end
    for _, n in ipairs(names) do
        local c = d.criteria[n]
        by_trigger[c.trigger] = by_trigger[c.trigger] or {}
        table.insert(by_trigger[c.trigger], { id = id, crit = n, cond = c.conditions })
    end
    return true
end

-- A .json advancement:
--   { "parent": "...", "display": { "title": "", "description": "", "icon": "block", "frame": "task",
--       "hidden": false, "announce_to_chat": true },
--     "criteria": { "name": { "trigger": "block_broken", "conditions": { "block": "log_oak" } } },
--     "requirements": [["name"]],
--     "rewards": { "items": [ { "item": "bread", "count": 2 } ] } }
function advancements.register_json(file, id)
    if not json then error("advancements.register_json: lualib/json.lua is missing", 2) end
    local text, why = engine.read_mod_file(file)
    if not text then error("advancements.register_json: " .. tostring(why), 2) end
    local j, err = json.decode(text)
    if not j then error("advancements.register_json " .. file .. ": " .. tostring(err), 2) end
    local disp = j.display or {}
    local def = { title = disp.title, description = disp.description, frame = disp.frame, hidden = disp.hidden,
                  icon = type(disp.icon) == "table" and (disp.icon.item or disp.icon.block) or disp.icon,
                  announce = disp.announce_to_chat, parent = j.parent, criteria = j.criteria, requirements = j.requirements }
    if j.rewards and type(j.rewards.items) == "table" then
        def.rewards = { items = {} }
        for i, it in ipairs(j.rewards.items) do
            def.rewards.items[i] = type(it) == "table" and { it.item or it[1], it.count or it[2] or 1 } or { it, 1 }
        end
    end
    local name = id or j.id or ("json:" .. (file:match("([^/]+)%.json$") or file))
    advancements.register(name, def)
    return name
end

function advancements.register_trigger(name, matcher) matchers[name] = matcher or true end
function advancements.get(id) return defs[id] end
function advancements.list() local out = {} for i, id in ipairs(order) do out[i] = id end return out end
function advancements.on_grant(fn) listeners[#listeners + 1] = fn end

-- ---------------------------------------------------------------------------
-- Progress, saved with the world
-- ---------------------------------------------------------------------------
local function key_of(player) return "advancements:" .. player end

local function encode(p)
    local lines = {}
    for id, st in pairs(p) do
        local crit = {}
        for c in pairs(st.crit) do crit[#crit + 1] = c end
        table.sort(crit)
        lines[#lines + 1] = id .. "|" .. table.concat(crit, ",") .. "|" .. (st.done and "1" or "0")
    end
    table.sort(lines)
    return table.concat(lines, "\n")
end
local function decode(text)
    local p = {}
    for line in (text or ""):gmatch("[^\n]+") do
        local id, crit, done = line:match("^(.-)|(.-)|(%d)$")
        if id then
            local st = { crit = {}, done = done == "1" }
            for c in crit:gmatch("[^,]+") do st.crit[c] = true end
            p[id] = st
        end
    end
    return p
end

local function state_of(player)
    if not loaded[player] then
        loaded[player] = true
        if authority() and engine.get_storage then progress[player] = decode(engine.get_storage(key_of(player))) end
        progress[player] = progress[player] or {}
    end
    return progress[player]
end
local function save(player)
    if authority() and engine.set_storage then engine.set_storage(key_of(player), encode(progress[player] or {})) end
end

-- Joined games: whoever runs the world (a dedicated server, or the player hosting) sends them their state
local function send_state(player)
    if engine.send_to_player and authority() and (player ~= local_name() or (engine.is_server and engine.is_server())) then engine.send_to_player(player, "advancements", encode(state_of(player))) end
end

local function groups_done(d, st)
    local n = 0
    for _, group in ipairs(d.requirements) do
        for _, c in ipairs(group) do if st.crit[c] then n = n + 1 break end end
    end
    return n, #d.requirements
end

function advancements.has(player, id) local st = state_of(who(player))[id]; return st ~= nil and st.done end
-- one criterion of an advancement: has this player met it?
function advancements.has_criterion(player, id, criterion)
    local st = state_of(who(player))[id]
    return st ~= nil and st.crit[criterion] == true
end
function advancements.progress(player, id)
    local d = defs[id]
    if not d then return 0, 0 end
    local st = state_of(who(player))[id]
    if not st then return 0, #d.requirements end
    return groups_done(d, st)
end
function advancements.completed(player)
    local out = {}
    for _, id in ipairs(order) do if advancements.has(player, id) then out[#out + 1] = id end end
    return out
end

-- ---------------------------------------------------------------------------
-- The toast
-- ---------------------------------------------------------------------------
local FRAME_TEXT = { task = "Advancement made!", goal = "Goal reached!", challenge = "Challenge complete!" }
local function frame_text(frame) return L("advancements." .. (FRAME_TEXT[frame] and frame or "task"), FRAME_TEXT[frame] or FRAME_TEXT.task) end
local FRAME_COLOR = { task = { 1, 0.95, 0.4 }, goal = { 1, 0.75, 0.3 }, challenge = { 0.8, 0.5, 1 } }

local function toast(player, d)
    if not hud or not hud.show then return end
    hud.show(player, "advancement:" .. d.id, { type = "advancement", adv = d.id, title = d.title, frame = d.frame, icon = d.icon,
                                                position = "top_right", duration = 6 })
end

local spoken = {}          -- toast id -> when the narrator last read it
if hud and hud.register_type then
    hud.register_type("advancement", {
        size = function(p, ctx)
            local s = (hud.style and hud.style.scale or 0.5) * 2      -- (hud.style.scale is 0.5 for a toast's "1")
            return 190 * s, 36 * s
        end,
        draw = function(p, x, y, w, h, ctx)
            local s = (hud.style and hud.style.scale or 0.5) * 2
            -- the narrator reads a new toast once (it is drawn every frame for a few seconds)
            if narrator and narrator.say and ui and ui.get_time then
                local now = ui.get_time()
                if now - (spoken[p.adv] or -100) > 30 then
                    spoken[p.adv] = now
                    narrator.say(frame_text(p.frame) .. " " .. L("advancement." .. tostring(p.adv) .. ".title", tostring(p.title or "")), { category = "event" })
                end
            end
            hud.panel(x, y, w, h, ctx.alpha * 0.9)
            local c = FRAME_COLOR[p.frame] or FRAME_COLOR.task
            if ui.draw_block_icon then ui.draw_block_icon(p.icon or "stick", x + 6 * s, y + (h - 24 * s) / 2, 24 * s) end
            hud.draw_text(frame_text(p.frame), x + 36 * s, y + 4 * s, 0.4 * s, c[1], c[2], c[3], ctx.alpha)
            hud.draw_text(L("advancement." .. tostring(p.adv) .. ".title", tostring(p.title or "")), x + 36 * s, y + 17 * s, 0.5 * s, 1, 1, 1, ctx.alpha)
        end,
    })
end

-- ---------------------------------------------------------------------------
-- Granting
-- ---------------------------------------------------------------------------
local function complete(player, d)
    local st = state_of(player)[d.id]
    st.done = true
    save(player)
    if d.announce then
        toast(player, d)
        if engine.message_player then engine.message_player(player, frame_text(d.frame) .. " [" .. title_of(d) .. "]") end
    end
    local r = d.rewards
    if r.items and engine.give_item then
        for _, it in ipairs(r.items) do engine.give_item(it[1], it[2] or 1) end
    end
    if type(r.callback) == "function" then pcall(r.callback, player, d.id) end
    for _, fn in ipairs(listeners) do pcall(fn, player, d.id, d) end
    send_state(player)
end

function advancements.grant(player, id, crit)
    player = who(player)
    local d = defs[id]
    if not d then return false, "no advancement " .. tostring(id) end
    local all = state_of(player)
    local st = all[id] or { crit = {}, done = false }
    all[id] = st
    if st.done then return false end
    if crit then
        if not d.criteria[crit] then return false, "no criterion " .. crit end
        st.crit[crit] = true
    else
        for _, n in ipairs(d.names) do st.crit[n] = true end
    end
    save(player)
    local done, total = groups_done(d, st)
    if done >= total then complete(player, d) return true end
    send_state(player)
    return false
end

function advancements.revoke(player, id, crit)
    player = who(player)
    local all = state_of(player)
    local st = all[id]
    if not st then return false end
    if crit then st.crit[crit] = nil; st.done = false else all[id] = nil end
    save(player); send_state(player)
    return true
end
function advancements.reset(player)
    player = who(player)
    progress[player] = {}; loaded[player] = true
    save(player); send_state(player)
end

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------
local function value_matches(want, got)
    if type(want) == "table" then
        if want.min ~= nil or want.max ~= nil then
            return type(got) == "number" and (want.min == nil or got >= want.min) and (want.max == nil or got <= want.max)
        end
        for _, w in ipairs(want) do if value_matches(w, got) then return true end end
        return false
    end
    if type(want) == "string" and want:find("*", 1, true) and type(got) == "string" then
        local pat = "^" .. want:gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0"):gsub("%*", ".*") .. "$"
        return got:find(pat) ~= nil
    end
    return want == got
end
local function conditions_match(trigger, cond, data)
    local custom = matchers[trigger]
    if type(custom) == "function" then return custom(cond, data) end
    for k, want in pairs(cond) do
        local got = data[k]
        if got == nil or not value_matches(want, got) then return false end
    end
    return true
end

function advancements.trigger(player, trigger, data)
    if not authority() then return end
    local list = by_trigger[trigger]
    if not list then return end
    player = who(player)
    data = data or {}
    local all = state_of(player)
    for _, e in ipairs(list) do
        local st = all[e.id]
        if not (st and st.done) and not (st and st.crit[e.crit]) and conditions_match(trigger, e.cond, data) then
            advancements.grant(player, e.id, e.crit)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Built-in triggers: the engine's hooks, chained
-- ---------------------------------------------------------------------------
local previous_broken = on_block_broken
function on_block_broken(x, y, z, block, meta, player, ...)
    advancements.trigger(player, "block_broken", { block = block, x = x, y = y, z = z })
    if previous_broken then return previous_broken(x, y, z, block, meta, player, ...) end
end
local previous_placed = on_block_placed
function on_block_placed(x, y, z, block, player, ...)
    advancements.trigger(player, "block_placed", { block = block, x = x, y = y, z = z })
    if previous_placed then return previous_placed(x, y, z, block, player, ...) end
end
local fire   -- defined further down; the click hook below needs it
local previous_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    if not repeat_click and held and held ~= "" then fire("item_used", { item = held, block = block }) end
    if previous_click then return previous_click(x, y, z, block, held, sneaking, repeat_click, ...) end
    return false
end

-- Client-side triggers (hotbar, position, item use, the clock) are read from the local player. In singleplayer or a
-- hosted game they fire here; in a joined game they are sent to the server as "advancements:report" and the server
-- fires them for that player (after checking them), because only the server keeps the progress.
local joined_game = function() return engine.is_authority and not engine.is_authority() end
local function pack(t) local o = {} for k, v in pairs(t) do o[#o + 1] = k .. "=" .. tostring(v):gsub("[;=%%\n]", function(c) return string.format("%%%02X", c:byte()) end) end table.sort(o) return table.concat(o, ";") end
local function unpack_kv(text)
    local t = {}
    for k, v in tostring(text):gmatch("([^;=]+)=([^;]*)") do
        v = v:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
        t[k] = tonumber(v) or v
    end
    return t
end
function fire(trigger, data)
    if authority() then advancements.trigger("*", trigger, data)
    elseif engine.send_to_server and engine.is_in_game and engine.is_in_game() then
        engine.send_to_server("advancements:report", trigger .. "|" .. pack(data or {}))
    end
end

local clock, last_loc, last_tick, slots = 0, 0, 0, {}
local previous_update = on_update
function on_update(dt, ...)
    clock = clock + dt
    if engine.is_server and engine.is_server() then
        -- a server has no player of its own: the tick runs for each player online
        if clock - last_tick >= 1 and engine.get_online_players then
            last_tick = clock
            for _, p in ipairs(engine.get_online_players() or {}) do
                local n = type(p) == "table" and p.name or p
                if type(n) == "string" then advancements.trigger(n, "tick", { seconds = math.floor(clock) }) end
            end
        end
    elseif engine.is_in_game and engine.is_in_game() then
        -- the hotbar: something new in a slot
        if hotbar and hotbar.get_slot and hotbar.get_slot_count and clock - last_loc > 0.25 then
            for i = 1, hotbar.get_slot_count() do
                local name, count = hotbar.get_slot(i)
                local sig = name and name ~= "" and (name .. ":" .. tostring(count)) or ""
                if sig ~= slots[i] then
                    slots[i] = sig
                    if sig ~= "" then fire("inventory_changed", { item = name, count = count }) end
                end
            end
        end
        if clock - last_loc >= 0.5 then
            last_loc = clock
            if engine.get_player_position then
                local px, py, pz = engine.get_player_position()
                if px then
                    local data = { x = math.floor(px), y = math.floor(py), z = math.floor(pz),
                                   dimension = engine.get_player_dimension and engine.get_player_dimension(local_name()) or "overworld" }
                    if type(get_biome) == "function" then data.biome = get_biome(data.x, data.z) end
                    fire("location", data)
                end
            end
        end
        if clock - last_tick >= 1 then
            last_tick = clock
            if authority() then advancements.trigger("*", "tick", { seconds = math.floor(clock) }) end
        end
    end
    if previous_update then return previous_update(dt, ...) end
end

-- A joined game receives its advancements from the server
local remote = {}                  -- what the server last sent: id -> state
-- server side: a pull ("hello") and the client's reports
local report_seen, REPORTS = {}, { inventory_changed = true, location = true, item_used = true }
local previous_msg = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "advancements:hello" then send_state(name); return end
    if channel == "advancements:report" and authority() then
        local trig, rest = tostring(data):match("^([%w_]+)|(.*)$")
        local now = engine.clock()                       -- (mods have no `os`)
        if trig and REPORTS[trig] and (report_seen[name] or 0) < now + 5 then
            report_seen[name] = math.max(report_seen[name] or now, now) + 0.02   -- ~50 a second at most
            local d = unpack_kv(rest)
            if trig == "location" then
                local info = engine.get_player_info and engine.get_player_info(name)
                if type(info) == "table" and type(info.x) == "number" and type(d.x) == "number" and type(d.z) == "number"
                   and (math.abs(info.x - d.x) > 16 or math.abs(info.z - d.z) > 16) then return end
            end
            advancements.trigger(name, trig, d)
        end
        return
    end
    if previous_msg then return previous_msg(name, channel, data, ...) end
end
-- client side: the state the server sent
local previous_srv = on_server_message
function on_server_message(channel, data, ...)
    if channel == "advancements" then remote = decode(data); return end
    if previous_srv then return previous_srv(channel, data, ...) end
end
local asked = false
local previous_join_upd = on_update
function on_update(dt, ...)
    if not asked and joined_game() and engine.get_connection_status and (engine.get_connection_status() or {}).state == "joined" and engine.send_to_server then
        asked = true; engine.send_to_server("advancements:hello", "1")
    elseif asked and not (joined_game() and engine.is_in_game and engine.is_in_game()) then asked = false end
    if previous_join_upd then return previous_join_upd(dt, ...) end
end
local previous_join = on_player_join
function on_player_join(name, info, ...)
    if authority() then send_state(name) end
    if previous_join then return previous_join(name, info, ...) end
end

-- ---------------------------------------------------------------------------
-- Is there anything to show? Only a game that registers advancements (an advancements mod) gets the
-- screen, the /advancements command and the pause-menu button. Without one this file is just the API.
-- ---------------------------------------------------------------------------
function advancements.available() return #order > 0 end

local function view_state()
    if authority() then return state_of(local_name()) end
    return remote                       -- a joined game shows what the server sent
end

local function visible(d, st)
    if st[d.id] and st[d.id].done then return true end
    if d.hidden then return false end
    if not d.parent or not defs[d.parent] then return true end
    local ps = st[d.parent]
    return ps ~= nil and ps.done
end

local function roots()
    local out = {}
    for _, id in ipairs(order) do
        local d = defs[id]
        if not d.parent or not defs[d.parent] then out[#out + 1] = id end
    end
    return out
end
local function children_of(id)
    local out = {}
    for _, cid in ipairs(order) do if defs[cid].parent == id then out[#out + 1] = cid end end
    return out
end

-- Tree layout: depth is the column; a leaf takes the next row, a parent sits between its first and last child
local function layout(root)
    local pos, row = {}, 0
    local function walk(id, depth)
        local kids = children_of(id)
        if #kids == 0 then pos[id] = { col = depth, row = row }; row = row + 1; return end
        for _, k in ipairs(kids) do walk(k, depth + 1) end
        pos[id] = { col = depth, row = (pos[kids[1]].row + pos[kids[#kids]].row) / 2 }
    end
    walk(root, 0)
    local maxcol = 0
    for _, p in pairs(pos) do if p.col > maxcol then maxcol = p.col end end
    return pos, maxcol, math.max(0, row - 1)
end

-- ---------------------------------------------------------------------------
-- The screen: a slate frame with a row of tabs on top (one per tree) and a parchment map inside. Done
-- advancements are gold plates, the ones you can go for next are slate; goals and challenges glow.
-- Drag the map (or turn the wheel) to look around; hover a plate for the details.
-- ---------------------------------------------------------------------------
local PAL = {
    slate = { 0.19, 0.20, 0.22 }, slate_hi = { 0.34, 0.36, 0.39 }, slate_lo = { 0.09, 0.10, 0.11 },
    paper = { 0.74, 0.65, 0.47 }, paper_dark = { 0.60, 0.50, 0.34 },
    leaf = { 0.30, 0.62, 0.22 }, leaf_dark = { 0.16, 0.38, 0.14 },
    gold = { 0.96, 0.76, 0.18 }, gold_hi = { 1.0, 0.92, 0.55 }, gold_lo = { 0.55, 0.34, 0.06 },
    green = { 0.35, 1.0, 0.42 }, yellow = { 1.0, 0.92, 0.25 },
}
local function rgba(c, a) return c[1], c[2], c[3], a or 1 end
local function hash(x, y) local n = (x * 374761393 + y * 668265263) % 4294967296; n = ((n ~ (n >> 13)) * 1274126177) % 4294967296; return (n % 1000) / 1000 end

local cap
local function tsize(px)                        -- text scale giving capital letters `px` tall
    cap = cap or ((ui.text_height and ui.text_height(1)) or 14)
    if cap <= 0 then cap = 14 end
    return px / cap
end
local function twidth(s, scale) return ui.text_width and ui.text_width(s, scale) or (#s * 9 * scale) end
local function shadow_text(s, x, y, px, r, g, b, a, sh)
    local sc = tsize(px)
    ui.draw_text(s, x + (sh or 1), y + px + (sh or 1), sc, 0, 0, 0, (a or 1) * 0.8)
    ui.draw_text(s, x, y + px, sc, r, g, b, a or 1)
end
local function centered_text(s, cx, y, px, r, g, b, a, sh)
    shadow_text(s, cx - twidth(s, tsize(px)) / 2, y, px, r, g, b, a, sh)
end
local function wrap(text, px, maxw)
    local sc, lines, line = tsize(px), {}, ""
    for word in tostring(text):gmatch("%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if twidth(try, sc) > maxw and line ~= "" then lines[#lines + 1] = line; line = word else line = try end
    end
    if line ~= "" then lines[#lines + 1] = line end
    return lines
end

local function plate(x, y, n, frame, state, s)
    -- state: "done", "open" (can be earned now)
    local done = state == "done"
    local fill, hi, lo = PAL.slate_hi, { 0.50, 0.52, 0.56 }, PAL.slate_lo
    if done then fill, hi, lo = PAL.gold, PAL.gold_hi, PAL.gold_lo end
    local r = frame == "task" and 4 * s or (frame == "goal" and 9 * s or 6 * s)
    if frame == "challenge" then
        -- a shield: rounded top, pointed bottom
        ui.draw_rounded_rect(x - 2 * s, y - 2 * s, n + 4 * s, n * 0.78 + 4 * s, 6 * s, rgba(lo))
        ui.draw_triangle(x - 2 * s, y + n * 0.7, x + n + 2 * s, y + n * 0.7, x + n / 2, y + n + 4 * s, rgba(lo))
        ui.draw_rounded_rect(x, y, n, n * 0.78, 5 * s, rgba(fill))
        ui.draw_triangle(x, y + n * 0.7, x + n, y + n * 0.7, x + n / 2, y + n, rgba(fill))
        ui.draw_gradient(x + 2 * s, y + 2 * s, n - 4 * s, n * 0.3, { hi[1], hi[2], hi[3], 0.55 }, { fill[1], fill[2], fill[3], 0 })
        return n * 0.1 + 0 * s
    end
    ui.draw_rounded_rect(x - 2 * s, y - 2 * s, n + 4 * s, n + 4 * s, r + 2 * s, rgba(lo))
    ui.draw_rounded_rect(x, y, n, n, r, rgba(fill))
    ui.draw_gradient(x + 2 * s, y + 2 * s, n - 4 * s, n * 0.45, { hi[1], hi[2], hi[3], 0.55 }, { fill[1], fill[2], fill[3], 0 })
    ui.draw_rect_outline(x + 1, y + 1, n - 2, n - 2, 1, hi[1], hi[2], hi[3], 0.35)
    return 0
end

local function render(f, st_ui)
    local W, H, x0, y0 = f.W, f.H, f.cx, f.cy
    local s = math.max(1, math.min(W / 500, H / 390))
    local st = view_state()
    ui.draw_rect(x0, y0, W, H, 0.02, 0.04, 0.02, 0.62)
    ui.draw_gradient(x0, y0, W, H * 0.35, { 0, 0, 0, 0.35 }, { 0, 0, 0, 0 })

    local pw, ph = math.floor(440 * s), math.floor(250 * s)
    local px, py = x0 + math.floor((W - pw) / 2), y0 + math.floor((H - ph) / 2) + math.floor(30 * s)
    centered_text(L("advancements.title", "ADVANCEMENTS"):upper(), x0 + W / 2, py - 82 * s, 24 * s, 0.86, 0.83, 0.80, 1, 3 * s)

    local tabs = roots()
    if not st_ui.tab or not defs[st_ui.tab] then st_ui.tab = tabs[1] end
    local mx, my = f.mx, f.my
    local press = f.input.press
    local tip

    -- tabs
    local tw, th = 34 * s, 32 * s
    for i, id in ipairs(tabs) do
        local sel = st_ui.tab == id
        local tx = px + 8 * s + (i - 1) * (tw + 4 * s)
        local ty = py - th + (sel and -3 * s or 4 * s)
        local hh = th + (sel and 6 * s or 0)
        if tx + tw > px + pw then break end
        local hov = mx >= tx and mx <= tx + tw and my >= ty and my <= ty + hh
        ui.draw_rounded_rect(tx - 2 * s, ty - 2 * s, tw + 4 * s, hh + 4 * s, 6 * s, rgba(PAL.slate_lo))
        ui.draw_rounded_rect(tx, ty, tw, hh, 5 * s, rgba(hov and { 0.30, 0.32, 0.35 } or (sel and PAL.slate or { 0.15, 0.16, 0.18 })))
        ui.draw_rect_outline(tx, ty, tw, hh, math.max(1, s), 1, 1, 1, sel and 0.18 or 0.07)
        local isz = 20 * s
        ui.draw_block_icon(defs[id].icon, tx + (tw - isz) / 2, ty + (th - isz) / 2 + (sel and 0 or 2 * s), isz)
        if hov then
            tip = { title = title_of(defs[id]) }
            if press and press.button == "left" then st_ui.tab = id; st_ui.pan_x, st_ui.pan_y = 0, nil end
        end
    end

    -- frame
    ui.draw_rounded_rect(px - 5 * s, py - 5 * s, pw + 10 * s, ph + 10 * s, 8 * s, rgba(PAL.slate_lo))
    ui.draw_rounded_rect(px - 2 * s, py - 2 * s, pw + 4 * s, ph + 4 * s, 6 * s, rgba(PAL.slate))
    ui.draw_rect_outline(px - 2 * s, py - 2 * s, pw + 4 * s, ph + 4 * s, math.max(1, s), 1, 1, 1, 0.12)
    local root = defs[st_ui.tab]
    if root then
        shadow_text(title_of(root), px + 10 * s, py + 3 * s, 14 * s, PAL.green[1], PAL.green[2], PAL.green[3], 1, s)
        local done_n, all_n = 0, 0
        for _, id in ipairs(order) do all_n = all_n + 1; if st[id] and st[id].done then done_n = done_n + 1 end end
        local ct = L("advancements.completed", ("%d of %d completed"):format(done_n, all_n), done_n, all_n)
        shadow_text(ct, px + pw - twidth(ct, tsize(10 * s)) - 10 * s, py + 6 * s, 10 * s, 0.7, 0.72, 0.76, 1, 1)
    end

    -- the map
    local ax, ay, aw, ah = px + 6 * s, py + 24 * s, pw - 12 * s, ph - 30 * s
    ui.draw_rect(ax - 2 * s, ay - 2 * s, aw + 4 * s, ah + 4 * s, 0.33, 0.25, 0.14, 1)
    ui.draw_rect(ax, ay, aw, ah, rgba(PAL.paper))
    local cell = math.max(4, math.floor(7 * s))
    for gy = 0, math.ceil(ah / cell) do
        for gx = 0, math.ceil(aw / cell) do
            local h = hash(gx, gy)
            if h < 0.30 then
                local shade = h < 0.15 and PAL.paper_dark or { 0.82, 0.74, 0.56 }
                ui.draw_rect(ax + gx * cell, ay + gy * cell, math.min(cell, aw - gx * cell), math.min(cell, ah - gy * cell), shade[1], shade[2], shade[3], 0.30)
            end
        end
    end
    ui.draw_gradient(ax, ay, aw, 14 * s, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0.55 }, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0 })
    ui.draw_gradient(ax, ay + ah - 14 * s, aw, 14 * s, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0 }, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0.55 })
    ui.draw_gradient(ax, ay, 14 * s, ah, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0.5 }, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0 }, "horizontal")
    ui.draw_gradient(ax + aw - 14 * s, ay, 14 * s, ah, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0 }, { PAL.leaf_dark[1], PAL.leaf_dark[2], PAL.leaf_dark[3], 0.5 }, "horizontal")
    -- a few leaves in the corners
    for k = 0, 6 do
        local lx, ly = ax + (k % 2) * (aw - 2) , ay + math.floor(k / 2) * 0
        local sx = (k % 2 == 0) and 1 or -1
        local bx, by = (k % 2 == 0) and ax or (ax + aw), ay + 2 * s
        ui.draw_triangle(bx + sx * (2 + k * 6) * s, by, bx + sx * (10 + k * 6) * s, by + 5 * s, bx + sx * (4 + k * 6) * s, by + 12 * s, PAL.leaf[1], PAL.leaf[2], PAL.leaf[3], 0.55)
    end

    local inside_map = mx >= ax and mx <= ax + aw and my >= ay and my <= ay + ah
    if not root then return end

    local ns, colw, rowh = 30 * s, 66 * s, 58 * s
    local pos, maxcol, maxrow = layout(st_ui.tab)
    local cw, chh = maxcol * colw + ns + 40 * s, maxrow * rowh + ns + 56 * s
    -- looking around: drag the map, or the wheel
    st_ui.pan_x = st_ui.pan_x or 0
    if not st_ui.pan_y then st_ui.pan_y = (pos[st_ui.tab].row * rowh + ns / 2 + 34 * s) - ah / 2 end   -- start with the root in view
    if press and press.button == "left" and inside_map and not tip then st_ui.drag = { x = mx, y = my, px = st_ui.pan_x, py = st_ui.pan_y } end
    if st_ui.drag then
        if ui.is_mouse_down and ui.is_mouse_down("left") then
            st_ui.pan_x = st_ui.drag.px - (mx - st_ui.drag.x); st_ui.pan_y = st_ui.drag.py - (my - st_ui.drag.y)
        else st_ui.drag = nil end
    end
    if inside_map and f.input.scroll ~= 0 then st_ui.pan_y = st_ui.pan_y - f.input.scroll * 24 * s end
    st_ui.pan_x = math.max(0, math.min(st_ui.pan_x, math.max(0, cw - aw)))
    st_ui.pan_y = math.max(0, math.min(st_ui.pan_y, math.max(0, chh - ah)))
    local ox, oy = ax + 20 * s - st_ui.pan_x, ay + 34 * s - st_ui.pan_y

    ui.push_clip(ax, ay, aw, ah)
    local function node_xy(id) local p = pos[id]; return ox + p.col * colw, oy + p.row * rowh end
    -- the lines first (so the plates sit on top)
    for id, p in pairs(pos) do
        local d = defs[id]
        if d.parent and pos[d.parent] and visible(d, st) then
            local x1, y1 = node_xy(d.parent); local x2, y2 = node_xy(id)
            local ax1, ay1, ax2, ay2 = x1 + ns, y1 + ns / 2, x2, y2 + ns / 2
            local mid = ax1 + (ax2 - ax1) / 2
            local lit = st[id] and st[id].done
            local c = lit and PAL.gold or { 0.22, 0.22, 0.24 }
            local t = math.max(2, 3 * s)
            for _, seg in ipairs({ { ax1, ay1, mid, ay1 }, { mid, ay1, mid, ay2 }, { mid, ay2, ax2, ay2 } }) do
                ui.draw_line(seg[1], seg[2], seg[3], seg[4], t + 2, 0.12, 0.09, 0.04, 0.7)
                ui.draw_line(seg[1], seg[2], seg[3], seg[4], t, c[1], c[2], c[3], 1)
            end
        end
    end
    local hover
    for _, id in ipairs(order) do
        local p = pos[id]
        local d = defs[id]
        if p and visible(d, st) then
            local nx, ny = node_xy(id)
            if nx + ns > ax - colw and nx < ax + aw + colw then
                local mine = st[id]
                local done = mine and mine.done
                if done and d.frame ~= "task" then          -- the glow
                    for k = 5, 1, -1 do ui.draw_circle(nx + ns / 2, ny + ns / 2, ns * (0.55 + k * 0.13), PAL.gold[1], PAL.gold[2], PAL.gold[3], 0.07) end
                end
                plate(nx, ny, ns, d.frame, done and "done" or "open", s)
                local isz = ns * 0.62
                ui.draw_block_icon(d.icon, nx + (ns - isz) / 2, ny + (ns - isz) / 2 - (d.frame == "challenge" and 2 * s or 0), isz)
                if not done then ui.draw_rounded_rect(nx, ny, ns, ns, 4 * s, 0.1, 0.1, 0.12, 0.25) end
                -- the name above it
                local lines = wrap(title_of(d), 8 * s, colw - 6 * s)
                for li = #lines, 1, -1 do
                    local ly = ny - (#lines - li + 1) * 10 * s - 2 * s
                    local c = done and { 1, 1, 1 } or { 0.92, 0.9, 0.84 }
                    centered_text(lines[li], nx + ns / 2, ly, 8 * s, c[1], c[2], c[3], 1, math.max(1, s * 0.8))
                end
                if inside_map and mx >= nx and mx <= nx + ns and my >= ny and my <= ny + ns then hover = id; end
            end
        end
    end
    ui.pop_clip()
    ui.draw_rect_outline(ax, ay, aw, ah, math.max(1, s), 0.2, 0.14, 0.06, 0.8)

    if hover then
        local d = defs[hover]
        local have, total = 0, #d.requirements
        local mine = st[hover]
        if mine then have = groups_done(d, mine) end
        tip = { title = title_of(d), desc = desc_of(d), have = have, total = total, done = mine and mine.done, frame = d.frame }
    end

    -- the tooltip, on top of everything
    if tip then
        local lines = tip.desc and wrap(tip.desc, 9 * s, 170 * s) or {}
        local line_h = 12 * s
        local w = math.max(twidth(tip.title, tsize(11 * s)), 170 * s * (#lines > 0 and 1 or 0)) + 16 * s
        local h = 24 * s + #lines * line_h + (tip.desc and 16 * s or 0)
        local tx, ty = math.min(mx + 14 * s, x0 + W - w - 4), math.min(my + 16 * s, y0 + H - h - 4)
        ui.draw_rect(tx - 2, ty - 2, w + 4, h + 4, 0.06, 0.34, 0.12, 1)
        ui.draw_rect(tx, ty, w, h, 0.06, 0.05, 0.06, 0.97)
        local fc = tip.frame and FRAME_COLOR[tip.frame] or PAL.green
        shadow_text(tip.title, tx + 8 * s, ty + 6 * s, 11 * s, PAL.green[1], PAL.green[2], PAL.green[3], 1, 1)
        for i, line in ipairs(lines) do shadow_text(line, tx + 8 * s, ty + 22 * s + (i - 1) * line_h, 9 * s, 1, 1, 1, 1, 1) end
        if tip.desc then
            local ptxt = tip.done and L("advancements.done", "Completed") or L("advancements.progress", ("Progress: %d/%d"):format(tip.have, tip.total), tip.have, tip.total)
            local c = tip.done and PAL.green or PAL.yellow
            shadow_text(ptxt, tx + 8 * s, ty + h - 16 * s, 9 * s, c[1], c[2], c[3], 1, 1)
        end
    end
end

local form
local function build_form()
    local ok, kit = pcall(require, "ui_kit")
    if not ok or not kit then return nil end
    return kit.form{ id = "advancements:screen", fullscreen = true, dim = false, draw = render }
end
if lang and lang.on_change then lang.on_change(function() form = nil end) end

-- A game can draw the screen its own way: advancements.set_screen(function() ... open it ... end). The
-- command and the pause-menu button then use that. advancements.view(id) is what such a screen needs about
-- this player's game, in a joined game too: { done, have, total }.
local own_screen
function advancements.set_screen(open) own_screen = open end
function advancements.view(id)
    local d = defs[id]
    if not d then return nil end
    local st = view_state()[id]
    local have, total = 0, #d.requirements
    if st then have = groups_done(d, st) end
    return { done = st ~= nil and st.done, have = have, total = total }
end

function advancements.open()
    if #order == 0 then return false end                                  -- this game has no advancements
    if engine.is_server and engine.is_server() then return false end
    if own_screen then own_screen() return true end
    form = form or build_form()
    if not form then return false end
    form:open({})
    return true
end

-- ---------------------------------------------------------------------------
-- Command and pause-menu button: added when the first advancement is registered
-- ---------------------------------------------------------------------------
local ui_added = false
local function add_ui()
    if ui_added then return end
    ui_added = true
    if chat and chat.register_command then
        chat.register_command("advancements", "/advancements", "Shows your advancements")
        chat.register_command("advancement", "/advancement <grant|revoke|test|list|reset> <player> [everything|only|from|until|through] [id]", "Gives, takes back or checks advancements (operators)")
    end
    pause_menu = pause_menu or {}
    pause_menu.extra = pause_menu.extra or {}
    table.insert(pause_menu.extra, { label = "Advancements", action = function()
        if engine.resume then engine.resume() end
        advancements.open()
    end })
end
local register_inner = advancements.register
function advancements.register(id, def)
    local ok, err = register_inner(id, def)
    add_ui()
    return ok, err
end

-- /advancement <grant|revoke> <player> everything|only <id> [criterion]|from <id>|until <id>|through <id>
-- /advancement test <player> <id> [criterion],  list <player>,  reset <player>
-- from: it and everything after it; until: it and everything before it; through: both
local USAGE = "/advancement <grant|revoke|test|list|reset> <player> [everything|only|from|until|through] [id]"
local function with_children(id, out)
    out[#out + 1] = id
    for _, c in ipairs(order) do if defs[c].parent == id then with_children(c, out) end end
    return out
end
local function with_parents(id)
    local out = {}
    while id and defs[id] do table.insert(out, 1, id); id = defs[id].parent end
    return out
end
-- an id may leave off its "mod:" when only one has that name
local function find_id(word)
    if not word then return nil end
    if defs[word] then return word end
    local found
    for _, id in ipairs(order) do
        if id:match(":(.*)$") == word or id:match("[/:]([^/:]+)$") == word then if found then return nil end found = id end
    end
    return found
end
function advancements.command(rest, player, reply)
    local function say(t) if reply then reply(t) end end
    local a = {}
    for w in tostring(rest or ""):gmatch("%S+") do a[#a + 1] = w end
    local sub, target = a[1], a[2]
    if not sub or not target then return say("Usage: " .. USAGE) end
    if target == "@s" or target == "@p" then target = who(player) end
    local targets = { target }
    if target == "@a" then
        targets = {}
        for _, p in ipairs((engine.get_online_players and engine.get_online_players()) or {}) do
            targets[#targets + 1] = type(p) == "table" and p.name or p
        end
        if #targets == 0 then targets = { who(player) } end
    end
    if sub == "list" then
        for _, t in ipairs(targets) do
            local done = advancements.completed(t)
            say(t .. ": " .. #done .. " of " .. #order .. " done" .. (#done > 0 and (" (" .. table.concat(done, ", ") .. ")") or ""))
        end
    elseif sub == "reset" then
        for _, t in ipairs(targets) do advancements.reset(t); say("Reset " .. t) end
    elseif sub == "test" then
        local id = find_id(a[3])
        if not id then return say("No advancement " .. tostring(a[3])) end
        for _, t in ipairs(targets) do
            local yes = advancements.has(t, id)
            if a[4] then local st = state_of(t)[id]; yes = st ~= nil and st.crit[a[4]] == true end
            say(t .. (yes and " has " or " does not have ") .. (a[4] and (a[4] .. " of ") or "") .. "[" .. title_of(defs[id]) .. "]")
        end
    elseif sub == "grant" or sub == "revoke" then
        local mode, ids, crit = a[3] or "everything", nil, nil
        if mode == "everything" or mode == "all" or mode == "*" then ids = order
        else
            local id = find_id(a[4])
            if mode == "only" and id then ids, crit = { id }, a[5]
            elseif mode == "from" and id then ids = with_children(id, {})
            elseif mode == "until" and id then ids = with_parents(id)
            elseif mode == "through" and id then
                ids = with_parents(id); table.remove(ids)
                for _, c in ipairs(with_children(id, {})) do ids[#ids + 1] = c end
            elseif mode == "only" or mode == "from" or mode == "until" or mode == "through" then
                return say("No advancement " .. tostring(a[4]))
            elseif find_id(mode) then ids, crit = { find_id(mode) }, a[4]      -- (the short form: grant <player> <id>)
            else return say("Usage: " .. USAGE) end
        end
        for _, t in ipairs(targets) do
            for _, id in ipairs(ids) do
                if sub == "grant" then advancements.grant(t, id, crit) else advancements.revoke(t, id, crit) end
            end
            say((sub == "grant" and "Granted " or "Revoked ") .. #ids .. " advancement(s) " .. (sub == "grant" and "to " or "from ") .. t)
        end
    else say("Usage: " .. USAGE) end
end

local previous_command = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    local cmd, rest = (text or ""):match("^/?(%S+)%s*(.*)$")
    if #order > 0 and cmd == "advancements" then
        if not advancements.open() and reply then reply("The advancements screen opens in your own game.") end
        return true
    elseif #order > 0 and cmd == "advancement" then
        if not is_operator then if reply then reply("Only operators can change advancements.") end return true end
        advancements.command(rest, player, reply)
        return true
    end
    if previous_command then return previous_command(text, player, is_operator, reply, ...) end
    return false
end

print("[Advancements] advancement API ready")
