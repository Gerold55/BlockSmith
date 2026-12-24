-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- forms.lua: DECLARATIVE FORMS - screens described as data, opened by the server for one player.
-- Part of the base mod, so it is in every game and on every server. Players need no mod of their own: their game draws it.
--
--   local ui = forms                                    -- short names for the builders
--   local f = forms.open("Alex", {
--       title = "Shop",
--       body = ui.column{ gap = 0.4,
--           ui.label("Buy something, Alex"),
--           ui.row{ ui.field{ id = "amount", value = "1", numeric = true, width = 4 },
--                   ui.dropdown{ id = "what", options = { "Apple", "Bread" }, width = 6 } },
--           ui.checkbox{ id = "gift", text = "Wrap it as a gift" },
--           ui.row{ ui.button{ id = "buy", text = "Buy", action = "buy" }, ui.button{ text = "Cancel", action = "@close", danger = true } },
--       },
--       on_action = function(player, action, values, form, extra)       -- on the SERVER, whatever the player clicked
--           if action == "buy" then form:set("msg", { text = "Bought " .. values.amount .. " x " .. values.what }) end
--       end,
--       on_close = function(player, form, reason) end,
--   })
--   f:set("msg", { text = "..." })      f:set_body(newtree)      f:close()
--
-- Why this way: the server decides what the screen is and what a click means; the player's game only draws it and sends back "this
-- button, with these values". Singleplayer, a hosted game and a dedicated server run the SAME code path (the host's own game is a client
-- of its own server). Everything that travels is data (text, numbers, true/false, lists): nothing a server sends is ever run.
--
-- BUILDERS (all return plain tables; you can also write { type = "column", ... } by hand or build them from JSON):
--   containers   column{ gap, padding, width, align="left|center|right", ...children }   row{ gap, align="top|center|bottom", width }
--                grid{ columns, gap }   panel{ title, padding }   tabs{ id, selected, { id, title, ...children }, ... }
--                scroll{ id, height, ...children }
--   display      label(text|{text,size,color,align,width})   text{ text, width, size, color }  (wrapped paragraph)
--                image{ path, width, height }   item{ name, count, size }   progress{ id, value 0..1, width, text, color }
--                separator()   spacer{ width, height }
--   input        button{ id, text, action, width, height, disabled, danger, tooltip, extra }
--                checkbox{ id, text, value, action? }   slider{ id, text, min, max, step, value, width, action? }
--                field{ id, text, value, width, placeholder, max_length, numeric, password, action = on Enter }
--                dropdown{ id, text, options = { "a", "b" }, value, width, action? }
--                list{ id, items = { "a", "b" }, value = index, height, width, action = on double click }
--                slots{ id, items = { {name,count} | false, ... }, columns, size, action }   clicks give extra = { slot, button, shift }
--   Widgets with an `action` tell the server when used (a button always; others only when you give them one, so a slider can drive a
--   live preview). `id`s are how you read their values and how f:set(id, props) changes them.
--   The action "@close" closes the screen on the player's side without bothering your code (on_close still runs).
--
-- WHAT THE SERVER CHECKS (a hacked client can send anything): the form must be the one it opened for THAT player; the action must exist in
-- the tree (and its button must not be disabled); every value is cut down to its widget's rules (text length, number range and step, the
-- choice must be one of the options, a list index must exist); clicks are rate-limited. Values for ids that are not in the tree are dropped.
--
-- OTHER API
--   forms.open(player, def) -> form          forms.open(player, "mymod:name", ctx)   (a registered form: see register)
--   forms.register(name, function(ctx, player) return def end)       forms.close(player [, reason])      forms.get(player)
--   forms.validate(tree) -> ok, why          forms.normalize(tree) -> a cleaned copy (what actually travels)
--   forms.style                              spacing and sizes you can change
--   forms.register_type(name, { natural = fn, place = fn, draw = fn })   a new widget (see docs/guides/forms.md, "Your own widget")
--   form:set(id, props) / form:set_body(tree) / form:close() / form.player / form.id / form.data (yours to keep things in)
--   forms.encode / forms.decode               the safe text format (the same as hud.encode / hud.decode)
--
-- The layout is automatic (sizes in "units", like ui_kit); the player's game measures the text, so translated or long texts fit.

forms = forms or {}
local F = forms
F.version = 1

local CHANNEL = "forms"
local LIMITS = { nodes = 500, depth = 12, text = 2000, items = 512, children = 120, tabs = 12, options = 128, fields = 100, rate = 40 }
F.limits = LIMITS

F.style = {
    gap = 0.4,            -- between children of a column / row / grid
    padding = 0.5,        -- inside a panel
    row_h = 1.0,          -- buttons, fields, dropdowns
    text_size = 0.42,     -- letters (capital height in units)
    max_w = 36, max_h = 19,
}
local S = F.style

-- ===========================================================================
-- The text format: the same one the HUD uses
-- ===========================================================================
local function codec()
    local h = rawget(_G, "hud")
    if h and h.encode and h.decode then return h.encode, h.decode end
    error("forms.lua needs hud.lua (it shares its text format): load hud.lua first")
end
function F.encode(v) local e = codec(); return e(v) end
function F.decode(t) local _, d = codec(); return d(t) end

-- a clock (seconds), moved by the engine's update: the mod sandbox has no os library
local clock = 0
function F.now() return clock end
do
    local ev0 = rawget(_G, "events")
    if ev0 and ev0.on then ev0.on("update", function(e) clock = clock + (tonumber(e and e.dt) or 0) end, { name = "forms_clock" }) end
end

local function is_authority() return not engine or not engine.is_authority or engine.is_authority() end
local function copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
end
local function ceil(x) return math.ceil(x) end
local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
local function finite(n) return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge end

-- ===========================================================================
-- Builders
-- ===========================================================================
local function split(t, extra)
    -- a builder's argument: named fields stay, the numbered ones become children
    local node = {}
    for k, v in pairs(t or {}) do if type(k) ~= "number" then node[k] = v end end
    local kids = {}
    for _, c in ipairs(t or {}) do kids[#kids + 1] = c end
    node.children = kids
    for k, v in pairs(extra or {}) do node[k] = v end
    return node
end
local function make(kind) return function(t) local n = split(t); n.type = kind; return n end end
for _, kind in ipairs({ "column", "row", "grid", "panel", "scroll" }) do F[kind] = make(kind) end
function F.tabs(t)
    local node = { type = "tabs", tabs = {} }
    for k, v in pairs(t or {}) do if type(k) ~= "number" then node[k] = v end end
    for _, tab in ipairs(t or {}) do
        local tt = split(tab)
        node.tabs[#node.tabs + 1] = tt
    end
    return node
end
function F.label(text, props)
    if type(text) == "table" then props, text = text, text.text end
    local n = props and copy(props) or {}
    n.type, n.text = "label", tostring(text or "")
    return n
end
for _, kind in ipairs({ "text", "image", "item", "progress", "button", "checkbox", "slider", "field", "dropdown", "list", "slots", "spacer" }) do
    F[kind] = function(t) local n = copy(t or {}); n.type = kind; return n end
end
function F.separator(t) local n = copy(t or {}); n.type = "separator"; return n end
function F.button_row(buttons, props) local n = split(buttons, props); n.type = "row"; return n end

-- ===========================================================================
-- Widget kinds: what each one is made of. A kind says which props it has (for cleaning), how to size, place and draw it, and how the
-- server cleans what the player sends for it.
-- ===========================================================================
local KINDS = {}
F.kinds = KINDS

local CONTAINER = { column = true, row = true, grid = true, panel = true, scroll = true }
local INPUT = { checkbox = true, slider = true, field = true, dropdown = true, list = true }

-- a number prop within bounds, or the default
local function num(v, def, lo, hi) if finite(v) then return clamp(v, lo or -1e6, hi or 1e6) end return def end
local function str(v, def) if type(v) == "string" then return v:sub(1, LIMITS.text) end if v == nil then return def end return tostring(v):sub(1, LIMITS.text) end
local function flag(v) return v == true end

-- ---- cleaning ---------------------------------------------------------------------------------------------------------------------
-- normalize(tree) -> cleaned copy, or nil, why. Only known props survive, in the right types and sizes.
local COMMON = { "id", "tooltip", "width", "height", "fill", "grow", "color", "visible" }
local PROPS = {
    column = { "gap", "padding", "align" }, row = { "gap", "align" }, grid = { "columns", "gap" }, panel = { "title", "padding", "gap" },
    scroll = { "gap" }, tabs = { "selected" },
    label = { "text", "size", "align" }, text = { "text", "size", "align" }, image = { "path" }, item = { "name", "count", "size" },
    progress = { "value", "text" }, separator = {}, spacer = {},
    button = { "text", "action", "disabled", "danger", "extra", "size" },
    checkbox = { "text", "value", "action", "disabled" },
    slider = { "text", "min", "max", "step", "value", "action", "disabled" },
    field = { "text", "value", "placeholder", "max_length", "numeric", "password", "action", "disabled" },
    dropdown = { "text", "options", "value", "action", "disabled" },
    list = { "items", "value", "action" },
    slots = { "items", "columns", "size", "action" },
}
local NUMBERS = { width = true, height = true, gap = true, padding = true, columns = true, size = true, count = true, value = false,
                  min = true, max = true, step = true, max_length = true, selected = false, grow = false }
local STRING_VALUE = { field = true }
local BOOLS = { disabled = true, danger = true, numeric = true, password = true, fill = true, grow = true, visible = true }

local function clean_color(c)
    if type(c) == "string" and c:match("^#%x%x%x%x%x%x$") then return c end
    if type(c) == "table" and finite(c[1]) and finite(c[2]) and finite(c[3]) then return { clamp(c[1], 0, 1), clamp(c[2], 0, 1), clamp(c[3], 0, 1) } end
    return nil
end

local function clean_items(items, kind)
    local out = {}
    if type(items) ~= "table" then return out end
    for i = 1, math.min(#items, LIMITS.items) do
        local it = items[i]
        if kind == "slots" then
            if type(it) == "table" and type(it.name) == "string" and it.name ~= "" then
                out[i] = { name = it.name:sub(1, 80), count = math.floor(num(it.count, 1, 0, 100000)) }
            else out[i] = false end
        else
            if type(it) == "table" then out[i] = { text = str(it.text, ""), color = clean_color(it.color) } else out[i] = str(it, "") end
        end
    end
    return out
end

local function clean_node(n, ctx, depth)
    if type(n) ~= "table" then return nil, "a widget must be a table" end
    if depth > LIMITS.depth then return nil, "nested deeper than " .. LIMITS.depth end
    ctx.count = ctx.count + 1
    if ctx.count > LIMITS.nodes then return nil, "more than " .. LIMITS.nodes .. " widgets" end
    local kind = n.type
    if type(kind) ~= "string" or not KINDS[kind] then return nil, "unknown widget type '" .. tostring(kind) .. "'" end
    local out = { type = kind }
    for _, key in ipairs(COMMON) do
        local v = n[key]
        if v ~= nil then
            if key == "id" then
                if type(v) == "string" and #v > 0 and #v <= 64 then out.id = v else return nil, "ids are text up to 64 long" end
            elseif key == "color" then out.color = clean_color(v)
            elseif BOOLS[key] then out[key] = flag(v)
            elseif NUMBERS[key] then out[key] = num(v, nil, 0, 200)
            elseif key == "tooltip" then out.tooltip = str(v, "") end
        end
    end
    for _, key in ipairs(PROPS[kind] or {}) do
        local v = n[key]
        if v ~= nil then
            if key == "items" then out.items = clean_items(v, kind)
            elseif key == "options" then
                out.options = {}
                if type(v) == "table" then for i = 1, math.min(#v, LIMITS.options) do out.options[i] = str(v[i], "") end end
            elseif key == "extra" then if type(v) == "string" or finite(v) or type(v) == "boolean" then out.extra = v end
            elseif key == "value" then
                if kind == "checkbox" then out.value = flag(v)
                elseif kind == "field" or kind == "dropdown" then out.value = str(v, "")
                elseif finite(v) then out.value = v end
            elseif key == "selected" then if type(v) == "string" then out.selected = v:sub(1, 64) end
            elseif BOOLS[key] then out[key] = flag(v)
            elseif NUMBERS[key] then out[key] = num(v, nil, -1e6, 1e6)
            elseif key == "align" or key == "text" or key == "title" or key == "name" or key == "path" or key == "placeholder" or key == "action" then
                out[key] = str(v, "")
            end
        end
    end
    -- children
    if kind == "tabs" then
        out.tabs = {}
        if type(n.tabs) ~= "table" then return nil, "tabs needs tabs" end
        for i = 1, math.min(#n.tabs, LIMITS.tabs) do
            local t = n.tabs[i]
            if type(t) ~= "table" then return nil, "a tab must be a table" end
            local tab = { id = str(t.id, tostring(i)):sub(1, 64), title = str(t.title, tostring(i)), children = {} }
            for _, c in ipairs(t.children or {}) do
                local cc, why = clean_node(c, ctx, depth + 1)
                if not cc then return nil, why end
                tab.children[#tab.children + 1] = cc
            end
            out.tabs[#out.tabs + 1] = tab
        end
    elseif CONTAINER[kind] then
        out.children = {}
        local kids = n.children or {}
        if #kids > LIMITS.children then return nil, "more than " .. LIMITS.children .. " children in one container" end
        for _, c in ipairs(kids) do
            local cc, why = clean_node(c, ctx, depth + 1)
            if not cc then return nil, why end
            out.children[#out.children + 1] = cc
        end
    end
    -- the kind's own rules
    if KINDS[kind].clean then KINDS[kind].clean(out, n) end
    return out
end

function F.normalize(tree)
    local ctx = { count = 0 }
    return clean_node(tree, ctx, 1)
end
function F.validate(tree)
    local t, why = F.normalize(tree)
    if not t then return false, why end
    -- duplicate ids are a mistake: values and set() would be ambiguous
    local seen = {}
    local function walk(n)
        if n.id then
            if seen[n.id] then return false, "id '" .. n.id .. "' is used twice" end
            seen[n.id] = true
        end
        for _, c in ipairs(n.children or {}) do local ok, why2 = walk(c); if not ok then return false, why2 end end
        for _, tb in ipairs(n.tabs or {}) do for _, c in ipairs(tb.children) do local ok, why2 = walk(c); if not ok then return false, why2 end end end
        return true
    end
    return walk(t)
end

-- ===========================================================================
-- Layout (pure: takes a measure(text, size) -> width in units, so tests need no window)
-- natural(node, m) -> w, h      place(node, x, y, w) sets node._x, _y, _w, _h (and the children's)
-- ===========================================================================
local function text_h(size) return (size or S.text_size) * 1.4 end

local function wrap(text, width, size, m)
    local lines = {}
    for para in (tostring(text) .. "\n"):gmatch("(.-)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            local try = line == "" and word or (line .. " " .. word)
            if line ~= "" and m(try, size) > width then lines[#lines + 1] = line; line = word else line = try end
        end
        lines[#lines + 1] = line
    end
    return lines
end
F._wrap = wrap

local function kids_of(n) return n.children or {} end
local function visible(n) return n.visible ~= false end

local function natural(n, m)
    local k = KINDS[n.type]
    local w, h = k.natural(n, m)
    if n.width then w = n.width end
    if n.height then h = n.height end
    n._nw, n._nh = w, h
    return w, h
end
F._natural = natural

local function stretch(n) return n.fill or (KINDS[n.type] and KINDS[n.type].stretch) end

local function place(n, x, y, w, h)
    n._x, n._y = x, y
    local k = KINDS[n.type]
    n._w = w or n._nw
    n._h = h or n._nh
    if k.place then k.place(n, x, y, n._w, n._h) end
end
F._place = place

local function gap_of(n) return n.gap or S.gap end

KINDS.label = {
    natural = function(n, m) local sz = n.size or S.text_size; return m(n.text or "", sz), text_h(sz) end,
    draw = function(n, f, st) f:label(n._x, n._y, n.text or "", { size = n.size or S.text_size, color = st.color(n.color), w = n._w, align = n.align }) end,
}
KINDS.text = {
    stretch = false,
    natural = function(n, m)
        local sz = n.size or S.text_size
        local w = n.width or 12
        return w, #wrap(n.text or "", w, sz, m) * sz * 1.6
    end,
    draw = function(n, f, st) f:text(n._x, n._y, n._w, n.text or "", { size = n.size or S.text_size, color = st.color(n.color), align = n.align }) end,
}
KINDS.separator = { stretch = true, natural = function() return 1, 0.35 end,
    draw = function(n, f, st) f:rect(n._x, n._y + 0.15, n._w, 0.05, st.theme.field_border) end }
KINDS.spacer = { natural = function(n) return n.width or 0.3, n.height or 0.3 end, draw = function() end }
KINDS.image = { natural = function(n) return n.width or 2, n.height or 2 end,
    draw = function(n, f) if n.path and n.path ~= "" then f:image(n._x, n._y, n._w, n._h, n.path) end end }
KINDS.item = {
    natural = function(n) local s = n.size or 1.2; return s, s end,
    draw = function(n, f) f:item(n._x, n._y, n._w, n.name, { count = n.count, tooltip = n.tooltip }) end,
}
KINDS.progress = {
    stretch = true, natural = function(n) return 8, 0.7 end,
    draw = function(n, f, st)
        local v = clamp(finite(n.value) and n.value or 0, 0, 1)
        f:box(n._x, n._y, n._w, n._h, st.theme.field, st.theme.field_border)
        if v > 0 then f:rect(n._x, n._y, n._w * v, n._h, st.color(n.color) and { st.color(n.color)[1], st.color(n.color)[2], st.color(n.color)[3], 1 } or st.theme.accent) end
        if n.text and n.text ~= "" then f:label(n._x, n._y + (n._h - 0.36) / 2, n.text, { size = 0.36, w = n._w, align = "center" }) end
    end,
}

-- with a caption above (slider, field, dropdown): the caption's height is part of the widget
local CAP = 0.7
local function captioned(n) return (n.text and n.text ~= "") and CAP or 0 end
local function draw_caption(n, f, st) if captioned(n) > 0 then f:label(n._x, n._y, n.text, { size = 0.36, color = st.theme.muted }) end end

KINDS.button = {
    natural = function(n, m)
        local sz = n.size or math.min(S.text_size, S.row_h * 0.42)
        return math.max(3, m(n.text or "", sz) + 1.2), S.row_h
    end,
    draw = function(n, f, st)
        if f:button(st.sid(n), n._x, n._y, n._w, n._h, n.text or "", { disabled = n.disabled, danger = n.danger, tooltip = n.tooltip, size = n.size }) then
            st.act(n, n.action or n.id, n.extra and { value = n.extra } or nil)
        end
    end,
}
KINDS.checkbox = {
    natural = function(n, m) return 0.8 + 0.3 + m(n.text or "", S.text_size), 0.8 end,
    draw = function(n, f, st)
        local cur = st.get(n)
        local v = f:checkbox(st.sid(n), n._x, n._y, n.text or "", cur, { tooltip = n.tooltip })
        if v ~= cur and not n.disabled then st.put(n, v); if n.action then st.act(n, n.action) end end
    end,
    clean_value = function(n, v) return v == true end,
}
KINDS.slider = {
    stretch = true,
    natural = function(n) return 8, 0.8 + captioned(n) end,
    draw = function(n, f, st)
        draw_caption(n, f, st)
        local cur = st.get(n)
        local v = f:slider(st.sid(n), n._x, n._y + captioned(n), n._w, cur, { min = n.min or 0, max = n.max or 1, step = n.step, tooltip = n.tooltip })
        if v ~= cur and not n.disabled then
            st.put(n, v)
            if n.action then st.act(n, n.action) end
        end
    end,
    clean_value = function(n, v)
        if not finite(v) then return nil end
        local lo, hi = n.min or 0, n.max or 1
        if hi < lo then lo, hi = hi, lo end
        v = clamp(v, lo, hi)
        if n.step and n.step > 0 then v = clamp(lo + math.floor((v - lo) / n.step + 0.5) * n.step, lo, hi) end
        return v
    end,
}
KINDS.field = {
    stretch = true,
    natural = function(n) return 8, S.row_h + captioned(n) end,
    draw = function(n, f, st)
        draw_caption(n, f, st)
        local cur = st.get(n)
        local text, submitted = f:field(st.sid(n), n._x, n._y + captioned(n), n._w, S.row_h,
            cur, { placeholder = n.placeholder, max_length = n.max_length, numeric = n.numeric, password = n.password, tooltip = n.tooltip })
        if text ~= cur and not n.disabled then st.put(n, text) end
        if submitted and n.action then st.act(n, n.action) end
    end,
    clean_value = function(n, v)
        if type(v) ~= "string" then
            if finite(v) and n.numeric then v = tostring(v) else return nil end
        end
        local max = clamp(math.floor(n.max_length or 256), 1, LIMITS.text)
        v = v:gsub("[%c]", ""):sub(1, max)                 -- no control characters, no newlines
        if n.numeric then
            if v ~= "" and not tonumber(v) then return nil end
        end
        return v
    end,
}
KINDS.dropdown = {
    natural = function(n, m)
        local w = 3
        for _, o in ipairs(n.options or {}) do w = math.max(w, m(o, S.text_size) + 1.8) end
        return w, S.row_h + captioned(n)
    end,
    draw = function(n, f, st)
        draw_caption(n, f, st)
        local cur = st.get(n)
        local y = n._y + captioned(n)
        local pid = st.sid(n) .. "#menu"
        if f:button(st.sid(n), n._x, y, n._w, S.row_h, tostring(cur or "") .. "  v", { disabled = n.disabled, tooltip = n.tooltip }) then
            f:open_popup(pid, n._x, y + S.row_h)
        end
        local choice = f:popup(pid, n.options or {}, { width = n._w })
        if choice and (n.options or {})[choice] ~= nil and (n.options[choice] ~= cur) then
            st.put(n, n.options[choice]); if n.action then st.act(n, n.action) end
        end
    end,
    clean_value = function(n, v)
        for _, o in ipairs(n.options or {}) do if o == v then return v end end
        return nil
    end,
}
KINDS.list = {
    stretch = true,
    natural = function(n) return 8, n.height or 5 end,
    draw = function(n, f, st)
        local cur = st.get(n)
        local sel, changed, opened = f:list(st.sid(n), n._x, n._y, n._w, n._h, n.items or {}, cur)
        if changed then st.put(n, sel) end
        if opened and n.action then st.act(n, n.action) end
    end,
    clean_value = function(n, v)
        if not finite(v) then return nil end
        v = math.floor(v)
        if v >= 1 and v <= #(n.items or {}) then return v end
        return nil
    end,
}
KINDS.slots = {
    natural = function(n)
        local cols = clamp(math.floor(n.columns or 9), 1, 32)
        local s = n.size or 1.1
        local rows = math.max(1, ceil(#(n.items or {}) / cols))
        return cols * (s + 0.1) - 0.1, rows * (s + 0.1) - 0.1
    end,
    draw = function(n, f, st)
        local cols = clamp(math.floor(n.columns or 9), 1, 32)
        local s = n.size or 1.1
        local items = n.items or {}
        for i = 1, #items do
            local cx, cy = (i - 1) % cols, (i - 1) // cols
            local it = items[i]
            local click = f:item(n._x + cx * (s + 0.1), n._y + cy * (s + 0.1), s, it and it.name or nil, { count = it and it.count })
            if click then st.act(n, n.action or n.id, { slot = i, button = click.button == "right" and "right" or "left", shift = click.shift and true or false }) end
        end
    end,
}

-- ---- containers -------------------------------------------------------------------------------------------------------------------
local function align_x(n, cw, w, align)
    if align == "center" then return (cw - w) / 2 elseif align == "right" then return cw - w end
    return 0
end

KINDS.column = {
    natural = function(n, m)
        local pad, gap = n.padding or 0, gap_of(n)
        local w, h, count = 0, 0, 0
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                local cw, ch = natural(c, m)
                w = math.max(w, cw); h = h + ch; count = count + 1
            end
        end
        if count > 1 then h = h + gap * (count - 1) end
        return w + pad * 2, h + pad * 2
    end,
    place = function(n, x, y, w)
        local pad, gap = n.padding or 0, gap_of(n)
        local iw = w - pad * 2
        local cy = y + pad
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                local cw = (stretch(c) or c.grow) and iw or math.min(c._nw, iw)
                place(c, x + pad + align_x(n, iw, cw, n.align), cy, cw)
                cy = cy + c._nh + gap
            end
        end
    end,
    draw = function(n, f, st) for _, c in ipairs(kids_of(n)) do if visible(c) then st.draw(c, f) end end end,
}
KINDS.row = {
    natural = function(n, m)
        local gap = gap_of(n)
        local w, h, count = 0, 0, 0
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                local cw, ch = natural(c, m)
                w = w + cw; h = math.max(h, ch); count = count + 1
            end
        end
        if count > 1 then w = w + gap * (count - 1) end
        return w, h
    end,
    place = function(n, x, y, w, h)
        local gap = gap_of(n)
        local used, grows, count = 0, 0, 0
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then used = used + c._nw; count = count + 1; if c.grow or c.fill then grows = grows + 1 end end
        end
        used = used + gap * math.max(0, count - 1)
        local extra = math.max(0, w - used)
        local cx = x
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                local cw = c._nw + ((grows > 0 and (c.grow or c.fill)) and extra / grows or 0)
                local dy = 0
                if n.align == "center" then dy = (h - c._nh) / 2 elseif n.align == "bottom" then dy = h - c._nh end
                place(c, cx, y + dy, cw)
                cx = cx + cw + gap
            end
        end
    end,
}
KINDS.row.draw = KINDS.column.draw
KINDS.grid = {
    natural = function(n, m)
        local cols = clamp(math.floor(n.columns or 2), 1, 16)
        local gap = gap_of(n)
        local widths, heights = {}, {}
        local i = 0
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                local cw, ch = natural(c, m)
                local col, row = i % cols + 1, i // cols + 1
                widths[col] = math.max(widths[col] or 0, cw); heights[row] = math.max(heights[row] or 0, ch)
                i = i + 1
            end
        end
        n._cols, n._rows = widths, heights
        local w, h = 0, 0
        for c = 1, cols do w = w + (widths[c] or 0) end
        for _, v in ipairs(heights) do h = h + v end
        w = w + gap * (math.min(cols, math.max(1, i)) - 1)
        h = h + gap * math.max(0, #heights - 1)
        return w, h
    end,
    place = function(n, x, y, w)
        local cols = clamp(math.floor(n.columns or 2), 1, 16)
        local gap = gap_of(n)
        local i = 0
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                local col, row = i % cols + 1, i // cols + 1
                local cx, cy = x, y
                for k = 1, col - 1 do cx = cx + (n._cols[k] or 0) + gap end
                for k = 1, row - 1 do cy = cy + (n._rows[k] or 0) + gap end
                place(c, cx, cy, (stretch(c) or c.grow) and n._cols[col] or math.min(c._nw, n._cols[col]))
                i = i + 1
            end
        end
    end,
    draw = KINDS.column.draw,
}
KINDS.panel = {
    natural = function(n, m)
        local pad, gap = n.padding or S.padding, gap_of(n)
        local w, h, count = 0, 0, 0
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then local cw, ch = natural(c, m); w = math.max(w, cw); h = h + ch; count = count + 1 end
        end
        if count > 1 then h = h + gap * (count - 1) end
        local title_h = (n.title and n.title ~= "") and 0.9 or 0
        if title_h > 0 then w = math.max(w, m(n.title, 0.42) + 0.2) end
        n._title_h = title_h
        return w + pad * 2, h + pad * 2 + title_h
    end,
    place = function(n, x, y, w)
        local pad, gap = n.padding or S.padding, gap_of(n)
        local iw = w - pad * 2
        local cy = y + pad + n._title_h
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                local cw = (stretch(c) or c.grow) and iw or math.min(c._nw, iw)
                place(c, x + pad, cy, cw)
                cy = cy + c._nh + gap
            end
        end
    end,
    draw = function(n, f, st)
        f:box(n._x, n._y, n._w, n._h, { 0.10, 0.10, 0.12, 1 }, st.theme.field_border)
        if n._title_h > 0 then f:label(n._x + (n.padding or S.padding), n._y + 0.25, n.title, { size = 0.42, color = st.theme.title }) end
        for _, c in ipairs(kids_of(n)) do if visible(c) then st.draw(c, f) end end
    end,
}
KINDS.scroll = {
    stretch = true,
    natural = function(n, m)
        local w, h, count, gap = 0, 0, 0, gap_of(n)
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then local cw, ch = natural(c, m); w = math.max(w, cw); h = h + ch; count = count + 1 end
        end
        if count > 1 then h = h + gap * (count - 1) end
        n._content_h = h
        return w + 0.5, n.height or math.min(h, 8)
    end,
    place = function(n, x, y, w, h)
        local gap = gap_of(n)
        local iw = w - 0.5
        local cy = 0
        for _, c in ipairs(kids_of(n)) do
            if visible(c) then
                place(c, 0, cy, (stretch(c) or c.grow) and iw or math.min(c._nw, iw))
                cy = cy + c._nh + gap
            end
        end
        n._content_h = math.max(0, cy - gap)
    end,
    draw = function(n, f, st)
        f:scroll_area(st.sid(n), n._x, n._y, n._w, n._h, n._content_h, function(sf)
            for _, c in ipairs(kids_of(n)) do if visible(c) then st.draw(c, sf) end end
        end)
    end,
}
KINDS.tabs = {
    natural = function(n, m)
        local bar_w, w, h = 0, 0, 0
        for _, t in ipairs(n.tabs or {}) do
            bar_w = bar_w + math.max(3, m(t.title or "", S.text_size) + 1.2) + 0.2
            local tw, th, count = 0, 0, 0
            for _, c in ipairs(t.children) do
                if visible(c) then local cw, ch = natural(c, m); tw = math.max(tw, cw); th = th + ch + S.gap; count = count + 1 end
            end
            if count > 0 then th = th - S.gap end
            w = math.max(w, tw); h = math.max(h, th)
        end
        return math.max(w, bar_w), S.row_h + 0.4 + h
    end,
    place = function(n, x, y, w)
        for _, t in ipairs(n.tabs or {}) do
            local cy = y + S.row_h + 0.4
            for _, c in ipairs(t.children) do
                if visible(c) then
                    place(c, x, cy, (stretch(c) or c.grow) and w or math.min(c._nw, w))
                    cy = cy + c._nh + S.gap
                end
            end
        end
    end,
    draw = function(n, f, st)
        local sel = st.tab(n)
        local x = n._x
        for i, t in ipairs(n.tabs or {}) do
            local w = math.max(3, st.measure(t.title or "", S.text_size) + 1.2)
            if f:button(st.sid(n) .. "#" .. t.id, x, n._y, w, S.row_h, t.title or "", { selected = (t.id == sel) }) then st.set_tab(n, t.id) end
            x = x + w + 0.2
        end
        for _, t in ipairs(n.tabs or {}) do
            if t.id == sel then for _, c in ipairs(t.children) do if visible(c) then st.draw(c, f) end end end
        end
    end,
}

-- A widget of your own: forms.register_type("mymod:gauge", { natural = function(node, measure) return w, h end,
--     place = function(node, x, y, w, h) end (optional, for containers), draw = function(node, f, st) end,
--     clean = function(clean_node, raw_node) end (copy your props), clean_value = function(node, value) (inputs) })
-- It must be registered on the server and on the players' games (a client mod); a game without it ignores the widget.
function F.register_type(name, def)
    assert(type(name) == "string" and type(def) == "table" and def.natural and def.draw, "forms.register_type(name, { natural, draw })")
    KINDS[name] = def
    PROPS[name] = def.props or {}
    if def.input then INPUT[name] = true end
end

-- ===========================================================================
-- The server: forms open for players
-- ===========================================================================
local instances = {}         -- form id -> instance
local by_player = {}         -- player -> instance
local registered = {}        -- name -> function(ctx, player) -> def
local counter = 0
local buckets = {}           -- player -> { tokens, at }

local Form = {}
Form.__index = Form
F.Form = Form

local function send(player, msg)
    if engine and engine.send_to_player then engine.send_to_player(player, CHANNEL, F.encode(msg)) end
end

-- the widgets of a tree by id, and the actions it can send
local function index(tree)
    local ids, actions = {}, {}
    local function walk(n)
        if n.id then ids[n.id] = n end
        if n.action and n.action ~= "" then actions[n.action] = n end
        if n.type == "button" and n.id and not n.action then actions[n.id] = n end
        if n.type == "slots" and n.id and not n.action then actions[n.id] = n end
        for _, c in ipairs(n.children or {}) do walk(c) end
        for _, t in ipairs(n.tabs or {}) do for _, c in ipairs(t.children) do walk(c) end end
    end
    walk(tree)
    return ids, actions
end

local function wire_tree(tree) return tree end        -- (already clean: data only)

function F.register(name, fn)
    assert(type(name) == "string" and type(fn) == "function", "forms.register(name, function(ctx, player) return def end)")
    registered[name] = fn
end

function F.get(player) return by_player[player] end
function F.is_open(player) return by_player[player] ~= nil end

local function finish(inst, reason, notify_client)
    if not inst or inst.closed then return end
    inst.closed = true
    instances[inst.id] = nil
    if by_player[inst.player] == inst then by_player[inst.player] = nil end
    if notify_client then send(inst.player, { op = "close", fid = inst.id }) end
    if inst.def.on_close then
        local ok, err = pcall(inst.def.on_close, inst.player, inst, reason or "closed")
        if not ok then print("[Forms] on_close: " .. tostring(err)) end
    end
end

function F.close(player, reason)
    local inst = by_player[player]
    if inst then finish(inst, reason or "closed_by_server", true) return true end
    return false
end

function F.open(player, def, ctx)
    assert(type(player) == "string" and player ~= "", "forms.open(player, def): the player's name")
    if type(def) == "string" then
        local fn = registered[def]
        if not fn then error("forms.open: no form registered as '" .. def .. "'", 2) end
        def = fn(ctx or {}, player)
    end
    assert(type(def) == "table" and def.body, "forms.open(player, { title, body = tree, on_action, on_close })")
    local tree, why = F.normalize(def.body)
    if not tree then error("forms.open: " .. tostring(why), 2) end
    local ok, dup = F.validate(def.body)
    if not ok then error("forms.open: " .. tostring(dup), 2) end
    local old = by_player[player]
    if old then finish(old, "replaced", false) end
    counter = counter + 1
    local inst = setmetatable({ id = "f" .. counter, player = player, def = def, tree = tree, data = def.data or {}, opened = F.now() }, Form)
    inst.ids, inst.actions = index(tree)
    instances[inst.id] = inst
    by_player[player] = inst
    send(player, { op = "open", fid = inst.id, title = def.title and tostring(def.title):sub(1, 200) or nil, body = wire_tree(tree), closable = def.closable ~= false, background = def.background == false and false or nil })
    return inst
end

-- change a widget's props: form:set("name", { text = "...", value = 3, items = {...}, disabled = true })
function Form:set(id, props)
    if self.closed then return false end
    local node = self.ids[id]
    if not node or type(props) ~= "table" then return false end
    local patch = { type = node.type, id = id }
    for k, v in pairs(props) do if k ~= "type" and k ~= "id" and k ~= "children" and k ~= "tabs" then patch[k] = v end end
    local clean = clean_node(patch, { count = 0 }, 1)
    if not clean then return false end
    for k, v in pairs(patch) do
        if k ~= "type" and k ~= "id" then node[k] = clean[k]; end
    end
    local out = {}
    for k in pairs(patch) do if k ~= "type" and k ~= "id" then out[k] = clean[k] end end
    self.actions = select(2, index(self.tree))
    send(self.player, { op = "set", fid = self.id, id = id, props = out })
    return true
end

function Form:set_body(tree)
    if self.closed then return false end
    local clean = F.normalize(tree)
    if not clean or not F.validate(tree) then return false end
    self.tree = clean
    self.ids, self.actions = index(clean)
    send(self.player, { op = "body", fid = self.id, body = clean })
    return true
end

function Form:close(reason) finish(self, reason or "closed_by_server", true) end
function Form:get(id) local n = self.ids[id]; return n and copy(n) or nil end

-- What a player's game said: { fid, action, values, extra }. Everything is checked here.
local function cleaned_values(inst, raw)
    local out = {}
    -- every input in the tree has a value (the one the player sent if it is acceptable, else the one the tree has)
    for id, node in pairs(inst.ids) do
        if INPUT[node.type] then
            local k = KINDS[node.type]
            local sent = type(raw) == "table" and raw[id] or nil
            local v = sent ~= nil and k.clean_value and k.clean_value(node, sent) or nil
            if v == nil then
                v = node.value
                if v == nil then
                    if node.type == "checkbox" then v = false elseif node.type == "field" then v = ""
                    elseif node.type == "slider" then v = node.min or 0 elseif node.type == "dropdown" then v = (node.options or {})[1] end
                end
            end
            out[id] = v
        end
    end
    return out
end

local function allow(player)
    local now = F.now()
    local b = buckets[player]
    if not b then b = { tokens = LIMITS.rate, at = now }; buckets[player] = b end
    b.tokens = math.min(LIMITS.rate, b.tokens + (now - b.at) * LIMITS.rate)
    b.at = now
    if b.tokens < 1 then return false end
    b.tokens = b.tokens - 1
    return true
end

local function clean_extra(node, extra)
    if node.type == "slots" then
        if type(extra) ~= "table" then return nil end
        local slot = tonumber(extra.slot)
        if not slot or slot ~= math.floor(slot) or slot < 1 or slot > #(node.items or {}) then return nil end
        return { slot = slot, button = extra.button == "right" and "right" or "left", shift = extra.shift == true }
    end
    if node.type == "button" and node.extra ~= nil then return { value = node.extra } end       -- (the tree's, never the player's)
    return nil
end

function F._receive_action(player, msg)
    if type(msg) ~= "table" or type(msg.fid) ~= "string" or type(msg.action) ~= "string" then return false, "malformed" end
    local inst = instances[msg.fid]
    if not inst or inst.player ~= player or inst.closed then return false, "not your form" end
    if not allow(player) then return false, "too fast" end
    local node = inst.actions[msg.action]
    if not node then return false, "unknown action" end
    if node.disabled then return false, "disabled" end
    if node.type == "slots" and msg.extra == nil then return false, "slot needed" end
    local extra = clean_extra(node, msg.extra)
    if node.type == "slots" and not extra then return false, "bad slot" end
    local values = cleaned_values(inst, msg.values)
    if inst.def.on_action then
        local ok, err = pcall(inst.def.on_action, player, msg.action, values, inst, extra)
        if not ok then print("[Forms] on_action '" .. msg.action .. "': " .. tostring(err)) end
    end
    return true
end

function F._receive_close(player, msg)
    if type(msg) ~= "table" or type(msg.fid) ~= "string" then return false end
    local inst = instances[msg.fid]
    if not inst or inst.player ~= player then return false end
    finish(inst, "closed_by_player", false)
    return true
end

local prev_mod_message = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == CHANNEL .. ":act" or channel == CHANNEL .. ":close" then
        if is_authority() then
            local msg = F.decode(data)
            if msg then
                if channel == CHANNEL .. ":act" then F._receive_action(name, msg) else F._receive_close(name, msg) end
            end
        end
        return
    end
    if prev_mod_message then return prev_mod_message(name, channel, data, ...) end
end

-- a player who leaves loses their form (on_close runs, reason "left")
local function player_gone(name) local inst = by_player[name]; if inst then finish(inst, "left", false) end buckets[name] = nil end
local ev = rawget(_G, "events")
if ev and ev.on then ev.on("player_leave", function(e) player_gone(e.player or e.name) end, { name = "forms_player_leave" }) end

-- ===========================================================================
-- The player's game: draws the form and sends back what was done
-- ===========================================================================
local client = nil           -- { fid, tree, values, tabs, form (ui_kit form), closing_from_server }

local function measure_fn()
    local cap = (ui and ui.text_height and ui.text_height(1)) or nil
    return function(text, size)
        text = tostring(text)
        if ui and ui.text_width and cap and cap > 0 then return (ui.text_width(text, 1) or 0) * size / cap end
        return #text * 0.56 * size
    end
end
F._measure = measure_fn

local function initial(node)
    if node.value ~= nil then return node.value end
    if node.type == "checkbox" then return false elseif node.type == "field" then return ""
    elseif node.type == "slider" then return node.min or 0 elseif node.type == "dropdown" then return (node.options or {})[1] end
    return nil
end

local function collect_values(cl)
    local ids = index(cl.tree)
    local out = {}
    for id, node in pairs(ids) do
        if INPUT[node.type] then
            local v = cl.values[id]
            if v == nil then v = initial(node) end
            if v ~= nil then out[id] = v end
        end
    end
    return out, ids
end

local function client_send_action(cl, node, action, extra)
    if action == "@close" then
        if cl.form then cl.form:close() end
        return
    end
    if not action or action == "" then return end
    local values = collect_values(cl)
    local msg = { fid = cl.fid, action = action, values = values }
    if extra then msg.extra = extra; if extra.value ~= nil and node.type == "button" then msg.extra = nil end end
    if engine and engine.send_to_server then engine.send_to_server(CHANNEL .. ":act", F.encode(msg)) end
end

local function make_state(cl, f, kit)
    local st = { theme = kit.theme }
    st.color = function(c)
        if type(c) == "string" then
            local r, g, b = c:match("^#(%x%x)(%x%x)(%x%x)$")
            if r then return { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 } end
        elseif type(c) == "table" then return c end
        return nil
    end
    st.sid = function(n) return n.id or (tostring(n._x) .. "," .. tostring(n._y)) end
    st.get = function(n)
        local v = n.id and cl.values[n.id]
        if v == nil then v = initial(n) end
        return v
    end
    st.put = function(n, v) if n.id then cl.values[n.id] = v end end
    st.act = function(n, action, extra)
        if n.type == "slider" then cl.pending = { node = n, action = action }; return end      -- (sent when the mouse lets go, or every 0.15 s while dragging)
        client_send_action(cl, n, action, extra)
    end
    st.draw = function(n, frame)
        local k = KINDS[n.type]
        if k and k.draw then
            local ok, err = pcall(k.draw, n, frame, st)
            if not ok then
                if not cl.error_shown then print("[Forms] drawing a " .. tostring(n.type) .. ": " .. tostring(err)); cl.error_shown = true end
            end
        end
    end
    st.tab = function(n)
        local want = cl.tabs[n.id or ""] or n.selected
        for _, t in ipairs(n.tabs or {}) do if t.id == want then return want end end
        return n.tabs and n.tabs[1] and n.tabs[1].id or nil
    end
    st.set_tab = function(n, id) cl.tabs[n.id or ""] = id end
    st.measure = cl.measure
    return st
end

local function layout(cl)
    local m = cl.measure
    local root = cl.tree
    local w, h = natural(root, m)
    local max_w, max_h = S.max_w, S.max_h
    if h > max_h then
        -- too tall: the whole thing scrolls
        root = { type = "scroll", id = "@root", height = max_h, children = { cl.tree } }
        w, h = natural(root, m)
        cl.wrapped = root
    else cl.wrapped = nil end
    w = math.min(math.max(w, 6), max_w)
    place(root, 0, 0, w)
    cl.root, cl.w, cl.h = root, w, math.min(h, max_h)
end

local function open_client(msg)
    local kit_ok, kit = pcall(require, "ui_kit")
    if not (kit_ok and ui and ui.draw_rect) then return end          -- a dedicated server has no window to draw in
    local tree = F.normalize(msg.body)
    if not tree then print("[Forms] the server sent a form this game cannot read"); return end
    if client and client.form then client.silent = true; client.form:close() end
    local cl = { fid = tostring(msg.fid), tree = tree, values = {}, tabs = {}, measure = measure_fn(), title = msg.title }
    layout(cl)
    local title_w = cl.title and (cl.measure(cl.title, 0.55) + 1) or 0
    local width = math.max(cl.w, title_w)
    cl.form = kit.form{
        id = "forms:" .. cl.fid, width = width, height = cl.h, title = cl.title,
        close_on_click_outside = false, background = msg.background,
        draw = function(f)
            if client ~= cl then return end
            local st = make_state(cl, f, kit)
            st.draw(cl.root, f)
            local p = cl.pending
            if p then
                local now = F.now()
                local down = ui.is_mouse_down and ui.is_mouse_down("left")
                if not down or now - (cl.last_pending or 0) >= 0.15 then
                    cl.pending, cl.last_pending = nil, now
                    client_send_action(cl, p.node, p.action)
                end
            end
        end,
        on_close = function()
            if client == cl then
                client = nil
                if not cl.silent and engine and engine.send_to_server then engine.send_to_server(CHANNEL .. ":close", F.encode({ fid = cl.fid })) end
            end
        end,
    }
    client = cl
    cl.form:open({})
end

local function find_node(tree, id)
    local ids = index(tree)
    return ids[id]
end

local function receive(msg)
    if type(msg) ~= "table" then return end
    if msg.op == "open" then open_client(msg)
    elseif msg.op == "set" and client and client.fid == msg.fid and type(msg.props) == "table" then
        local node = find_node(client.tree, tostring(msg.id))
        if node then
            local patch = { type = node.type, id = node.id }
            for k, v in pairs(msg.props) do patch[k] = v end
            local clean = clean_node(patch, { count = 0 }, 1)
            if clean then
                for k in pairs(msg.props) do node[k] = clean[k] end
                if msg.props.value ~= nil and node.id then client.values[node.id] = nil end
                layout(client)
            end
        end
    elseif msg.op == "body" and client and client.fid == msg.fid then
        local tree = F.normalize(msg.body)
        if tree then client.tree = tree; layout(client) end
    elseif msg.op == "close" and client and client.fid == msg.fid then
        client.silent = true
        if client.form then client.form:close() end
        client = nil
    end
end
F._receive = receive
function F._client() return client end

local prev_server_message = on_server_message
function on_server_message(channel, data, ...)
    if channel == CHANNEL then
        local msg = F.decode(data)
        if msg then receive(msg) end
        return
    end
    if prev_server_message then return prev_server_message(channel, data, ...) end
end

-- leaving the server: its form goes
local prev_mode = on_game_mode
function on_game_mode(mode, ...)
    if mode == nil and client and client.form then client.silent = true; client.form:close(); client = nil end
    if prev_mode then return prev_mode(mode, ...) end
end

return F
