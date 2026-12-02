-- JEI - Just Enough Items (a stress test of the engine's modding API)
-- ---------------------------------------------------------------------------------------------
--   Beside your inventory: a panel with every item, and a search box (type, or @modname to filter by mod).
--   Click an item (or hover it and press R)   how to make it
--   Right-click it (or hover and press U)     what it is used for
--   Click an ingredient                       its recipes in turn;  Backspace / the < button goes back
--   Creative: JEI is off there (the creative inventory fills the screen); jei.in_creative = true turns it on.
--
-- For other mods (use `if jei then ... end`, so your mod works without it):
--   jei.add_provider(function(emit)
--       emit{ type = "smelting", title = "Smelting", w = 1, h = 1, cells = { "iron_ore" },
--             output = { item = "iron_ingot", count = 1 }, note = "10 s in a furnace" }
--   end)
--     cells: the ingredients row by row (w x h; nil = empty). Any `type` works; recipes are listed under their title.
--   jei.refresh()          the providers run again (after your mod added recipes later)
--
-- Uses: ui.draw_block_icon / draw_rect / draw_text, ui.get_all_blocks / get_block_info, ui.get_mouse,
--       ui.get_typed_text, hooks render_inventory / render_creative_inventory / handle_*_click / _scroll / _key,
--       survival.crafts (survival/inventory.lua), furnaces.recipes (lualib/furnaces.lua), engine.give_item
-- ---------------------------------------------------------------------------------------------

jei = jei or {}
jei.in_creative = false   -- JEI stays out of creative mode (its inventory fills the screen); a game can set this to true

local providers = {}
local by_output, by_input = {}, {}
local built = false

-- ---------------------------------------------------------------------------------------------
-- Recipes
-- ---------------------------------------------------------------------------------------------
local function emit(r)
    if type(r) ~= "table" or not r.output or not r.output.item or type(r.cells) ~= "table" then return end
    r.w = r.w or 1; r.h = r.h or 1; r.title = r.title or r.type or "Recipe"
    local o = r.output.item
    by_output[o] = by_output[o] or {}; table.insert(by_output[o], r)
    local seen = {}
    for i = 1, r.w * r.h do
        local it = r.cells[i]
        if it and it ~= "" and not seen[it] then
            seen[it] = true
            by_input[it] = by_input[it] or {}; table.insert(by_input[it], r)
        end
    end
end

local function builtin(emit_)
    -- survival crafting (needs survival.crafts: one line in survival/inventory.lua, `survival.crafts = recipes`)
    if survival and not survival.crafts then
        print("[JEI] survival.crafts is missing, so crafting recipes can't be listed. Add `survival.crafts = recipes` after `local recipes = {}` in survival/inventory.lua.")
    end
    for _, c in ipairs((survival and survival.crafts) or {}) do
        local cells, w, h = {}, 1, 1
        if c.shapeless then
            local n = #c.items
            w = n <= 1 and 1 or (n <= 4 and 2 or 3); h = math.ceil(n / w)
            for i, it in ipairs(c.items) do cells[i] = it end
        else
            h = #c.rows
            for _, row in ipairs(c.rows) do w = math.max(w, #row) end
            for y, row in ipairs(c.rows) do for x = 1, w do local it = row[x]; if it and it ~= "" then cells[(y - 1) * w + x] = it end end end
        end
        local big = w > 2 or h > 2
        emit_{ type = "crafting", title = c.shapeless and "Crafting (shapeless)" or "Crafting", w = w, h = h, cells = cells,
               output = { item = c.output, count = c.count or 1 }, note = big and "Needs a workbench" or nil }
    end
    -- furnaces
    local ok, furnaces = pcall(require, "furnaces")
    if ok and type(furnaces) == "table" and furnaces.recipes then
        local names = {}
        for input in pairs(furnaces.recipes) do names[#names + 1] = input end
        table.sort(names)
        for _, input in ipairs(names) do
            local r = furnaces.recipes[input]
            emit_{ type = "smelting", title = "Smelting", w = 1, h = 1, cells = { input },
                   output = { item = r.output, count = r.count or 1 }, note = (r.time or 10) .. " s in a furnace" }
        end
    end
end

local function rebuild()
    by_output, by_input = {}, {}
    builtin(emit)
    for _, p in ipairs(providers) do
        local ok, err = pcall(p, emit)
        if not ok then print("[JEI] a recipe provider failed: " .. tostring(err)) end
    end
    built = true
end

function jei.add_provider(fn) providers[#providers + 1] = fn; built = false end
function jei.refresh() built = false end

-- ---------------------------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------------------------
local info_cache = {}
local function info(name)
    local i = info_cache[name]
    if i == nil then i = (ui.get_block_info and ui.get_block_info(name)) or false; info_cache[name] = i end
    return i
end
local function label(name)
    local i = info(name)
    return (i and i.description and i.description ~= "") and i.description or name
end

local all_items, items_for = nil, nil
local function matching(search)
    if not all_items then all_items = ui.get_all_blocks and ui.get_all_blocks() or {} end
    if items_for and items_for.search == search then return items_for.list end
    local list = {}
    local q = search:lower()
    local mod = q:match("^@(%S*)")
    local text = mod and (q:match("^@%S*%s+(.*)$") or "") or q
    for _, name in ipairs(all_items) do
        local ok = true
        if mod then local i = info(name); ok = i and ((i.mod or ""):lower():find(mod, 1, true) ~= nil) end
        if ok and text ~= "" then ok = name:lower():find(text, 1, true) or label(name):lower():find(text, 1, true) end
        if ok then list[#list + 1] = name end
    end
    items_for = { search = search, list = list }
    return list
end

-- ---------------------------------------------------------------------------------------------
-- State and drawing
-- ---------------------------------------------------------------------------------------------
local st = { search = "", focus = false, page = 1, view = nil, back = {}, rpage = 1 }
local regions = {}      -- this frame's clickable boxes: { x, y, w, h, kind, item?, ... }
local bounds = {}       -- the panels: { x, y, w, h }
local hover_item = nil

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function inside(mx, my, r) return mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h end
local function rect(x, y, w, h, r, g, b, a) ui.draw_rect(x, y, w, h, r, g, b, a or 1) end
local function text(str, x, y, scale, r, g, b, a)         -- y = the top of the text
    ui.draw_text(str, x, y + ui.text_height(scale), scale, r, g, b, a or 1)
end

local function open_view(item, mode)
    if st.view and (st.view.item ~= item or st.view.mode ~= mode) then st.back[#st.back + 1] = st.view end
    st.view = { item = item, mode = mode }
    st.rpage = 1
end
local function go_back()
    if #st.back > 0 then st.view = table.remove(st.back); st.rpage = 1 else st.view = nil end
end

local function slot(x, y, size, item, count, hot)
    rect(x, y, size, size, 0.22, 0.23, 0.27, 1)
    rect(x, y, size, 1, 0.1, 0.1, 0.12, 1); rect(x, y, 1, size, 0.1, 0.1, 0.12, 1)
    if hot then rect(x, y, size, size, 1, 1, 1, 0.22) end
    if item then
        local pad = math.floor(size * 0.1)
        ui.draw_block_icon(item, x + pad, y + pad, size - 2 * pad)
        if count and count > 1 then
            local fs = size / 36
            local s = tostring(count)
            local tx, ty = x + size - ui.text_width(s, fs) - 2, y + size - ui.text_height(fs) - 3
            text(s, tx + 1, ty + 1, fs, 0, 0, 0, 1)
            text(s, tx, ty, fs, 1, 1, 1, 1)
        end
    end
end

local function button(x, y, w, h, str, fs, hot, kind, extra)
    rect(x, y, w, h, hot and 0.34 or 0.24, hot and 0.36 or 0.25, hot and 0.42 or 0.30, 1)
    text(str, x + (w - ui.text_width(str, fs)) / 2, y + (h - ui.text_height(fs)) / 2, fs, 1, 1, 1, 1)
    local r = { x = x, y = y, w = w, h = h, kind = kind }
    if extra then for k, v in pairs(extra) do r[k] = v end end
    regions[#regions + 1] = r
end

local function tooltip(mx, my, W, H, lines, fs)
    local w, h = 0, 0
    for _, l in ipairs(lines) do w = math.max(w, ui.text_width(l[1], fs)); h = h + ui.text_height(fs) + 3 end
    w = w + 12; h = h + 6
    local x, y = clamp(mx + 14, 4, W - w - 4), clamp(my - h - 4, 4, H - h - 4)
    rect(x, y, w, h, 0.06, 0.04, 0.1, 0.96); rect(x, y, w, 1, 0.5, 0.35, 0.8, 1); rect(x, y + h - 1, w, 1, 0.5, 0.35, 0.8, 1)
    local ty = y + 4
    for _, l in ipairs(lines) do text(l[1], x + 6, ty, fs, l[2] or 1, l[3] or 1, l[4] or 1, 1); ty = ty + ui.text_height(fs) + 3 end
end

local function draw_recipes(L)
    local v = st.view
    local list = ((v.mode == "recipes") and by_output or by_input)[v.item] or {}
    local x, y, w, h, fs, cell = L.lx, L.y, L.pw, L.h, L.fs, L.cell
    rect(x, y, w, h, 0.07, 0.08, 0.11, 0.95)
    bounds[#bounds + 1] = { x = x, y = y, w = w, h = h }
    local pad = L.pad
    -- header
    button(x + pad, y + pad, cell * 0.8, cell * 0.8, "<", fs, false, "back")
    slot(x + pad * 2 + cell * 0.8, y + pad, cell * 0.8, v.item, nil, false)
    regions[#regions + 1] = { x = x + pad * 2 + cell * 0.8, y = y + pad, w = cell * 0.8, h = cell * 0.8, kind = "item", item = v.item }
    text(label(v.item), x + pad * 3 + cell * 1.6, y + pad, fs, 1, 1, 1, 1)
    text((v.mode == "recipes" and "How to make it" or "Used in"), x + pad * 3 + cell * 1.6, y + pad + ui.text_height(fs) + 3, fs * 0.8, 0.7, 0.75, 0.85, 1)
    button(x + w - pad - cell * 0.8, y + pad, cell * 0.8, cell * 0.8, "x", fs, false, "close")
    local ty = y + pad * 2 + cell * 0.8
    local half = (w - 2 * pad) / 2
    button(x + pad, ty, half - 2, cell * 0.7, "Recipes", fs * 0.9, v.mode == "recipes", "tab", { mode = "recipes" })
    button(x + pad + half + 2, ty, half - 2, cell * 0.7, "Uses", fs * 0.9, v.mode == "uses", "tab", { mode = "uses" })
    local top = ty + cell * 0.7 + pad
    if #list == 0 then
        text(v.mode == "recipes" and "No recipe found." or "Not used in any recipe.", x + pad, top + pad, fs, 0.8, 0.8, 0.85, 1)
        return
    end
    -- cards
    local cc = math.floor(cell * 0.9)
    local function card_h(r) return ui.text_height(fs) + pad + r.h * cc + (r.note and (ui.text_height(fs * 0.8) + pad) or 0) + pad * 2 end
    local first = clamp(st.rpage, 1, #list)
    st.rpage = first
    local cy, shown = top, 0
    for i = first, #list do
        local r = list[i]
        local ch = card_h(r)
        if shown > 0 and cy + ch > y + h - pad - cell * 0.7 then break end
        rect(x + pad, cy, w - 2 * pad, ch - pad, 0.13, 0.14, 0.18, 1)
        text(r.title, x + pad * 2, cy + pad * 0.5, fs * 0.85, 0.85, 0.85, 0.5, 1)
        local gy = cy + ui.text_height(fs) + pad
        for gyi = 0, r.h - 1 do for gxi = 0, r.w - 1 do
            local item = r.cells[gyi * r.w + gxi + 1]
            local sx, sy = x + pad * 2 + gxi * cc, gy + gyi * cc
            slot(sx, sy, cc - 2, item, nil, false)
            if item then regions[#regions + 1] = { x = sx, y = sy, w = cc - 2, h = cc - 2, kind = "item", item = item } end
        end end
        local ax = x + pad * 2 + r.w * cc + pad
        local ay = gy + (r.h * cc) / 2
        rect(ax, ay - 2, cc * 0.6, 4, 0.8, 0.8, 0.8, 1)
        ui.draw_triangle(ax + cc * 0.6, ay - cc * 0.18, ax + cc * 0.6, ay + cc * 0.18, ax + cc * 0.85, ay, 0.8, 0.8, 0.8, 1)
        local ox = ax + cc * 0.85 + pad
        local oy = gy + (r.h * cc - cc) / 2
        slot(ox, oy, cc - 2, r.output.item, r.output.count, false)
        regions[#regions + 1] = { x = ox, y = oy, w = cc - 2, h = cc - 2, kind = "item", item = r.output.item }
        if r.note then text(r.note, x + pad * 2, gy + r.h * cc + pad * 0.5, fs * 0.8, 0.7, 0.75, 0.85, 1) end
        cy = cy + ch
        shown = shown + 1
    end
    local last = first + shown - 1
    local by = y + h - pad - cell * 0.7
    button(x + pad, by, cell * 0.7, cell * 0.7, "<", fs, false, "rprev")
    local s = first .. "-" .. last .. " / " .. #list
    text(s, x + (w - ui.text_width(s, fs * 0.9)) / 2, by + (cell * 0.7 - ui.text_height(fs * 0.9)) / 2, fs * 0.9, 0.85, 0.85, 0.9, 1)
    button(x + w - pad - cell * 0.7, by, cell * 0.7, cell * 0.7, ">", fs, false, "rnext", { step = shown })
end

function jei.draw(W, H, narrow)
    if not ui or not ui.draw_rect or not ui.get_all_blocks then return end
    if not built then rebuild() end
    regions, bounds = {}, {}
    local mx, my = ui.get_mouse()
    local Sc = clamp(math.floor(math.min(W / 480, H / 360) * 2) / 2, 1, 4)
    local cell = math.floor(18 * Sc)
    local pad = math.floor(3 * Sc)
    local cols = narrow and 3 or (W >= 1000 and 6 or (W >= 700 and 4 or 3))   -- (narrower beside the wide creative window)
    local pw = cols * cell + 2 * pad
    local m = math.floor(6 * Sc)
    local L = { S = Sc, cell = cell, pad = pad, pw = pw, fs = 0.5 * Sc, x = W - pw - m, lx = m, y = m, h = H - 2 * m }
    local fs = L.fs

    -- typed text goes into the search box
    if st.focus then
        local typed = ui.get_typed_text and ui.get_typed_text() or ""
        if typed ~= "" then
            st.search = (st.search .. typed):sub(1, 40); st.page = 1
        end
    end

    -- the item panel
    local x, y, w, h = L.x, L.y, L.pw, L.h
    rect(x, y, w, h, 0.07, 0.08, 0.11, 0.95)
    bounds[#bounds + 1] = { x = x, y = y, w = w, h = h }
    local sh = cell * 0.8
    local box = { x = x + pad, y = y + pad, w = w - 2 * pad, h = sh }
    rect(box.x, box.y, box.w, box.h, st.focus and 0.2 or 0.13, st.focus and 0.22 or 0.14, st.focus and 0.3 or 0.18, 1)
    regions[#regions + 1] = { x = box.x, y = box.y, w = box.w, h = box.h, kind = "search" }
    local shown_text = st.search
    if shown_text == "" and not st.focus then
        text("Search (@mod)", box.x + pad, box.y + (box.h - ui.text_height(fs)) / 2, fs, 0.5, 0.5, 0.55, 1)
    else
        while #shown_text > 1 and ui.text_width(shown_text, fs) > box.w - 2 * pad - 4 do shown_text = shown_text:sub(2) end
        text(shown_text, box.x + pad, box.y + (box.h - ui.text_height(fs)) / 2, fs, 1, 1, 1, 1)
        if st.focus and ui.get_time() % 1 < 0.5 then
            rect(box.x + pad + ui.text_width(shown_text, fs) + 1, box.y + 3, 1, box.h - 6, 1, 1, 1, 1)
        end
    end
    local gridTop = box.y + box.h + pad
    local footer = cell * 0.7
    local rows = math.max(1, math.floor((y + h - pad - footer - gridTop - pad) / cell))
    local list = matching(st.search)
    local per = cols * rows
    local pages = math.max(1, math.ceil(#list / per))
    st.page = clamp(st.page, 1, pages)
    hover_item = nil
    for i = 0, per - 1 do
        local name = list[(st.page - 1) * per + i + 1]
        local sx = x + pad + (i % cols) * cell
        local sy = gridTop + math.floor(i / cols) * cell
        local hot = name and mx >= sx and mx < sx + cell and my >= sy and my < sy + cell
        slot(sx, sy, cell - 1, name, nil, hot)
        if name then
            regions[#regions + 1] = { x = sx, y = sy, w = cell - 1, h = cell - 1, kind = "item", item = name }
            if hot then hover_item = name end
        end
    end
    local fy = y + h - pad - footer
    button(x + pad, fy, footer, footer, "<", fs, false, "pprev")
    button(x + w - pad - footer, fy, footer, footer, ">", fs, false, "pnext", { pages = pages })
    local ps = st.page .. " / " .. pages
    text(ps, x + (w - ui.text_width(ps, fs * 0.9)) / 2, fy + (footer - ui.text_height(fs * 0.9)) / 2, fs * 0.9, 0.85, 0.85, 0.9, 1)

    -- the recipe panel
    if st.view then draw_recipes(L) end

    -- hover tooltip over any item in either panel
    local hot_item = hover_item
    for _, r in ipairs(regions) do
        if r.kind == "item" and inside(mx, my, r) then hot_item = r.item end
    end
    hover_item = hot_item
    if hot_item then
        local i = info(hot_item)
        local lines = { { label(hot_item), 1, 1, 1 } }
        if label(hot_item) ~= hot_item then lines[#lines + 1] = { hot_item, 0.6, 0.6, 0.65 } end
        local nr, nu = #(by_output[hot_item] or {}), #(by_input[hot_item] or {})
        lines[#lines + 1] = { "R: recipes (" .. nr .. ")   U: uses (" .. nu .. ")", 0.6, 0.8, 1 }
        if i and i.mod and i.mod ~= "" then lines[#lines + 1] = { "Mod: " .. i.mod, 0.5, 0.5, 0.9 } end
        tooltip(mx, my, W, H, lines, fs * 0.9)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Input: each returns true when JEI used it
-- ---------------------------------------------------------------------------------------------
local function in_panel(mx, my)
    for _, b in ipairs(bounds) do if inside(mx, my, b) then return true end end
    return false
end

function jei.click(mx, my, button, shift)
    local hit
    for i = #regions, 1, -1 do if inside(mx, my, regions[i]) then hit = regions[i]; break end end
    if not in_panel(mx, my) then st.focus = false; return false end
    st.focus = false
    if not hit then return true end
    local k = hit.kind
    if k == "search" then st.focus = true
    elseif k == "pprev" then st.page = math.max(1, st.page - 1)
    elseif k == "pnext" then st.page = math.min(hit.pages or st.page, st.page + 1)
    elseif k == "rprev" then st.rpage = math.max(1, st.rpage - 1)
    elseif k == "rnext" then st.rpage = st.rpage + math.max(1, hit.step or 1)
    elseif k == "back" then go_back()
    elseif k == "close" then st.view = nil; st.back = {}
    elseif k == "tab" then if st.view then st.view.mode = hit.mode; st.rpage = 1 end
    elseif k == "item" then
        if button == "right" then open_view(hit.item, "uses")
        elseif shift and engine.is_creative and engine.is_creative() then engine.give_item(hit.item, 64)
        else open_view(hit.item, "recipes") end
    end
    return true
end

function jei.key(key, action, mods)
    local press = action == ui.actions.PRESS or action == ui.actions.REPEAT
    if st.focus then
        if press then
            if key == ui.keys.ESCAPE or key == ui.keys.ENTER or key == ui.keys.KP_ENTER then st.focus = false
            elseif key == ui.keys.BACKSPACE then st.search = st.search:sub(1, -2); st.page = 1 end
        end
        return true
    end
    if not press then return false end
    if hover_item then
        if key == ui.keys.R then open_view(hover_item, "recipes"); return true end
        if key == ui.keys.U then open_view(hover_item, "uses"); return true end
    end
    if key == ui.keys.BACKSPACE and st.view then go_back(); return true end
    return false
end

function jei.scroll(dy)
    local mx, my = ui.get_mouse()
    if not in_panel(mx, my) then return false end
    if st.view and mx < bounds[1].x then st.rpage = math.max(1, st.rpage - (dy > 0 and 1 or -1))
    else st.page = math.max(1, st.page - (dy > 0 and 1 or -1)) end
    return true
end

-- ---------------------------------------------------------------------------------------------
-- Hooks: the survival inventory and the creative inventory (chained)
-- ---------------------------------------------------------------------------------------------
local function creative_now() return engine.is_creative and engine.is_creative() end
local function survival_open()
    if creative_now() and not jei.in_creative then return false end
    return survival and survival.inventory and survival.inventory.is_open and survival.inventory.is_open()
end
local function creative_on() return jei.in_creative end

local prev_render = render_inventory
function render_inventory(W, H, ...)
    if prev_render then prev_render(W, H, ...) end
    if survival_open() then jei.draw(W, H) end
end
local prev_click = handle_inventory_click
function handle_inventory_click(mx, my, W, H, button, shift, ...)
    if survival_open() and jei.click(mx, my, button, shift) then return true end
    if prev_click then return prev_click(mx, my, W, H, button, shift, ...) end
    return false
end
local prev_key = handle_inventory_key
function handle_inventory_key(key, action, mods, ...)
    if survival_open() and jei.key(key, action, mods) then return true end
    if prev_key then return prev_key(key, action, mods, ...) end
    return false
end
local prev_scroll = handle_inventory_scroll
function handle_inventory_scroll(dy, ...)
    if survival_open() and jei.scroll(dy) then return end
    if prev_scroll then return prev_scroll(dy, ...) end
end

local prev_crender = render_creative_inventory
function render_creative_inventory(W, H, ...)
    if prev_crender then prev_crender(W, H, ...) end
    if creative_on() then jei.draw(W, H, true) end
end
local prev_cclick = handle_creative_click
function handle_creative_click(mx, my, W, H, button, shift, ...)
    if creative_on() and jei.click(mx, my, button, shift) then return true end
    if prev_cclick then return prev_cclick(mx, my, W, H, button, shift, ...) end
end
local prev_ckey = handle_creative_key
function handle_creative_key(key, action, mods, ...)
    if creative_on() and jei.key(key, action, mods) then return true end
    if prev_ckey then return prev_ckey(key, action, mods, ...) end
    return false
end
local prev_cscroll = handle_creative_scroll
function handle_creative_scroll(dy, ...)
    if creative_on() and jei.scroll(dy) then return end
    if prev_cscroll then return prev_cscroll(dy, ...) end
end
local prev_cchar = handle_creative_char
function handle_creative_char(cp, ch, ...)
    if creative_on() and st.focus then return true end            -- (typed text is read in jei.draw)
    if prev_cchar then return prev_cchar(cp, ch, ...) end
    return false
end

print("[JEI] loaded")
