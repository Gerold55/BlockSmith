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
if not engine.read_mod_file and structure and structure.read_mod_file then engine.read_mod_file = structure.read_mod_file end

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

-- Joined games: the server sends the state of the local player's advancements
local function send_state(player)
    if engine.send_to_player and engine.is_server and engine.is_server() then engine.send_to_player(player, "advancements", encode(state_of(player))) end
end

local function groups_done(d, st)
    local n = 0
    for _, group in ipairs(d.requirements) do
        for _, c in ipairs(group) do if st.crit[c] then n = n + 1 break end end
    end
    return n, #d.requirements
end

function advancements.has(player, id) local st = state_of(who(player))[id]; return st ~= nil and st.done end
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
local previous_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    if not repeat_click and held and held ~= "" then advancements.trigger("*", "item_used", { item = held, block = block }) end
    if previous_click then return previous_click(x, y, z, block, held, sneaking, repeat_click, ...) end
    return false
end

local clock, last_loc, last_tick, slots = 0, 0, 0, {}
local previous_update = on_update
function on_update(dt, ...)
    clock = clock + dt
    if authority() and engine.is_in_game and engine.is_in_game() then
        -- the hotbar: something new in a slot
        if hotbar and hotbar.get_slot and hotbar.get_slot_count and clock - last_loc > 0.25 then
            for i = 1, hotbar.get_slot_count() do
                local name, count = hotbar.get_slot(i)
                local sig = name and name ~= "" and (name .. ":" .. tostring(count)) or ""
                if sig ~= slots[i] then
                    slots[i] = sig
                    if sig ~= "" then advancements.trigger("*", "inventory_changed", { item = name, count = count }) end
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
                    advancements.trigger("*", "location", data)
                end
            end
        end
        if clock - last_tick >= 1 then
            last_tick = clock
            advancements.trigger("*", "tick", { seconds = math.floor(clock) })
        end
    end
    if previous_update then return previous_update(dt, ...) end
end

-- A joined game receives its advancements from the server
local remote = {}                  -- what the server last sent: id -> state
local previous_msg = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "advancements" then
        remote = decode(data)
        return
    end
    if previous_msg then return previous_msg(name, channel, data, ...) end
end
local previous_join = on_player_join
function on_player_join(name, info, ...)
    if engine.is_server and engine.is_server() then send_state(name) end
    if previous_join then return previous_join(name, info, ...) end
end

-- ---------------------------------------------------------------------------
-- The screen
-- ---------------------------------------------------------------------------
local function view_state()
    -- what to show: this game's own record, or what a server sent
    if authority() then return state_of(local_name()) end
    return remote
end

local function roots()
    local out = {}
    for _, id in ipairs(order) do
        local d = defs[id]
        if not d.parent or not defs[d.parent] then out[#out + 1] = id end
    end
    return out
end

local function visible(d, st)
    if st[d.id] and st[d.id].done then return true end
    if d.hidden then return false end
    if not d.parent or not defs[d.parent] then return true end
    local ps = st[d.parent]
    return ps ~= nil and ps.done
end

local function flatten(root, st)
    local rows = {}
    local function walk(id, depth)
        local d = defs[id]
        if visible(d, st) then rows[#rows + 1] = { d = d, depth = depth } end
        for _, cid in ipairs(order) do
            if defs[cid].parent == id then walk(cid, depth + 1) end
        end
    end
    walk(root, 0)
    return rows
end

local form
local function build_form()
    local ok, kit = pcall(require, "ui_kit")
    if not ok or not kit then return nil end
    return kit.form{
        id = "advancements:screen", width = 26, height = 15, title = L("advancements.title", "Advancements"),
        draw = function(f, state)
            local st = view_state()
            local tabs = roots()
            if #tabs == 0 then f:label(0, 0.2, L("advancements.none", "No advancements in this game."), { color = { 0.6, 0.62, 0.67 } }) return end
            if not state.tab or not defs[state.tab] then state.tab = tabs[1] end
            local x = 0
            for i, id in ipairs(tabs) do
                local tt = title_of(defs[id])
                local w = math.max(3.2, #tt * 0.42 + 1.4)
                if x + w > 26 then break end
                if f:button("tab" .. i, x, 0, w, 1.1, tt, { selected = state.tab == id }) then state.tab = id end
                x = x + w + 0.2
            end
            local rows = flatten(state.tab, st)
            local done_n, all_n = 0, 0
            for _, id in ipairs(order) do
                all_n = all_n + 1
                if st[id] and st[id].done then done_n = done_n + 1 end
            end
            f:label(0, 1.45, L("advancements.completed", ("%d of %d completed"):format(done_n, all_n), done_n, all_n), { color = { 0.6, 0.62, 0.67 } })
            f:scroll_area("rows", 0, 2.4, 26, 11.4, math.max(1, #rows * 1.7), function(sf)
                for i, row in ipairs(rows) do
                    local d, y = row.d, (i - 1) * 1.7
                    local mine = st[d.id]
                    local done = mine and mine.done
                    local have, total = 0, #d.requirements
                    if mine then have = groups_done(d, mine) end
                    local ix = row.depth * 1.2
                    sf:item(ix, y + 0.15, 1.3, d.icon)
                    local c = FRAME_COLOR[d.frame]
                    local color = done and { c[1], c[2], c[3] } or { 0.8, 0.82, 0.86 }
                    sf:label(ix + 1.7, y + 0.1, (done and "[x] " or "[ ] ") .. title_of(d), { color = color })
                    local sub = desc_of(d)
                    if not done and total > 1 then sub = sub .. ("  (%d/%d)"):format(have, total) end
                    sf:label(ix + 1.7, y + 0.85, sub, { size = 0.32, color = { 0.55, 0.57, 0.62 } })
                end
            end)
        end,
    }
end

if lang and lang.on_change then lang.on_change(function() form = nil end) end    -- (the screen's title is made once)

function advancements.open()
    if engine.is_server and engine.is_server() then return false end
    form = form or build_form()
    if not form then return false end
    form:open({})
    return true
end

-- ---------------------------------------------------------------------------
-- Commands: /advancements (the screen); for operators: /advancement grant|revoke|reset <player> [id|all]
-- ---------------------------------------------------------------------------
if chat and chat.register_command then
    chat.register_command("advancements", "/advancements", "Shows your advancements")
    chat.register_command("advancement", "/advancement <grant|revoke|reset|list> <player> [id|all]", "Gives, takes back or lists advancements (operators)")
end
local previous_command = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    local cmd, rest = (text or ""):match("^/?(%S+)%s*(.*)$")
    if cmd == "advancements" then
        if not advancements.open() and reply then reply("The advancements screen opens in your own game.") end
        return true
    elseif cmd == "advancement" then
        if not is_operator then if reply then reply("Only operators can change advancements.") end return true end
        local sub, target, id = rest:match("^(%S+)%s+(%S+)%s*(.*)$")
        local function say(t) if reply then reply(t) end end
        if not sub then say("Usage: /advancement <grant|revoke|reset|list> <player> [id|all]") return true end
        if sub == "list" then
            local done = advancements.completed(target)
            say(target .. ": " .. #done .. " of " .. #order .. " done" .. (#done > 0 and (" (" .. table.concat(done, ", ") .. ")") or ""))
        elseif sub == "reset" then advancements.reset(target); say("Reset " .. target)
        elseif sub == "grant" or sub == "revoke" then
            local ids = (id == "all" or id == "") and order or { id }
            local n = 0
            for _, one in ipairs(ids) do
                if defs[one] then
                    if sub == "grant" then advancements.grant(target, one) else advancements.revoke(target, one) end
                    n = n + 1
                else say("No advancement " .. one) end
            end
            say(sub .. ": " .. n .. " advancement(s) for " .. target)
        else say("Usage: /advancement <grant|revoke|reset|list> <player> [id|all]") end
        return true
    end
    if previous_command then return previous_command(text, player, is_operator, reply, ...) end
    return false
end

print("[Advancements] advancement API ready")


-- A button in the pause menu (see pause_menu.add_button)
pause_menu = pause_menu or {}
pause_menu.extra = pause_menu.extra or {}
table.insert(pause_menu.extra, { label = "Advancements", action = function()
    if engine.resume then engine.resume() end
    advancements.open()
end })
