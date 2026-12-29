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
--   advancements.unregister(id)             -- takes one away again (progress is kept)
--   advancements.register_json(file [, id]) -- the same as a .json file in your mod (read while it loads)
--   advancements.trigger(player, trigger, data)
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
--   x = 0, y = 0 (optional manual grid coordinates for the tree layout),
--   background = "texture_name" (optional canvas background texture for root tabs),
--   criteria = { name = { trigger = "block_broken", conditions = { block = "log_oak" } }, ... },
--   requirements = { { "a", "b" }, { "c" } }    (every group needs one of its criteria; default: all)
--   rewards = { items = { { "bread", 3 } }, callback = function(player, id) end }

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
        id = id,
        title = def.title or id,
        description = def.description or "",
        icon = def.icon or "stick",
        frame = FRAMES[def.frame] and def.frame or "task",
        parent = def.parent,
        hidden = def.hidden and true or false,
        announce = def.announce ~= false,
        x = def.x,
        y = def.y,
        background = def.background,
        criteria = {},
        rewards = def.rewards or {},
    }
    local names = {}
    for name, c in pairs(def.criteria or {}) do
        if type(c) ~= "table" or type(c.trigger) ~= "string" then error("advancements.register " .. id .. ": criterion '" .. name .. "' needs a trigger", 2) end
        d.criteria[name] = { trigger = c.trigger, conditions = c.conditions or {} }
        names[#names + 1] = name
    end
    table.sort(names)
    if #names == 0 then d.criteria["done"] = { trigger = "never", conditions = {} }; names[1] = "done" end
    d.names = names
    d.requirements = def.requirements
    if not d.requirements then
        d.requirements = {}
        for i, n in ipairs(names) do d.requirements[i] = { n } end
    end
    if not defs[id] then order[#order + 1] = id end
    defs[id] = d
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

function advancements.unregister(id)
    if not defs[id] then return false end
    defs[id] = nil
    for i = #order, 1, -1 do if order[i] == id then table.remove(order, i) end end
    for _, list in pairs(by_trigger) do
        for i = #list, 1, -1 do if list[i].id == id then table.remove(list, i) end end
    end
    return true
end

function advancements.register_json(file, id)
    if not json then error("advancements.register_json: lualib/json.lua is missing", 2) end
    local text, why = engine.read_mod_file(file)
    if not text then error("advancements.register_json: " .. tostring(why), 2) end
    local j, err = json.decode(text)
    if not j then error("advancements.register_json " .. file .. ": " .. tostring(err), 2) end
    local disp = j.display or {}
    local def = {
        title = disp.title,
        description = disp.description,
        frame = disp.frame,
        hidden = disp.hidden,
        x = disp.x,
        y = disp.y,
        background = disp.background,
        icon = type(disp.icon) == "table" and (disp.icon.item or disp.icon.block) or disp.icon,
        announce = disp.announce_to_chat,
        parent = j.parent,
        criteria = j.criteria,
        requirements = j.requirements,
    }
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
local FRAME_TEXT = { task = "Advancement Made!", goal = "Goal Reached!", challenge = "Challenge Complete!" }
local FRAME_COLOR = {
    task      = { 0.45, 0.90, 0.35 }, -- Emerald green title
    goal      = { 1.00, 0.82, 0.25 }, -- Gold title
    challenge = { 0.85, 0.45, 1.00 }, -- Royal purple title
}

local function toast(player, d)
    if not hud or not hud.show then return end
    hud.show(player, "advancement:" .. d.id, { type = "advancement", title = d.title, frame = d.frame, icon = d.icon,
                                                position = "top_right", duration = 6 })
end

if hud and hud.register_type then
    hud.register_type("advancement", {
        size = function(p, ctx)
            local s = hud.style and hud.style.scale or 1
            return 196 * s, 38 * s
        end,
        draw = function(p, x, y, w, h, ctx)
            local s = hud.style and hud.style.scale or 1
            hud.panel(x, y, w, h, ctx.alpha * 0.94)
            local c = FRAME_COLOR[p.frame] or FRAME_COLOR.task
            if ui.draw_block_icon then ui.draw_block_icon(p.icon or "stick", x + 7 * s, y + (h - 24 * s) / 2, 24 * s) end
            hud.draw_text(FRAME_TEXT[p.frame] or FRAME_TEXT.task, x + 38 * s, y + 6 * s, 0.34 * s, c[1], c[2], c[3], ctx.alpha)
            hud.draw_text(tostring(p.title or ""), x + 38 * s, y + 19 * s, 0.40 * s, 1, 1, 1, ctx.alpha)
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
        if engine.message_player then engine.message_player(player, (FRAME_TEXT[d.frame] or "") .. " [" .. d.title .. "]") end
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

local remote = {}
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
-- The Visual Tree Screen (2D Node Graph + Icon Tabs + Tooltip Overlay)
-- ---------------------------------------------------------------------------
local function view_state()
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

-- Computes a clean 2D tree layout (col = depth, row = vertical branch lane)
local function layout_tree(root_id, st)
    local nodes = {}
    local by_id = {}
    local children_map = {}

    for _, id in ipairs(order) do
        local p = defs[id].parent
        if p and defs[p] then
            children_map[p] = children_map[p] or {}
            table.insert(children_map[p], id)
        end
    end

    local next_leaf_row = 0
    local max_col, max_row = 0, 0

    local function place(id, depth)
        local d = defs[id]
        if not visible(d, st) then return nil end

        local kids = children_map[id] or {}
        local placed_kids = {}
        for _, cid in ipairs(kids) do
            local knode = place(cid, depth + 1)
            if knode then placed_kids[#placed_kids + 1] = knode end
        end

        local col = d.x ~= nil and d.x or depth
        local row
        if d.y ~= nil then
            row = d.y
        elseif #placed_kids == 0 then
            row = next_leaf_row
            next_leaf_row = next_leaf_row + 1
        else
            -- Center parent vertically across its visible children
            row = (placed_kids[1].row + placed_kids[#placed_kids].row) * 0.5
        end

        if col > max_col then max_col = col end
        if row > max_row then max_row = row end

        local node = {
            id = id,
            d = d,
            col = col,
            row = row,
            parent_id = d.parent,
            children = placed_kids,
        }
        nodes[#nodes + 1] = node
        by_id[id] = node
        return node
    end

    place(root_id, 0)
    return nodes, by_id, max_col, max_row
end

-- Helper to draw a voxel-styled frame & badge matching the concept art
local function draw_node_badge(sf, x, y, size, frame, done, selected)
    -- Outer border colors (Gold if completed/selected, Dark Slate if locked)
    local border_col = selected and { 1.0, 0.95, 0.55 }
        or (done and { 0.92, 0.72, 0.18 } or { 0.24, 0.25, 0.28 })
    local fill_col = done and { 0.52, 0.40, 0.12 } or { 0.22, 0.23, 0.26 }
    local inner_col = done and { 0.68, 0.54, 0.16 } or { 0.28, 0.29, 0.33 }

    if frame == "challenge" then
        -- Ornate gold-crowned challenge crest
        sf:rect(x - 0.14, y - 0.14, size + 0.28, size + 0.28, border_col)
        sf:rect(x - 0.06, y - 0.24, size + 0.12, 0.14, border_col) -- Top crown bar
        sf:rect(x - 0.06, y - 0.06, size + 0.12, size + 0.12, fill_col)
        sf:rect(x + 0.06, y + 0.06, size - 0.12, size - 0.12, inner_col)
    elseif frame == "goal" then
        -- Beveled / corner-accented goal badge
        sf:rect(x - 0.10, y + 0.10, size + 0.20, size - 0.20, border_col)
        sf:rect(x + 0.10, y - 0.10, size - 0.20, size + 0.20, border_col)
        sf:rect(x - 0.04, y - 0.04, size + 0.08, size + 0.08, fill_col)
        sf:rect(x + 0.06, y + 0.06, size - 0.12, size - 0.12, inner_col)
    else
        -- Standard crisp square task frame
        sf:rect(x - 0.08, y - 0.08, size + 0.16, size + 0.16, border_col)
        sf:rect(x, y, size, size, fill_col)
        sf:rect(x + 0.08, y + 0.08, size - 0.16, size - 0.16, inner_col)
    end
end

local form
local function build_form()
    local ok, kit = pcall(require, "ui_kit")
    if not ok or not kit then return nil end

    return kit.form{
        id = "advancements:screen",
        width = 28,
        height = 16.5,
        title = "ADVANCEMENTS",
        draw = function(f, state)
            local st = view_state()
            local tabs = roots()

            if #tabs == 0 then
                f:label(1.0, 2.2, "No advancements registered in this world.", { color = { 0.65, 0.68, 0.72 } })
                return
            end

            if not state.tab or not defs[state.tab] then
                state.tab = tabs[1]
                state.selected = tabs[1]
            end

            -- ---------------------------------------------------------------
            -- 1. Top Icon Tab Bar (Square Voxel Tabs)
            -- ---------------------------------------------------------------
            local tab_x = 0.4
            local tab_size = 1.75
            for i, id in ipairs(tabs) do
                if tab_x + tab_size > 27.6 then break end
                local is_active = (state.tab == id)
                local tab_y = is_active and 0.15 or 0.30

                -- Tab frame backing
                f:rect(tab_x - 0.06, tab_y - 0.06, tab_size + 0.12, tab_size + 0.12,
                       is_active and { 0.95, 0.78, 0.22 } or { 0.18, 0.19, 0.21 })
                f:rect(tab_x, tab_y, tab_size, tab_size,
                       is_active and { 0.30, 0.32, 0.35 } or { 0.21, 0.22, 0.25 })

                -- Clickable invisible button over tab
                if f:button("tab_" .. i, tab_x, tab_y, tab_size, tab_size, "") then
                    state.tab = id
                    state.selected = id
                end
                f:item(tab_x + 0.22, tab_y + 0.22, tab_size - 0.44, defs[id].icon)

                tab_x = tab_x + tab_size + 0.22
            end

            -- ---------------------------------------------------------------
            -- 2. Main Outer Stone Frame & Header Bar
            -- ---------------------------------------------------------------
            local frame_y = 2.05
            local frame_h = 14.1
            f:rect(0.2, frame_y, 27.6, frame_h, { 0.16, 0.17, 0.19 })        -- Dark outer bevel
            f:rect(0.32, frame_y + 0.12, 27.36, frame_h - 0.24, { 0.25, 0.26, 0.28 }) -- Stone border

            -- Category Header Title (Emerald Green) + Global Progress Counter
            local root_def = defs[state.tab]
            f:label(0.65, frame_y + 0.28, root_def.title, { size = 0.52, color = { 0.45, 0.90, 0.35 } })

            local done_n, all_n = 0, 0
            for _, id in ipairs(order) do
                all_n = all_n + 1
                if st[id] and st[id].done then done_n = done_n + 1 end
            end
            f:label(22.2, frame_y + 0.34, ("Completed: %d / %d"):format(done_n, all_n),
                    { size = 0.38, color = { 0.72, 0.75, 0.78 } })

            -- ---------------------------------------------------------------
            -- 3. Parchment / Map Canvas & 2D Node Tree
            -- ---------------------------------------------------------------
            local canvas_x, canvas_y = 0.55, frame_y + 0.95
            local canvas_w, canvas_h = 26.9, frame_h - 1.25

            -- Warm parchment map backdrop
            f:rect(canvas_x, canvas_y, canvas_w, canvas_h, { 0.48, 0.45, 0.35 })
            f:rect(canvas_x + 0.12, canvas_y + 0.12, canvas_w - 0.24, canvas_h - 0.24, { 0.56, 0.53, 0.42 })

            local nodes, by_id, max_col, max_row = layout_tree(state.tab, st)

            local col_spacing = 4.4
            local row_spacing = 3.1
            local pad_x, pad_y = 2.2, 2.3
            local badge_size = 1.65

            local content_w = math.max(canvas_w, (max_col + 1) * col_spacing + pad_x * 2)
            local content_h = math.max(canvas_h, (max_row + 1) * row_spacing + pad_y * 2)

            f:scroll_area("tree_canvas", canvas_x + 0.12, canvas_y + 0.12, canvas_w - 0.24, canvas_h - 0.24, content_h, function(sf)
                -- Pass A: Draw orthogonal branch lines between parent and child nodes
                for _, node in ipairs(nodes) do
                    local parent = node.parent_id and by_id[node.parent_id]
                    if parent then
                        local px = pad_x + parent.col * col_spacing + badge_size * 0.5
                        local py = pad_y + parent.row * row_spacing + badge_size * 0.5
                        local cx = pad_x + node.col * col_spacing + badge_size * 0.5
                        local cy = pad_y + node.row * row_spacing + badge_size * 0.5
                        local mid_x = (px + cx) * 0.5

                        local unlocked = st[node.id] and st[node.id].done
                        local line_col = unlocked and { 0.95, 0.85, 0.35 } or { 0.15, 0.15, 0.15 }
                        local border_col = { 0.08, 0.08, 0.08 }
                        local thick = 0.16

                        -- Horizontal segment from parent to midpoint
                        local x1, w1 = math.min(px, mid_x), math.abs(mid_x - px)
                        sf:rect(x1 - 0.04, py - thick * 0.5 - 0.04, w1 + 0.08, thick + 0.08, border_col)
                        sf:rect(x1, py - thick * 0.5, w1, thick, line_col)

                        -- Vertical segment between parent Y and child Y
                        if math.abs(cy - py) > 0.05 then
                            local y1, h1 = math.min(py, cy), math.abs(cy - py) + thick
                            sf:rect(mid_x - thick * 0.5 - 0.04, y1 - thick * 0.5 - 0.04, thick + 0.08, h1 + 0.08, border_col)
                            sf:rect(mid_x - thick * 0.5, y1 - thick * 0.5, thick, h1, line_col)
                        end

                        -- Horizontal segment from midpoint to child
                        local x2, w2 = math.min(mid_x, cx), math.abs(cx - mid_x)
                        sf:rect(x2 - 0.04, cy - thick * 0.5 - 0.04, w2 + 0.08, thick + 0.08, border_col)
                        sf:rect(x2, cy - thick * 0.5, w2, thick, line_col)
                    end
                end

                -- Pass B: Draw badges, icons, titles, and interactive buttons
                for _, node in ipairs(nodes) do
                    local d = node.d
                    local nx = pad_x + node.col * col_spacing
                    local ny = pad_y + node.row * row_spacing
                    local mine = st[d.id]
                    local done = mine and mine.done
                    local is_sel = (state.selected == d.id)

                    -- Clickable node hit-box
                    if sf:button("node_" .. d.id, nx - 0.15, ny - 0.15, badge_size + 0.3, badge_size + 0.3, "") then
                        state.selected = (state.selected == d.id) and nil or d.id
                    end

                    draw_node_badge(sf, nx, ny, badge_size, d.frame, done, is_sel)
                    sf:item(nx + 0.18, ny + 0.18, badge_size - 0.36, d.icon)

                    -- Centered node title label above badge
                    local title_w = #d.title * 0.21
                    local lx = nx + (badge_size * 0.5) - (title_w * 0.5)
                    sf:label(lx, ny - 0.62, d.title, {
                        size = 0.36,
                        color = done and { 1.0, 1.0, 1.0 } or { 0.92, 0.92, 0.90 },
                    })
                end
            end)

            -- ---------------------------------------------------------------
            -- 4. Floating Detail Tooltip Card (Bottom-Right Overlay)
            -- ---------------------------------------------------------------
            local sel_def = state.selected and defs[state.selected]
            if sel_def then
                local mine = st[sel_def.id]
                local done = mine and mine.done
                local have, total = 0, #sel_def.requirements
                if mine then have = groups_done(sel_def, mine) end

                local box_w, box_h = 11.4, 3.6
                local box_x = canvas_x + canvas_w - box_w - 0.45
                local box_y = canvas_y + canvas_h - box_h - 0.45

                -- Dark emerald & gold-trimmed tooltip box
                f:rect(box_x - 0.08, box_y - 0.08, box_w + 0.16, box_h + 0.16, { 0.42, 0.55, 0.28 })
                f:rect(box_x, box_y, box_w, box_h, { 0.08, 0.11, 0.08 })

                local title_col = FRAME_COLOR[sel_def.frame] or FRAME_COLOR.task
                f:label(box_x + 0.35, box_y + 0.25, sel_def.title, { size = 0.44, color = title_col })

                -- Close button [x]
                if f:button("close_tip", box_x + box_w - 0.85, box_y + 0.18, 0.65, 0.65, "x") then
                    state.selected = nil
                end

                f:label(box_x + 0.35, box_y + 0.90, sel_def.description, {
                    size = 0.34,
                    wrap = box_w - 0.7,
                    color = { 0.90, 0.92, 0.90 },
                })

                local prog_text = done and "Completed!" or ("Progress: %d/%d"):format(have, total)
                local prog_col = done and { 0.45, 0.90, 0.35 } or { 0.95, 0.85, 0.35 }
                f:label(box_x + 0.35, box_y + box_h - 0.65, prog_text, { size = 0.36, color = prog_col })
            end
        end,
    }
end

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