-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)

-- language_menu.lua - "Language" screen from the title screen
-- ---------------------------------------------------------------------------
-- Pick the language of the menus and the block names. Applies at once and is remembered.
-- Languages come from lang/<code>.json files (the engine's, and each game's or mod's: see lang.lua).
--
-- C++ calls:
--   render_language(W, H)
--   handle_language_click(mx, my, W, H)
--   handle_language_scroll(dy)
--   handle_language_key(key, action, mods)   -> true = handled
--   on_language_opened()
-- ---------------------------------------------------------------------------

print("[UI] language_menu.lua loaded")

local function T(key, ...) return lang.t(key, ...) end
local function TO(key, default, ...) return lang.t_or(key, default, ...) end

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


local function scrollbar(x, y, h, count, visible, scroll, S)
    if count <= visible then return end
    local th = math.max(14 * S, h * visible / count)
    local ty = y + (h - th) * (scroll / math.max(1, count - visible))
    box(x, y, 3 * S, h, S, { 1, 1, 1, 0.05 })
    box(x, ty, 3 * S, th, S, { 1, 1, 1, 0.28 })
end

local state = { langs = nil, selected = nil, scroll = 0, message = nil }

local function refresh_langs()
    state.langs = lang.list()
    if state.selected == nil then state.selected = lang.get() end
end

local function selected_lang()
    for _, l in ipairs(state.langs or {}) do if l.code == state.selected then return l end end
    return state.langs and state.langs[1]
end

local function use_lang(l)
    if not l or l.code == lang.get() then return end
    local ok, err = lang.set(l.code)
    state.message = (ok == false) and err or nil
    refresh_langs()
end

local function layout(W, H)
    local S = gui_scale(W, H)
    local fs = FONT.base_scale * S
    local L = { S = S, fs = fs }
    L.px, L.py = 14 * S, 12 * S
    L.pw, L.ph = W - 28 * S, H - 24 * S
    L.head, L.foot = 40 * S, 34 * S
    L.bodyY = L.py + L.head
    L.bodyH = L.ph - L.head - L.foot
    L.listX, L.listY = L.px + 10 * S, L.bodyY + 4 * S
    L.listW = math.floor((L.pw - 20 * S) * 0.40)
    L.listH = L.bodyH - 8 * S
    L.rowH = 30 * S
    L.visible = math.max(1, math.floor(L.listH / L.rowH))
    L.infoX = L.listX + L.listW + 12 * S
    L.infoY = L.listY
    L.infoW = L.px + L.pw - 10 * S - L.infoX
    L.infoH = L.listH
    local bw, bh = 124 * S, 20 * S
    L.done = { x = math.floor((W - bw) / 2), y = L.py + L.ph - L.foot + (L.foot - bh) / 2, w = bw, h = bh,
               label = T("gui.done"), kind = "primary" }
    L.use = { x = L.infoX + 10 * S, y = L.infoY + L.infoH - 26 * S, w = 120 * S, h = 20 * S }
    return L
end

local function draw_list(L, mx, my)
    local S, fs = L.S, L.fs
    local list = state.langs
    box(L.listX, L.listY, L.listW, L.listH, S, C.panel_dark)
    state.scroll = clamp(state.scroll, 0, math.max(0, #list - L.visible))
    for row = 1, L.visible do
        local l = list[row + state.scroll]
        if not l then break end
        local rx, ry = L.listX + 3 * S, L.listY + (row - 1) * L.rowH + 2 * S
        local rw, rh = L.listW - 9 * S, L.rowH - 4 * S
        local cur = l.code == lang.get()
        if l.code == state.selected then
            box(rx, ry, rw, rh, 2 * S, C.row_selected)
            rect(rx, ry + 3 * S, 2 * S, rh - 6 * S, C.accent)
        elseif inside(mx, my, rx, ry, rw, rh) then
            box(rx, ry, rw, rh, 2 * S, C.row_hover)
            if narrator and narrator.hover then narrator.hover("row:lang:" .. tostring(l.code), l.name .. (l.code == lang.get() and (", " .. narrator.word("selected")) or "")) end
        end
        local tw = rw - 16 * S
        if cur then tw = tw - pill(TO("language.in_use", "In use"), 0, -1000, 1, fs * 0.8, C.good, S) - 4 * S end
        text_mid(fit(l.name, tw, fs), rx + 9 * S, ry, rh, fs, C.title, true, S)
        if cur then
            local t = TO("language.in_use", "In use")
            local pw = text_width(t, fs * 0.8) + 10 * S
            pill(t, rx + rw - pw - 6 * S, ry + (rh - 13 * S) / 2, 13 * S, fs * 0.8, C.good, S)
        end
    end
    scrollbar(L.listX + L.listW - 5 * S, L.listY + 3 * S, L.listH - 6 * S, #list, L.visible, state.scroll, S)
end

local function draw_info(L, l, mx, my)
    local S, fs = L.S, L.fs
    box(L.infoX, L.infoY, L.infoW, L.infoH, S, C.panel_dark)
    if not l then return end
    local x, y, w = L.infoX + 12 * S, L.infoY + 12 * S, L.infoW - 24 * S
    text(fit(l.name, w, fs * 1.4), x, y, fs * 1.4, C.title, true, S)
    y = y + text_height(fs * 1.4) + 4 * S
    text(l.code, x, y, fs * 0.85, C.detail, false, S)
    y = y + text_height(fs * 0.85) + 10 * S
    local cv = lang.coverage(l.code)
    if cv then
        local bar = math.min(w, 160 * S)
        box(x, y, bar, 6 * S, 2 * S, { 1, 1, 1, 0.10 })
        box(x, y, math.max(2 * S, bar * cv / 100), 6 * S, 2 * S, cv >= 90 and C.good or C.warn)
        y = y + 10 * S
        text(string.format(T("language.coverage"), cv), x, y, fs * 0.85, C.detail, false, S)
        y = y + text_height(fs * 0.85) + 12 * S
    end
    -- a sample in that language (taken from its own texts)
    local sample = lang.sample and lang.sample(l.code) or nil
    if sample then
        for _, line in ipairs(wrap(sample, w, fs)) do
            text(line, x, y, fs, C.text, false, S)
            y = y + text_height(fs) + 2 * S
        end
    end
    local u = L.use
    local cur = l.code == lang.get()
    button({ x = u.x, y = u.y, w = u.w, h = u.h, kind = "primary", enabled = not cur,
             label = cur and TO("language.in_use", "In use") or TO("language.use", "Use") }, mx, my, S, fs)
end

function on_language_opened()
    state.scroll, state.message, state.selected = 0, nil, nil
    refresh_langs()
end

function render_language(W, H)
    if not ui or not ui.draw_rect then return end
    if not state.langs then refresh_langs() end
    local L = layout(W, H)
    local S, fs = L.S, L.fs
    local mx, my = ui.get_mouse()
    state.visible = L.visible
    rect(0, 0, W, H, C.dim)
    box(L.px, L.py, L.pw, L.ph, 3 * S, C.panel)
    outline(L.px, L.py, L.pw, L.ph, 3 * S, C.edge)
    text(T("menu.language"), L.px + 14 * S, L.py + 7 * S, fs * 1.25, C.title, true, S)
    local note = state.message or lang.gettext("The language of the menus and the block names. Saved automatically.")
    text(fit(note, L.pw - 28 * S, fs * 0.85), L.px + 14 * S, L.py + 7 * S + text_height(fs * 1.25) + 3 * S,
         fs * 0.85, state.message and C.bad or C.detail, false, S)
    rect(L.px + 8 * S, L.bodyY, L.pw - 16 * S, 1, C.divider)
    draw_list(L, mx, my)
    draw_info(L, selected_lang(), mx, my)
    rect(L.px + 8 * S, L.py + L.ph - L.foot, L.pw - 16 * S, 1, C.divider)
    button(L.done, mx, my, S, fs)
end

function handle_language_click(mx, my, W, H)
    local L = layout(W, H)
    local d = L.done
    if inside(mx, my, d.x, d.y, d.w, d.h) then engine.back_to_title() return true end
    local u = L.use
    if inside(mx, my, u.x, u.y, u.w, u.h) then use_lang(selected_lang()) return true end
    if inside(mx, my, L.listX, L.listY, L.listW, L.listH) then
        local l = state.langs[math.floor((my - L.listY) / L.rowH) + 1 + state.scroll]
        if l then
            if state.selected == l.code then use_lang(l) else state.selected = l.code end   -- (second click: use it)
        end
    end
    return true
end

function handle_language_scroll(dy)
    if dy > 0 then state.scroll = state.scroll - 1 elseif dy < 0 then state.scroll = state.scroll + 1 end
    if state.scroll < 0 then state.scroll = 0 end
end

function handle_language_key(key, action, mods)
    if action ~= ui.actions.PRESS and action ~= ui.actions.REPEAT then return false end
    local list = state.langs or {}
    if #list == 0 then return false end
    local idx = 1
    for i, l in ipairs(list) do if l.code == state.selected then idx = i end end
    if key == ui.keys.UP then idx = clamp(idx - 1, 1, #list)
    elseif key == ui.keys.DOWN then idx = clamp(idx + 1, 1, #list)
    elseif key == ui.keys.ENTER or key == ui.keys.KP_ENTER then use_lang(list[idx]) return true
    else return false end
    state.selected = list[idx].code
    if idx <= state.scroll then state.scroll = idx - 1 end
    if idx > state.scroll + (state.visible or 8) then state.scroll = idx - (state.visible or 8) end
    return true
end
