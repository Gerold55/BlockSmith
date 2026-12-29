-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- mods_menu.lua - "Mods" screen from the title screen
-- ---------------------------------------------------------------------------
-- Lists every mod found in the mod folders, with details for the selected one: its logo, a
-- preview picture, who made it, whether it loaded, and a switch to turn it on or off.
-- Everything here is editable.
--
-- A mod is either a folder (optionally with a mod.conf) or a loose .lua file.
--
-- For developers - how to give your mod a face on this screen (all optional):
--   mods/mymod/icon.png       a small square logo (64x64 or 128x128 works well), shown in the list
--   mods/mymod/preview.png    a picture of what it does (a screenshot, 16:9 or so), shown large
--   mods/mymod/mod.conf       icon = pictures/logo.png       (another name or folder, inside the mod)
--                             image = pictures/shot.png
--                             title, author, description, version, depends
-- Without them a mod gets a coloured tile with its first letter, and a plain panel. Picture
-- files must be inside the mod's own folder.
--
-- Engine functions used:
--   engine.list_mods()        -> { { id, title, author, description, version, depends,
--                                    image, icon,
--                                    source, path, status, error, lua_files, is_folder,
--                                    enabled, required, restart_needed, client }, ... }
--                                client = true: one of the player's client mods (clientmods/,
--                                id "client:<name>"): off until switched on here
--                                status = "loaded" | "error" | "not_loaded"
--   engine.set_mod_enabled(id, on)
--   engine.open_mods_folder(["client"])   ("client" = the clientmods folder)
--   engine.back_to_title()
--
-- C++ calls:
--   render_mods(W, H)
--   handle_mods_click(mx, my, W, H)
--   handle_mods_scroll(dy)
--   handle_mods_key(key, action, mods)   -> true = handled
--   on_mods_opened()
-- ---------------------------------------------------------------------------

print("[UI] mods_menu.lua loaded")

-- translations: the engine's own texts are in mods/base/lang/*.json (see lang.lua)
local function T(key, ...) return lang.t(key, ...) end

-- ===========================================================================
-- THEME (the same look as the Singleplayer and Settings pages)
-- ===========================================================================

local C = {
    dim           = { 0.00, 0.00, 0.00, 0.62 },
    panel         = { 0.09, 0.10, 0.13, 0.96 },
    panel_dark    = { 0.05, 0.06, 0.08, 0.94 },
    edge          = { 1.00, 1.00, 1.00, 0.10 },
    divider       = { 1.00, 1.00, 1.00, 0.07 },
    accent        = { 1.00, 0.78, 0.28, 1.00 },
    accent_hover  = { 1.00, 0.85, 0.42, 1.00 },
    accent_text   = { 0.10, 0.08, 0.04, 1.00 },
    title         = { 1.00, 1.00, 1.00, 1.00 },
    text          = { 0.90, 0.91, 0.93, 1.00 },
    detail        = { 0.60, 0.62, 0.67, 1.00 },
    faint         = { 0.42, 0.44, 0.50, 1.00 },
    row_hover     = { 1.00, 1.00, 1.00, 0.04 },
    row_selected  = { 1.00, 1.00, 1.00, 0.08 },
    control_edge  = { 1.00, 1.00, 1.00, 0.16 },
    control_hover = { 1.00, 1.00, 1.00, 0.42 },
    good          = { 0.40, 0.85, 0.50, 1.00 },
    warn          = { 1.00, 0.82, 0.36, 1.00 },
    bad           = { 1.00, 0.45, 0.40, 1.00 },
    off           = { 0.45, 0.47, 0.52, 1.00 },
    info          = { 0.45, 0.70, 0.98, 1.00 },
    knob          = { 0.96, 0.97, 0.98, 1.00 },
}
local FONT = { char_w = 10, char_h = 14, base_scale = 0.5 }

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function inside(mx, my, x, y, w, h) return mx >= x and mx < x + w and my >= y and my < y + h end
local function rect(x, y, w, h, c, a)
    if w <= 0 or h <= 0 then return end
    ui.draw_rect(x, y, w, h, c[1], c[2], c[3], (c[4] or 1) * (a or 1))
end
-- a box with its corners cut by r
local function box(x, y, w, h, r, c, a)
    rect(x + r, y, w - 2 * r, h, c, a)
    rect(x, y + r, r, h - 2 * r, c, a)
    rect(x + w - r, y + r, r, h - 2 * r, c, a)
end
local function outline(x, y, w, h, r, c, t)
    t = t or 1
    rect(x + r, y, w - 2 * r, t, c)
    rect(x + r, y + h - t, w - 2 * r, t, c)
    rect(x, y + r, t, h - 2 * r, c)
    rect(x + w - t, y + r, t, h - 2 * r, c)
end
local function text_width(str, scale)
    if ui.text_width then return ui.text_width(str, scale) end
    return #str * FONT.char_w * scale
end
local function text_height(scale)
    if ui.text_height then return ui.text_height(scale) end
    return FONT.char_h * scale
end
local function text(str, x, y, scale, c, shadow, S)
    y = y + text_height(scale)
    if shadow then ui.draw_text(str, x + S, y + S, scale, 0, 0, 0, (c[4] or 1) * 0.45) end
    ui.draw_text(str, x, y, scale, c[1], c[2], c[3], c[4] or 1)
end
local function text_mid(str, x, y, h, scale, c, shadow, S)
    text(str, x, y + (h - text_height(scale)) / 2, scale, c, shadow, S)
end
local function text_center(str, cx, y, h, scale, c, shadow, S)
    text_mid(str, cx - text_width(str, scale) / 2, y, h, scale, c, shadow, S)
end
local function fit(str, w, scale)
    if text_width(str, scale) <= w then return str end
    while #str > 1 and text_width(str .. "...", scale) > w do str = str:sub(1, -2) end
    return str .. "..."
end
-- Splits text into lines that fit `width` pixels
local function wrap(str, width, scale)
    local lines = {}
    for paragraph in (str .. "\n"):gmatch("(.-)\n") do
        local line = ""
        for found in paragraph:gmatch("%S+") do
            local word = found
            while text_width(word, scale) > width and #word > 1 do   -- a word too long for a line: broken
                local cut = #word
                while cut > 1 and text_width(word:sub(1, cut), scale) > width do cut = cut - 1 end
                if line ~= "" then lines[#lines + 1] = line; line = "" end
                lines[#lines + 1] = word:sub(1, cut)
                word = word:sub(cut + 1)
            end
            if line == "" then line = word
            elseif text_width(line .. " " .. word, scale) <= width then line = line .. " " .. word
            else lines[#lines + 1] = line; line = word end
        end
        lines[#lines + 1] = line
    end
    return lines
end
local function gui_scale(W, H)
    return clamp(math.floor(math.min(W / 480, H / 360) * 2) / 2, 1, 4)
end

-- Buttons: "primary" (gold) or "secondary" (outlined)
local function button(b, mx, my, S, fs)
    local enabled = b.enabled ~= false
    local hov = enabled and inside(mx, my, b.x, b.y, b.w, b.h)
    if hov and narrator and narrator.hover then narrator.hover("btn:" .. tostring(b.label), tostring(b.label) .. ", " .. narrator.word("button")) end
    local tc = C.text
    if b.kind == "primary" then
        box(b.x, b.y, b.w, b.h, 2 * S, hov and C.accent_hover or C.accent, enabled and 1 or 0.35)
        rect(b.x + 2 * S, b.y + b.h - S, b.w - 4 * S, S, { 0, 0, 0, 0.25 })
        tc = C.accent_text
    else
        box(b.x, b.y, b.w, b.h, S, { 1, 1, 1, hov and 0.14 or 0.06 })
        outline(b.x, b.y, b.w, b.h, S, hov and C.control_hover or C.control_edge)
    end
    if not enabled then tc = { tc[1], tc[2], tc[3], 0.45 } end
    text_center(b.label, b.x + b.w / 2, b.y, b.h, fs, tc, false, S)
end

-- A small rounded label: "Loaded", "In use"... returns its width
local function pill(str, x, y, h, scale, color, S)
    local w = text_width(str, scale) + 10 * S
    box(x, y, w, h, 2 * S, color, 0.20)
    text_center(str, x + w / 2, y, h, scale, color, false, S)
    return w
end

-- An on/off switch
local function switch(x, y, w, h, on, locked, S)
    local col = on and (locked and C.off or C.good) or { 1, 1, 1, 0.14 }
    box(x, y, w, h, 2 * S, col, locked and 0.7 or 1)
    local k = h - 4 * S
    rect(on and (x + w - k - 2 * S) or (x + 2 * S), y + 2 * S, k, k, C.knob, locked and 0.6 or 1)
end

local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
    return h
end
local function tint_of(name)
    local hue = (hash(name or "?") % 360) / 360
    local function ch(o) return 0.42 + 0.22 * math.cos(6.2832 * (hue + o)) end
    return { ch(0), ch(0.33), ch(0.67) }
end

-- Images are asked for their size once
local sizes = {}
local function image_size(path)
    if not path or path == "" or not ui.get_image_size then return nil end
    local s = sizes[path]
    if s == nil then
        local w, h = ui.get_image_size(path)
        s = (w and h and w > 0 and h > 0) and { w = w, h = h } or false
        sizes[path] = s
    end
    return s or nil
end

-- The small square logo of a mod or pack: its icon, or - until the developer adds one - a
-- coloured tile with its first letter
local function icon_tile(path, name, x, y, size, S, fs)
    if image_size(path) and ui.draw_image then
        rect(x, y, size, size, { 0, 0, 0, 0.35 })
        ui.draw_image(path, x, y, size, size)
    else
        local t = tint_of(name)
        box(x, y, size, size, 2 * S, { t[1] * 0.75, t[2] * 0.75, t[3] * 0.75, 1 })
        rect(x, y, size, math.max(1, S), { 1, 1, 1, 0.18 })
        text_center(((name or "?"):match("[%w]") or "?"):upper(), x + size / 2, y, size, fs * 1.5, C.title, true, S)
    end
    outline(x, y, size, size, 0, { 1, 1, 1, 0.14 })
end

-- The large picture of a mod or pack, fitted in w x h (its whole picture, on a dark ground);
-- without one, a soft coloured panel
local function preview_panel(path, name, x, y, w, h, S, fs, hint)
    rect(x, y, w, h, { 0, 0, 0, 0.45 })
    local size = image_size(path)
    if size and ui.draw_image then
        local k = math.min(w / size.w, h / size.h)
        local iw, ih = size.w * k, size.h * k
        ui.draw_image(path, x + (w - iw) / 2, y + (h - ih) / 2, iw, ih)
    else
        local t = tint_of(name)
        local bands = 12
        for i = 0, bands - 1 do
            local f = i / (bands - 1)
            rect(x, y + h * i / bands, w, h / bands + 1, { t[1] * (0.55 - 0.25 * f), t[2] * (0.55 - 0.25 * f), t[3] * (0.65 - 0.25 * f), 1 })
        end
        if hint then text_center(hint, x + w / 2, y, h, fs * 0.8, { 1, 1, 1, 0.55 }, false, S) end
    end
    outline(x, y, w, h, 0, C.edge)
end

-- A thin scrollbar for a list of `count` rows, `visible` shown, scrolled `scroll`
local function scrollbar(x, y, h, count, visible, scroll, S)
    if count <= visible then return end
    local th = math.max(14 * S, h * visible / count)
    local ty = y + (h - th) * (scroll / math.max(1, count - visible))
    box(x, y, 3 * S, h, S, { 1, 1, 1, 0.05 })
    box(x, ty, 3 * S, th, S, { 1, 1, 1, 0.28 })
end

-- ===========================================================================
-- STATE
-- ===========================================================================

local state = {
    mods = nil,
    selected = nil,       -- the selected mod's id
    scroll = 0,
    filter = "all",       -- "all", "on", "off" or "client"
    message = nil,        -- error from the last on/off click
}

local FILTERS = { { id = "all" }, { id = "on" }, { id = "off" }, { id = "client" } }

local STATUS = {
    loaded     = { "mods.status.loaded", C.good },
    error      = { "mods.status.error", C.bad },
    not_loaded = { "mods.status.not_loaded", C.off },
    disabled   = { "mods.status.off", C.off },
}

local function refresh_mods()
    state.mods = (engine and engine.list_mods and engine.list_mods()) or {}
end

local function shown_mods()
    local out = {}
    for _, m in ipairs(state.mods or {}) do
        local f = state.filter
        if f == "all" or (f == "on" and m.enabled) or (f == "off" and not m.enabled) or (f == "client" and m.client) then
            out[#out + 1] = m
        end
    end
    return out
end

local function selected_mod(list)
    for _, m in ipairs(list) do if m.id == state.selected then return m end end
    return list[1]
end

-- Switches a mod on/off for the selected game's worlds (mods/game_mods_<game>.txt). A world's
-- own choice (Singleplayer > Mods) wins; it applies when a world is opened, no restart.
local function toggle_mod(m)
    if not m or m.required then return end
    local ok, err = engine.set_mod_enabled(m.id, not m.enabled)
    state.message = (ok == false) and err or nil
    refresh_mods()
end

-- Problems with a mod's dependencies: the engine's own list when this game has loaded the mod (registry.mods.problems), otherwise
-- worked out here from mod.conf: a needed mod that is missing or switched off. (Names may carry a version, "base >= 1.0".)
local function dependency_problems(m, all)
    local from_engine = rawget(_G, "registry") and registry.mods and registry.mods.problems and registry.mods.problems(m.id)
    if from_engine and #from_engine > 0 then return from_engine end
    local out = {}
    local by_id = {}
    for _, o in ipairs(all or {}) do by_id[o.id] = o end
    for dep in tostring(m.depends or ""):gmatch("[^,]+") do
        local name = dep:match("^%s*([%w_%-]+)")
        if name and name ~= "" then
            local o = by_id[name]
            if not o then out[#out + 1] = lang.t_or("mods.problem_missing", "needs '%s', which is not installed", name):gsub("%%s", name)
            elseif not o.enabled and not o.required then
                out[#out + 1] = (lang.t_or("mods.problem_off", "needs '%s', which is switched off")):gsub("%%s", name)
            end
        end
    end
    return out
end

-- "What changed this?": what this mod added to the game and what it changed (from the registry, which is filled while a game loads)
local function change_lines(m)
    if not (rawget(_G, "registry") and registry.changes_by) then return nil end
    local c = registry.changes_by(m.id)
    local lines = {}
    local function add_group(title, list, fmt)
        if #list == 0 then return end
        lines[#lines + 1] = { title = title .. " (" .. #list .. ")" }
        for i = 1, math.min(#list, 40) do lines[#lines + 1] = { text = fmt(list[i]) } end
        if #list > 40 then lines[#lines + 1] = { text = "... and " .. (#list - 40) .. " more" } end
    end
    add_group(lang.t_or("mods.changes_added", "Added"), c.added, function(e) return e.kind .. "  " .. e.id end)
    add_group(lang.t_or("mods.changes_changed", "Changed"), c.changed, function(e)
        return e.kind .. "  " .. e.id .. (#e.fields > 0 and ("  (" .. table.concat(e.fields, ", ") .. ")") or "") end)
    add_group(lang.t_or("mods.changes_disabled", "Switched off"), c.disabled, function(e) return e.kind .. "  " .. e.id end)
    return lines
end

local function any_restart_needed()
    for _, m in ipairs(state.mods or {}) do if m.restart_needed then return true end end
    return false
end

-- ===========================================================================
-- LAYOUT
-- ===========================================================================

local function layout(W, H)
    local S = gui_scale(W, H)
    local fs = FONT.base_scale * S
    local L = { S = S, fs = fs }
    L.px, L.py = 14 * S, 12 * S
    L.pw, L.ph = W - 28 * S, H - 24 * S
    L.head = 40 * S
    L.foot = 34 * S
    L.bodyY = L.py + L.head
    L.bodyH = L.ph - L.head - L.foot
    L.listX, L.listY = L.px + 10 * S, L.bodyY + 4 * S
    L.listW = math.floor((L.pw - 20 * S) * 0.42)
    L.listH = L.bodyH - 8 * S
    L.rowH = 36 * S
    L.visible = math.max(1, math.floor(L.listH / L.rowH))
    L.infoX = L.listX + L.listW + 12 * S
    L.infoY = L.listY
    L.infoW = L.px + L.pw - 10 * S - L.infoX
    L.infoH = L.listH

    -- filter tabs, top right
    L.tabs = {}
    local tx = L.px + L.pw - 12 * S
    local th = 16 * S
    for i = #FILTERS, 1, -1 do
        local f = FILTERS[i]
        local label = T("mods.filter." .. f.id)
        local w = text_width(label, fs * 0.9) + 16 * S
        tx = tx - w
        L.tabs[i] = { x = tx, y = L.py + (L.head - th) / 2 + 1 * S, w = w, h = th, id = f.id, label = label }
        tx = tx - 4 * S
    end

    -- the footer: compact buttons, each as wide as its words (not three wide slabs)
    local bh, gap = 18 * S, 5 * S
    local by = L.py + L.ph - L.foot + (L.foot - bh) / 2
    local function opt(key, default) return lang.t_or(key, default) end
    local defs = {
        product_has("online_content") and
        { label = opt("mods.online", "Online content"), action = function() if mod_online_open then mod_online_open() end end } or nil,
        { label = opt("mods.install_file", "Install from file"), action = function() if mod_install_open_file then mod_install_open_file() end end },
        { label = opt("mods.convert_zip", "Convert zip"), action = function() if mod_convert_zip then mod_convert_zip() end end },
        { label = opt("mods.folder_short", "Mods folder"), action = function() engine.open_mods_folder() end },
        { label = opt("mods.client_short", "Client mods"), action = function() engine.open_mods_folder("client") end },
        { label = T("gui.done"), kind = "primary", action = function() engine.back_to_title() end },
    }
    local total = gap * (#defs - 1)
    for _, d in ipairs(defs) do d.w = math.max(52 * S, text_width(d.label, fs) + 14 * S); total = total + d.w end
    local bx = math.floor((W - total) / 2)
    L.buttons = {}
    for _, d in ipairs(defs) do
        L.buttons[#L.buttons + 1] = { x = bx, y = by, w = d.w, h = bh, label = d.label, kind = d.kind, action = d.action }
        bx = bx + d.w + gap
    end
    L.toggle = { x = L.infoX + 10 * S, y = L.infoY + L.infoH - 26 * S, w = 110 * S, h = 20 * S }
    L.changes = { x = L.toggle.x + L.toggle.w + 6 * S, y = L.toggle.y, w = 120 * S, h = 20 * S }
    return L
end

-- ===========================================================================
-- DRAWING
-- ===========================================================================

local function draw_list(L, list, selected, mx, my)
    local S, fs = L.S, L.fs
    box(L.listX, L.listY, L.listW, L.listH, S, C.panel_dark)
    if #list == 0 then
        local why = state.filter == "client" and T("mods.none_client")
                    or (state.filter == "all" and T("mods.none") or T("mods.nothing"))
        text_center(fit(why, L.listW - 16 * S, fs), L.listX + L.listW / 2, L.listY, L.listH, fs, C.detail, false, S)
        return
    end
    state.scroll = clamp(state.scroll, 0, math.max(0, #list - L.visible))
    for row = 1, L.visible do
        local m = list[row + state.scroll]
        if not m then break end
        local rx, ry = L.listX + 3 * S, L.listY + (row - 1) * L.rowH + 2 * S
        local rw, rh = L.listW - 9 * S, L.rowH - 4 * S
        if selected and m.id == selected.id then
            box(rx, ry, rw, rh, 2 * S, C.row_selected)
            rect(rx, ry + 3 * S, 2 * S, rh - 6 * S, C.accent)
        elseif inside(mx, my, rx, ry, rw, rh) then
            box(rx, ry, rw, rh, 2 * S, C.row_hover)
            if narrator and narrator.hover then narrator.hover("row:mods:" .. tostring(m.id), tostring(m.title or m.id) .. (m.enabled and ", " .. narrator.word("on") or ", " .. narrator.word("off"))) end
        end
        local isz = rh - 8 * S
        icon_tile(m.icon, m.title, rx + 7 * S, ry + 4 * S, isz, S, fs)
        local sw, sh = 22 * S, 12 * S
        local sx = rx + rw - sw - 6 * S
        switch(sx, ry + (rh - sh) / 2, sw, sh, m.enabled, m.required, S)
        local tx = rx + 7 * S + isz + 8 * S
        local tw = sx - tx - 8 * S
        local block = text_height(fs) + 2 * S + text_height(fs * 0.8)
        local ty = ry + (rh - block) / 2
        text(fit(m.title, tw, fs), tx, ty, fs, m.enabled and C.title or C.detail, true, S)
        local sub = m.client and T("mods.client_chip") or (m.author ~= "" and T("mods.by", m.author) or m.source)
        if m.version ~= "" then sub = sub .. "  v" .. m.version end
        if m.status == "error" then sub = T("mods.status.error") end
        text(fit(sub, tw, fs * 0.8), tx, ty + text_height(fs) + 2 * S, fs * 0.8, m.status == "error" and C.bad or C.detail, false, S)
    end
    scrollbar(L.listX + L.listW - 5 * S, L.listY + 3 * S, L.listH - 6 * S, #list, L.visible, state.scroll, S)
end

local function draw_info(L, m, mx, my)
    local S, fs = L.S, L.fs
    box(L.infoX, L.infoY, L.infoW, L.infoH, S, C.panel_dark)
    if not m then
        text_center(T("mods.pick"), L.infoX + L.infoW / 2, L.infoY, L.infoH, fs, C.faint, false, S)
        return
    end
    local x, w = L.infoX + 10 * S, L.infoW - 20 * S
    local y = L.infoY + 10 * S
    local small = fs * 0.85
    local line_h = text_height(small) + 4 * S

    -- the picture
    local ph = math.min(w * 0.42, L.infoH * 0.34)
    preview_panel(m.image ~= "" and m.image or nil, m.title, x, y, w, ph, S, fs, T("mods.no_preview"))
    y = y + ph + 8 * S

    -- title row: icon, name, version
    local isz = 26 * S
    icon_tile(m.icon, m.title, x, y, isz, S, fs)
    local tx = x + isz + 8 * S
    text(fit(lang.t_or("mod." .. m.id .. ".title", m.title), w - isz - 8 * S, fs * 1.15), tx, y - 1 * S, fs * 1.15, C.title, true, S)
    local sub = (m.author ~= "" and T("mods.by", m.author) or m.source) .. (m.version ~= "" and ("   v" .. m.version) or "")
    text(fit(sub, w - isz - 8 * S, small), tx, y + text_height(fs * 1.15) + 3 * S, small, C.detail, false, S)
    y = y + isz + 8 * S

    -- chips
    local px = x
    local st = STATUS[m.status] or { m.status, C.off }
    px = px + pill(STATUS[m.status] and T(st[1]) or st[1], px, y, 13 * S, small, st[2], S) + 4 * S
    if m.required then px = px + pill(T("mods.required"), px, y, 13 * S, small, C.info, S) + 4 * S
    elseif m.restart_needed then px = px + pill(T("mods.restart_chip"), px, y, 13 * S, small, C.warn, S) + 4 * S end
    if m.client then px = px + pill(T("mods.client_chip"), px, y, 13 * S, small, C.info, S) + 4 * S end
    y = y + 13 * S + 8 * S

    local bottom = L.toggle.y - 6 * S
    local function paragraph(str, color)
        if not str or str == "" then return end
        for _, line in ipairs(wrap(str, w, small)) do
            if y + line_h > bottom then return end
            text(line, x, y, small, color, false, S)
            y = y + line_h
        end
        y = y + 4 * S
    end
    local problems = dependency_problems(m, state.mods)
    if state.changes then
        -- the "What changed this?" page replaces the description
        local lines = change_lines(m)
        if not lines then
            paragraph(lang.t_or("mods.changes_none", "The registry is only filled while a game is loaded: open a world first."), C.detail)
        elseif #lines == 0 then
            paragraph(lang.t_or("mods.changes_empty", "This mod has added or changed nothing the registry knows about (it may only use older calls)."), C.detail)
        else
            for _, l in ipairs(lines) do
                if y + line_h > bottom then break end
                if l.title then y = y + 2 * S; text(l.title, x, y, small, C.accent, false, S)
                else text(fit(l.text, w, small * 0.92), x + 6 * S, y, small * 0.92, C.text, false, S) end
                y = y + line_h
            end
        end
    else
        paragraph(lang.t_or("mod." .. m.id .. ".description", m.description ~= "" and m.description or T("mods.no_description")), C.text)
        for _, p in ipairs(problems) do paragraph("! " .. p, C.warn) end
    end
    if m.status == "error" then paragraph(T("mods.error", m.error or ""), C.bad) end
    if m.client then paragraph(T("mods.client_note"), C.detail) end

    -- details
    local value_x = x + text_width(T("mods.depends"), small) + 12 * S
    local function row(label, value)
        if not value or value == "" or y + line_h > bottom then return end
        text(label, x, y, small, C.faint, false, S)
        text(fit(value, x + w - value_x, small), value_x, y, small, C.detail, false, S)
        y = y + line_h
    end
    y = y + 2 * S
    rect(x, y, w, 1, C.divider); y = y + 5 * S
    if not m.required and not m.client then
        row(T("mods.in_worlds"), m.enabled and T("mods.in_worlds_on") or T("mods.in_worlds_off"))
    end
    row(T("mods.source"), m.source)
    row(T("mods.files"), T(m.lua_files == 1 and "mods.file_one" or "mods.file_many", m.lua_files))
    row(T("mods.depends"), m.depends)
    paragraph(m.path, C.faint)

    -- a nudge for developers whose mod has no pictures yet
    local missing = {}
    if not m.icon or m.icon == "" then missing[#missing + 1] = "icon.png" end
    if not m.image or m.image == "" then missing[#missing + 1] = "preview.png" end
    if #missing > 0 and not m.required and (m.source ~= "Core") then
        local hint = lang.t_or("mods.hint_short", "No %s yet", table.concat(missing, T("mods.and")))
        local hx = L.changes.x + L.changes.w + 12 * S          -- right of both buttons
        local lines = wrap(hint, x + w - hx, small * 0.9)
        if #lines > 3 then lines = { lines[1], lines[2], lines[3] } end
        local hy = L.toggle.y + (L.toggle.h - #lines * text_height(small * 0.9) - (#lines - 1) * 2 * S) / 2
        for i, ln in ipairs(lines) do
            text(ln, hx, hy + (i - 1) * (text_height(small * 0.9) + 2 * S), small * 0.9, C.faint, false, S)
        end
    end

    local ch = L.changes
    button({ x = ch.x, y = ch.y, w = ch.w, h = ch.h,
             label = state.changes and lang.t_or("mods.changes_back", "Back") or lang.t_or("mods.changes_button", "What changed?"), enabled = true },
           mx, my, S, fs)
    local t = L.toggle
    button({ x = t.x, y = t.y, w = t.w, h = t.h, kind = (not m.enabled and not m.required) and "primary" or nil,
             label = m.required and T("mods.required") or (m.enabled and T("mods.turn_off") or T("mods.turn_on")), enabled = not m.required },
           mx, my, S, fs)
end

-- ===========================================================================
-- ENTRY POINTS (called from C++)
-- ===========================================================================

function on_mods_opened()
    state.scroll = 0
    state.message = nil
    sizes = {}
    refresh_mods()
end

-- mods_menu_select(id [, show_changes]): select a mod on this screen (and open its "What changed?" page); for a mod's own
-- "see what I changed" button, and for tests
function mods_menu_select(id, show_changes)
    state.selected = id
    state.changes = show_changes and true or false
    if state.filter ~= "all" then state.filter = "all" end
end

function render_mods(W, H)
    if not ui or not ui.draw_rect then return end
    if not state.mods then refresh_mods() end
    local L = layout(W, H)
    local S, fs = L.S, L.fs
    local mx, my = ui.get_mouse()

    rect(0, 0, W, H, C.dim)
    box(L.px, L.py, L.pw, L.ph, 3 * S, C.panel)
    outline(L.px, L.py, L.pw, L.ph, 3 * S, C.edge)

    -- header
    local gi = engine.get_game_info and engine.get_game_info()
    text(T("mods.title"), L.px + 14 * S, L.py + 7 * S, fs * 1.25, C.title, true, S)
    local note
    if state.message then note = state.message
    elseif any_restart_needed() then note = T("mods.restart")
    else
        local on = 0
        for _, m in ipairs(state.mods) do if m.enabled then on = on + 1 end end
        note = ((gi and gi.title and gi.title ~= "") and (gi.title .. "  -  ") or "") .. T("mods.count", on, #state.mods)
    end
    text(fit(note, L.tabs[1].x - L.px - 24 * S, fs * 0.85), L.px + 14 * S, L.py + 7 * S + text_height(fs * 1.25) + 3 * S, fs * 0.85,
         (state.message and C.bad) or (any_restart_needed() and C.warn) or C.detail, false, S)
    for _, t in ipairs(L.tabs) do
        local on = state.filter == t.id
        local hov = inside(mx, my, t.x, t.y, t.w, t.h)
        box(t.x, t.y, t.w, t.h, 2 * S, on and C.accent or { 1, 1, 1, hov and 0.12 or 0.06 })
        text_center(t.label, t.x + t.w / 2, t.y, t.h, fs * 0.9, on and C.accent_text or C.text, false, S)
    end
    rect(L.px + 8 * S, L.bodyY, L.pw - 16 * S, 1, C.divider)

    local list = shown_mods()
    local sel = selected_mod(list)
    draw_list(L, list, sel, mx, my)
    draw_info(L, sel, mx, my)

    rect(L.px + 8 * S, L.py + L.ph - L.foot, L.pw - 16 * S, 1, C.divider)
    for _, b in ipairs(L.buttons) do button(b, mx, my, S, fs) end
end

function handle_mods_click(mx, my, W, H)
    local L = layout(W, H)
    for _, b in ipairs(L.buttons) do
        if inside(mx, my, b.x, b.y, b.w, b.h) then b.action() return true end
    end
    for _, t in ipairs(L.tabs) do
        if inside(mx, my, t.x, t.y, t.w, t.h) then state.filter = t.id; state.scroll = 0; return true end
    end
    local list = shown_mods()
    local sel = selected_mod(list)
    local t = L.toggle
    if sel and inside(mx, my, t.x, t.y, t.w, t.h) then toggle_mod(sel) return true end
    local ch = L.changes
    if sel and inside(mx, my, ch.x, ch.y, ch.w, ch.h) then state.changes = not state.changes return true end

    if inside(mx, my, L.listX, L.listY, L.listW, L.listH) then
        local row = math.floor((my - L.listY) / L.rowH) + 1
        local m = list[row + state.scroll]
        if m then
            if state.selected ~= m.id then state.changes = false end
            state.selected = m.id
            local S = L.S
            local rx = L.listX + 3 * S
            local rw = L.listW - 9 * S
            local sw = 22 * S
            -- the switch on the row
            if mx >= rx + rw - sw - 12 * S then toggle_mod(m) end
        end
    end
    return true
end

function handle_mods_scroll(dy)
    if dy > 0 then state.scroll = state.scroll - 1
    elseif dy < 0 then state.scroll = state.scroll + 1 end
    if state.scroll < 0 then state.scroll = 0 end   -- upper bound clamped while rendering
end

function handle_mods_key(key, action, mods)
    if action ~= ui.actions.PRESS and action ~= ui.actions.REPEAT then return false end
    local list = shown_mods()
    if #list == 0 then return false end
    local idx = 1
    for i, m in ipairs(list) do if m.id == state.selected then idx = i end end
    if key == ui.keys.UP then idx = clamp(idx - 1, 1, #list)
    elseif key == ui.keys.DOWN then idx = clamp(idx + 1, 1, #list)
    elseif key == ui.keys.ENTER or key == ui.keys.KP_ENTER then toggle_mod(list[idx]) return true
    else return false end   -- Escape falls through to C++ (back to the title screen)
    state.selected = list[idx].id
    if idx <= state.scroll then state.scroll = idx - 1 end
    return true
end
