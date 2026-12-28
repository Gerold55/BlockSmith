-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- texture_packs.lua - "Textures" screen from the title screen
-- ---------------------------------------------------------------------------
-- Pick a texture pack. Switching applies immediately - no restart needed.
-- Everything here is editable.
--
-- Making a pack:
--   texturepacks/<Pack Name>/             one folder per pack
--   texturepacks/<Pack Name>/pack.conf    optional: title, author, version, description, icon, image
--   Put images in the folder (or a "textures" subfolder) using the SAME file names
--   as the game's textures, e.g. stone.png, grass_top.png, hotbar_bg.png.
--   Any size works: block textures are scaled to 16x16 automatically.
--
-- For pack makers - how to give your pack a face on this screen (all optional):
--   icon.png (or pack.png)    a small square logo (64x64 or 128x128), shown in the list
--   preview.png               a screenshot of the pack in the game (16:9 or so), shown large
--   pack.conf                 icon = art/logo.png      (another name or folder, inside the pack)
--                             image = art/shot.png
-- Without them a pack gets a coloured tile with its first letter, and a plain panel.
--
-- Engine functions used:
--   engine.list_texture_packs()   -> { { id, title, author, version, description, path, image,
--                                        icon, images, replaces, total, active }, ... }
--                                    (first entry is the default textures, id = "")
--   engine.set_texture_pack(id)   -> true, or false + reason
--   engine.open_texture_packs_folder()
--   engine.back_to_title()
--
-- C++ calls:
--   render_texture_packs(W, H)
--   handle_texture_packs_click(mx, my, W, H)
--   handle_texture_packs_scroll(dy)
--   handle_texture_packs_key(key, action, mods)   -> true = handled
--   on_texture_packs_opened()
-- ---------------------------------------------------------------------------

print("[UI] texture_packs.lua loaded")

-- translations: the engine's own texts are in mods/base/lang/*.json (see lang.lua)
local function T(key, ...) return lang.t(key, ...) end
-- a pack's name and description as the player's language has them (the built-in pack is the engine's)
local function ptitle(p) if p.id == "" then return T("textures.default") end return lang.t_or("pack." .. p.id .. ".title", p.title) end
local function pdesc(p) if p.id == "" then return T("textures.default_desc") end return lang.t_or("pack." .. p.id .. ".description", p.description ~= "" and p.description or T("mods.no_description")) end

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
    packs = nil,
    selected = nil,     -- the selected pack's id ("" = the default textures)
    scroll = 0,
    message = nil,      -- error from the last switch
}

local function refresh_packs()
    state.packs = (engine and engine.list_texture_packs and engine.list_texture_packs()) or {}
    if state.selected == nil then
        for _, p in ipairs(state.packs) do if p.active then state.selected = p.id end end
        if state.selected == nil and state.packs[1] then state.selected = state.packs[1].id end
    end
end

local function selected_pack()
    for _, p in ipairs(state.packs or {}) do if p.id == state.selected then return p end end
    return state.packs and state.packs[1]
end

local function use_pack(p)
    if not p or p.active then return end
    local ok, err = engine.set_texture_pack(p.id)
    state.message = (ok == false) and err or nil
    refresh_packs()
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
    L.listW = math.floor((L.pw - 20 * S) * 0.40)
    L.listH = L.bodyH - 8 * S
    L.rowH = 36 * S
    L.visible = math.max(1, math.floor(L.listH / L.rowH))
    L.infoX = L.listX + L.listW + 12 * S
    L.infoY = L.listY
    L.infoW = L.px + L.pw - 10 * S - L.infoX
    L.infoH = L.listH

    -- footer buttons, each as wide as its words. "Install from file" opens the file window for a .bsmod or a .zip (a Minecraft-style
    -- resource pack zip is converted on the way); the list refreshes when you come back
    local bh, gap = 20 * S, 6 * S
    local by = L.py + L.ph - L.foot + (L.foot - bh) / 2
    local function opt(key, default) return lang.t_or(key, default) end
    local defs = {
        product_has("online_content") and
        { label = opt("mods.online", "Online content"), action = function() state.packs = nil; if mod_online_open then mod_online_open("texturepack") end end } or nil,
        { label = opt("mods.install_file", "Install from file"), action = function() state.packs = nil; if mod_install_open_file then mod_install_open_file() end end },
        { label = T("textures.open_folder"), action = function() engine.open_texture_packs_folder() end },
        { label = T("gui.done"), kind = "primary", action = function() engine.back_to_title() end },
    }
    local total = gap * (#defs - 1)
    for _, d in ipairs(defs) do d.w = math.max(60 * S, text_width(d.label, fs) + 16 * S); total = total + d.w end
    local bx = math.floor((W - total) / 2)
    L.buttons = {}
    for _, d in ipairs(defs) do
        L.buttons[#L.buttons + 1] = { x = bx, y = by, w = d.w, h = bh, label = d.label, kind = d.kind, action = d.action }
        bx = bx + d.w + gap
    end
    L.use = { x = L.infoX + 10 * S, y = L.infoY + L.infoH - 26 * S, w = 120 * S, h = 20 * S }
    return L
end

-- ===========================================================================
-- DRAWING
-- ===========================================================================

local function draw_list(L, sel, mx, my)
    local S, fs = L.S, L.fs
    local packs = state.packs
    box(L.listX, L.listY, L.listW, L.listH, S, C.panel_dark)
    state.scroll = clamp(state.scroll, 0, math.max(0, #packs - L.visible))
    for row = 1, L.visible do
        local p = packs[row + state.scroll]
        if not p then break end
        local rx, ry = L.listX + 3 * S, L.listY + (row - 1) * L.rowH + 2 * S
        local rw, rh = L.listW - 9 * S, L.rowH - 4 * S
        if sel and p.id == sel.id then
            box(rx, ry, rw, rh, 2 * S, C.row_selected)
            rect(rx, ry + 3 * S, 2 * S, rh - 6 * S, C.accent)
        elseif inside(mx, my, rx, ry, rw, rh) then
            box(rx, ry, rw, rh, 2 * S, C.row_hover)
            if narrator and narrator.hover then narrator.hover("row:packs:" .. tostring(p.id), tostring(p.title) .. (p.active and (", " .. narrator.word("selected")) or "")) end
        end
        local isz = rh - 8 * S
        icon_tile((p.icon and p.icon ~= "") and p.icon or p.image, p.title, rx + 7 * S, ry + 4 * S, isz, S, fs)
        local tx = rx + 7 * S + isz + 8 * S
        local tw = rw - (tx - rx) - 6 * S
        if p.active then tw = tw - pill(T("textures.in_use"), 0, -1000, 1, fs * 0.8, C.good, S) - 4 * S end
        local block = text_height(fs) + 2 * S + text_height(fs * 0.8)
        local ty = ry + (rh - block) / 2
        text(fit(ptitle(p), tw, fs), tx, ty, fs, C.title, true, S)
        local sub = (p.id == "") and T("textures.built_in") or (p.author ~= "" and T("mods.by", p.author) or T("textures.n_textures", p.replaces))
        text(fit(sub, tw, fs * 0.8), tx, ty + text_height(fs) + 2 * S, fs * 0.8, C.detail, false, S)
        if p.active then
            local pw = text_width(T("textures.in_use"), fs * 0.8) + 10 * S
            pill(T("textures.in_use"), rx + rw - pw - 6 * S, ry + (rh - 13 * S) / 2, 13 * S, fs * 0.8, C.good, S)
        end
    end
    scrollbar(L.listX + L.listW - 5 * S, L.listY + 3 * S, L.listH - 6 * S, #packs, L.visible, state.scroll, S)
end

local function draw_info(L, p, mx, my)
    local S, fs = L.S, L.fs
    box(L.infoX, L.infoY, L.infoW, L.infoH, S, C.panel_dark)
    if not p then return end
    local x, w = L.infoX + 10 * S, L.infoW - 20 * S
    local y = L.infoY + 10 * S
    local small = fs * 0.85
    local line_h = text_height(small) + 4 * S

    local ph = math.min(w * 0.42, L.infoH * 0.34)
    local has_icon = p.icon and p.icon ~= ""
    preview_panel(p.image ~= "" and p.image or nil, p.title, x, y, w, ph, S, fs, T("mods.no_preview"))
    y = y + ph + 8 * S

    local isz = 26 * S
    icon_tile(has_icon and p.icon or p.image, p.title, x, y, isz, S, fs)
    local tx = x + isz + 8 * S
    text(fit(ptitle(p), w - isz - 8 * S, fs * 1.15), tx, y - 1 * S, fs * 1.15, C.title, true, S)
    local sub = (p.id == "") and T("textures.built_in") or ((p.author ~= "" and T("mods.by", p.author) or T("textures.a_pack"))
                .. ((p.version and p.version ~= "") and ("   v" .. p.version) or ""))
    text(fit(sub, w - isz - 8 * S, small), tx, y + text_height(fs * 1.15) + 3 * S, small, C.detail, false, S)
    y = y + isz + 8 * S

    local px = x
    if p.active then px = px + pill(T("textures.in_use"), px, y, 13 * S, small, C.good, S) + 4 * S end
    if p.id ~= "" and p.replaces == 0 then px = px + pill(T("textures.changes_nothing"), px, y, 13 * S, small, C.warn, S) + 4 * S end
    y = y + 13 * S + 8 * S

    local bottom = L.use.y - 6 * S
    local function paragraph(str, color)
        if not str or str == "" then return end
        for _, line in ipairs(wrap(str, w, small)) do
            if y + line_h > bottom then return end
            text(line, x, y, small, color, false, S)
            y = y + line_h
        end
        y = y + 4 * S
    end
    paragraph(pdesc(p), C.text)

    -- how much of the game it re-paints
    if p.id ~= "" and p.total and p.total > 0 and y + line_h * 2 <= bottom then
        local frac = clamp(p.replaces / p.total, 0, 1)
        text(T("textures.replaces", p.replaces, p.total), x, y, small, C.faint, false, S)
        y = y + line_h
        box(x, y, w, 5 * S, S, { 1, 1, 1, 0.08 })
        if frac > 0 then box(x, y, math.max(4 * S, w * frac), 5 * S, S, p.replaces == 0 and C.warn or C.accent) end
        y = y + 5 * S + 6 * S
        if y + line_h <= bottom then
            text(T(p.images == 1 and "textures.images_one" or "textures.images_many", p.images), x, y, small, C.faint, false, S)
            y = y + line_h
        end
    end
    if p.id ~= "" and p.replaces == 0 then
        paragraph(T("textures.no_match"), C.warn)
    end
    if p.path ~= "" then paragraph(p.path, C.faint) end

    -- a nudge for pack makers
    if p.id ~= "" and (not has_icon or not p.image or p.image == "") then
        local missing = {}
        if not has_icon then missing[#missing + 1] = T("textures.hint_icon") end
        if not p.image or p.image == "" then missing[#missing + 1] = T("textures.hint_preview") end
        local hint = T("textures.hint", table.concat(missing, T("mods.and")))
        local lines = wrap(hint, w - 134 * S, small * 0.9)
        local hy = L.use.y + (L.use.h - #lines * text_height(small * 0.9) - (#lines - 1) * 2 * S) / 2
        for i, ln in ipairs(lines) do
            text(ln, x + 128 * S, hy + (i - 1) * (text_height(small * 0.9) + 2 * S), small * 0.9, C.faint, false, S)
        end
    end

    local u = L.use
    button({ x = u.x, y = u.y, w = u.w, h = u.h, kind = (not p.active) and "primary" or nil,
             label = p.active and T("textures.in_use_button") or T("textures.use"), enabled = not p.active }, mx, my, S, fs)
end

-- ===========================================================================
-- ENTRY POINTS (called from C++)
-- ===========================================================================

function on_texture_packs_opened()
    state.scroll = 0
    state.message = nil
    state.selected = nil
    sizes = {}
    refresh_packs()
end

function render_texture_packs(W, H)
    if not ui or not ui.draw_rect then return end
    if not state.packs then refresh_packs() end
    local L = layout(W, H)
    local S, fs = L.S, L.fs
    local mx, my = ui.get_mouse()

    rect(0, 0, W, H, C.dim)
    box(L.px, L.py, L.pw, L.ph, 3 * S, C.panel)
    outline(L.px, L.py, L.pw, L.ph, 3 * S, C.edge)

    text(T("textures.title"), L.px + 14 * S, L.py + 7 * S, fs * 1.25, C.title, true, S)
    local note = state.message or T("textures.note")
    text(fit(note, L.pw - 28 * S, fs * 0.85), L.px + 14 * S, L.py + 7 * S + text_height(fs * 1.25) + 3 * S, fs * 0.85,
         state.message and C.bad or C.detail, false, S)
    rect(L.px + 8 * S, L.bodyY, L.pw - 16 * S, 1, C.divider)

    local sel = selected_pack()
    draw_list(L, sel, mx, my)
    draw_info(L, sel, mx, my)

    rect(L.px + 8 * S, L.py + L.ph - L.foot, L.pw - 16 * S, 1, C.divider)
    for _, b in ipairs(L.buttons) do button(b, mx, my, S, fs) end
end

function handle_texture_packs_click(mx, my, W, H)
    local L = layout(W, H)
    for _, b in ipairs(L.buttons) do
        if inside(mx, my, b.x, b.y, b.w, b.h) then b.action() return true end
    end
    local u = L.use
    if inside(mx, my, u.x, u.y, u.w, u.h) then use_pack(selected_pack()) return true end
    if inside(mx, my, L.listX, L.listY, L.listW, L.listH) then
        local row = math.floor((my - L.listY) / L.rowH) + 1
        local p = state.packs[row + state.scroll]
        if p then state.selected = p.id end
    end
    return true
end

function handle_texture_packs_scroll(dy)
    if dy > 0 then state.scroll = state.scroll - 1
    elseif dy < 0 then state.scroll = state.scroll + 1 end
    if state.scroll < 0 then state.scroll = 0 end
end

function handle_texture_packs_key(key, action, mods)
    if action ~= ui.actions.PRESS and action ~= ui.actions.REPEAT then return false end
    local packs = state.packs or {}
    if #packs == 0 then return false end
    local idx = 1
    for i, p in ipairs(packs) do if p.id == state.selected then idx = i end end
    if key == ui.keys.UP then idx = clamp(idx - 1, 1, #packs)
    elseif key == ui.keys.DOWN then idx = clamp(idx + 1, 1, #packs)
    elseif key == ui.keys.ENTER or key == ui.keys.KP_ENTER then use_pack(packs[idx]) return true
    else return false end
    state.selected = packs[idx].id
    if idx <= state.scroll then state.scroll = idx - 1 end
    return true
end
