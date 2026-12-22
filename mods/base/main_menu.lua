-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- main_menu.lua — the title screen
-- ---------------------------------------------------------------------------
-- The engine does the heavy parts: it finds the games, loads their pictures, draws the rotating panorama behind
-- the menu and carries out what the buttons do. This file decides what the menu LOOKS like and where things go:
-- the top bar with the game selector, the logo and its splash text, the stack of buttons, the Language / Textures /
-- Mods buttons, the footer, the "new version" line. Change it, or replace it, to give your game its own menu.
--
-- What you can do without touching the drawing:
--
--   main_menu.buttons    the centre stack: { { id = "singleplayer", label_key = "menu.singleplayer", label = "Singleplayer",
--                                              action = "play" }, ... }   (action: a menu action below, or a function)
--   main_menu.top_right  the small buttons in the bar: same shape (language, texturepacks, mods)
--   main_menu.add_button{ id = "wiki", label = "Wiki", action = function() ... end [, before = "settings"] }
--   main_menu.remove_button("credits")
--   main_menu.copyright  the text at the bottom right
--   main_menu.theme      colours
--
-- To change the layout or the drawing, replace the functions of the same names (each gets what it needs):
--
--   main_menu.layout(W, H, games, selected)    -> a table of rectangles   (see below)
--   main_menu.draw_scene(W, H, game)           the background when the game has no panorama (sky and hills)
--   main_menu.draw_bar / draw_logo / draw_buttons / draw_footer(W, H, L, game, mx, my)
--
-- ...or define your own  function render_main_menu(W, H)  and  function handle_main_menu_click(mx, my, W, H)  and nothing
-- of this file is used. The engine has already drawn the panorama (if the game has one) when render_main_menu runs.
--
-- Menu actions (engine.menu_action(id)): "play" (the world list), "multiplayer", "settings", "mods", "language",
-- "texturepacks", "update" (open the download page of a new version), "quit".
-- Data: menu.get_menu_games() -> { { folder, title, author, description, header, icon, splashes, has_panorama }, ... },
-- menu.get_active_game(), menu.select_game(index), engine.get_update_info().
-- ---------------------------------------------------------------------------

main_menu = main_menu or {}
local M = main_menu

local function tr(key, default)
    if lang and lang.t_or then return lang.t_or(key, default) end
    return default
end

M.buttons = M.buttons or {
    { id = "singleplayer", label_key = "menu.singleplayer", label = "Singleplayer", action = "play" },
    { id = "multiplayer",  label_key = "menu.multiplayer",  label = "Multiplayer",  action = "multiplayer" },
    { id = "settings",     label_key = "menu.settings",     label = "Settings",     action = "settings" },
    { id = "credits",      label_key = "menu.credits",      label = "Credits",      action = "credits" },
    { id = "quit",         label_key = "menu.quit",         label = "Exit Game",    action = "quit" },
}
M.top_right = M.top_right or {
    { id = "language",     label_key = "menu.language", label = "Language", action = "language",     icon = "language" },
    { id = "texturepacks", label_key = "menu.textures", label = "Textures", action = "texturepacks", icon = "textures" },
    { id = "mods",         label_key = "menu.mods",     label = "Mods",     action = "mods",         icon = "mods" },
}
M.copyright = M.copyright or "(c) 2010-2026 Developer Studio"
M.theme = M.theme or {
    grey   = { 0.88, 0.88, 0.88, 1 },
    gold   = { 1.00, 0.78, 0.28, 1 },
    splash = { 1.00, 1.00, 0.25, 1 },
    title  = { 1.00, 0.84, 0.20, 1 },     -- the game's name, when it has no logo picture
}

function M.add_button(def)
    if type(def) ~= "table" or not def.id then return end
    local list = M.buttons
    for i, b in ipairs(list) do if b.id == def.id then table.remove(list, i); break end end
    local at = #list + 1
    if def.before then for i, b in ipairs(list) do if b.id == def.before then at = i; break end end end
    table.insert(list, at, def)
end
function M.remove_button(id)
    for _, list in ipairs({ M.buttons, M.top_right }) do
        for i, b in ipairs(list) do if b.id == id then table.remove(list, i); return end end
    end
end

-- ===========================================================================
-- HELPERS
-- ===========================================================================

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function round(v) return math.floor(v + 0.5) end
local function inside(mx, my, r) return r and r.w > 0 and mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h end

local function rect(x, y, w, h, c, a)
    if w > 0 and h > 0 then ui.draw_rect(x, y, w, h, c[1], c[2], c[3], a or c[4] or 1) end
end
local function gradient(x, y, w, h, top, bottom, horizontal)
    if w > 0 and h > 0 then ui.draw_gradient(x, y, w, h, top, bottom, horizontal and "horizontal" or nil) end
end

-- text sized by the height of its capital letters (in pixels), `y` = the baseline; with a dark copy under it
local cap1
local function scale_for(cap_px)
    cap1 = cap1 or math.max(0.01, ui.text_height(1))
    return cap_px / cap1
end
local function text_width(s, cap_px) return ui.text_width(s, scale_for(cap_px)) end
local function shadowed(s, x, y, cap_px, c)
    local sc = scale_for(cap_px)
    local o = math.max(1, round(cap_px / 8))
    ui.draw_text(s, x + o, y + o, sc, c[1] * 0.22, c[2] * 0.22, c[3] * 0.22, (c[4] or 1) * 0.9)
    ui.draw_text(s, x, y, sc, c[1], c[2], c[3], c[4] or 1)
end

local function seconds() return ui.get_time and ui.get_time() or 0 end

-- the games, and which one is selected (the engine keeps the list and the choice)
local games_cache, games_at
local function games()
    local now = seconds()
    if not games_cache or now - games_at > 1 then
        games_cache = (menu and (menu.get_menu_games or menu.get_games) and (menu.get_menu_games or menu.get_games)()) or {}
        games_at = now
    end
    return games_cache
end
local function selected_index()
    local active = menu and menu.get_active_game and menu.get_active_game() or ""
    for i, g in ipairs(games()) do if g.folder == active then return i end end
    return 1
end

local logo_size = {}
local function image_size(path)
    if not path or path == "" then return nil end
    local s = logo_size[path]
    if s == nil then
        local w, h = ui.get_image_size(path)
        s = (w and h) and { w, h } or false
        logo_size[path] = s
    end
    return s or nil
end

-- ===========================================================================
-- LAYOUT: where everything goes, in pixels from the top left. Replace main_menu.layout to move things.
-- ===========================================================================

local sel_title_w = 120      -- the selected game's title width, measured when drawn (the tile fits it next frame)
local game_scroll = 0

function M.layout(W, H, list, sel)
    local L = { W = W, H = H }
    -- the top bar
    local bar = round(clamp(H * 0.085, 46, 72))
    local pad = round(bar * 0.16)
    local tile = bar - 2 * pad
    L.bar, L.pad, L.tile = bar, pad, tile

    -- the game selector: the selected game at the left, the others after it (at most 4; arrows to scroll)
    local gap = round(pad * 0.7)
    local sel_w = round(tile + pad * 1.4 + sel_title_w + pad * 1.6)
    local arrow_w = round(tile * 0.55)
    local start_x = round(pad * 1.5)
    local room = W * 0.55 - start_x - sel_w - gap
    local others = {}
    for i = 1, #list do if i ~= sel then others[#others + 1] = i end end
    local fit = clamp(math.floor((room + gap) / (tile + gap)), 0, 4)
    local arrows = #others > fit
    if arrows then fit = clamp(math.floor((room - 2 * (arrow_w + gap) + gap) / (tile + gap)), 1, 4) end
    local shown = math.min(#others, fit)
    game_scroll = clamp(game_scroll, 0, math.max(0, #others - shown))
    L.shown, L.others = shown, #others
    L.tiles = {}
    local gx = start_x
    if list[sel] then L.tiles[sel] = { x = gx, y = pad, w = sel_w, h = tile }; gx = gx + sel_w + gap end
    L.arrow_left, L.arrow_right = nil, nil
    if arrows then L.arrow_left = { x = gx, y = pad, w = arrow_w, h = tile }; gx = gx + arrow_w + gap end
    for k = game_scroll + 1, game_scroll + shown do
        if others[k] then L.tiles[others[k]] = { x = gx, y = pad, w = tile, h = tile }; gx = gx + tile + gap end
    end
    if arrows then L.arrow_right = { x = gx, y = pad, w = arrow_w, h = tile } end

    -- the centre stack of buttons
    local n = #M.buttons
    local btn_h = clamp(H * 0.06, 34, 76)
    local gap_of = 0.28
    local room_px = (0.36 + 0.86) * 0.5 * H
    local need = btn_h * (n + (n - 1) * gap_of)
    if need > room_px and n > 0 then btn_h = math.max(20, room_px / (n + (n - 1) * gap_of)) end
    local btn_w = math.min(btn_h * 10, W * 0.86)
    local btn_gap = btn_h * gap_of
    local top = (1 - 0.30) * 0.5 * H
    L.buttons = {}
    local y = top
    for i = 1, n do
        L.buttons[i] = { x = (W - btn_w) / 2, y = y, w = btn_w, h = btn_h }
        y = y + btn_h + btn_gap
    end

    -- the logo, between the bar and the buttons, in its picture's proportions
    local g = list[sel]
    local room_h = top - bar
    local hh = math.min(clamp(H * 0.14, 36, 160), room_h * 0.62)
    local size = g and image_size(g.header)
    local aspect = size and size[1] / size[2] or 5
    local hw = hh * aspect
    if hw > W * 0.86 then hw = W * 0.86; hh = hw / aspect end
    L.logo = { x = (W - hw) / 2, y = bar + (room_h - hh) * 0.45, w = hw, h = hh, picture = size ~= nil }

    -- the small buttons at the right of the bar
    local tr_h = round(bar * 0.56)
    local tr_w0 = round(tr_h * 3.7)
    local right = W - round(pad * 1.5)
    L.top_right = {}
    for i = #M.top_right, 1, -1 do
        local tr_w = M.top_right[i].icon_only and round(tr_h * 1.15) or tr_w0   -- (an icon-only button is nearly square)
        L.top_right[i] = { x = right - tr_w, y = round((bar + tr_h) * 0.5) - tr_h, w = tr_w, h = tr_h }
        right = right - tr_w - round(pad * 0.8)
    end

    -- the footer
    local cap = clamp(H * 0.014, 9, 16)
    L.foot_cap, L.foot_margin = cap, round(cap * 1.5)
    L.foot_base = round(H - L.foot_margin)
    return L
end

-- ===========================================================================
-- THE SCENE: only when the game has no panorama (sky, sun, clouds and hills)
-- ===========================================================================

local function hash(i, seed)
    local h = (i * 374761393 + seed * 668265263) % 4294967296
    h = ((h ~ (h >> 13)) * 1274126177) % 4294967296
    return ((h ~ (h >> 16)) & 0xFFFFFF) / 16777216
end
local function noise(x, seed)
    local fl = math.floor(x)
    local f = x - fl
    local s = f * f * (3 - 2 * f)
    return hash(fl, seed) * (1 - s) + hash(fl + 1, seed) * s
end

function M.draw_scene(W, H)
    local t = seconds()
    local P = math.max(3, round(H / 110))
    gradient(0, 0, W, H * 0.70, { 0.25, 0.47, 0.85, 1 }, { 0.66, 0.82, 0.98, 1 })
    rect(0, H * 0.70, W, H * 0.30, { 0.66, 0.82, 0.98, 1 })
    -- the sun with a soft square glow
    local s, sx, sy = P * 9, W * 0.13, H * 0.24
    for k = 3, 1, -1 do
        local g = s + k * P * 3
        rect(sx - g / 2, sy - g / 2, g, g, { 1, 0.97, 0.80 }, 0.10)
    end
    rect(sx - s / 2, sy - s / 2, s, s, { 1, 0.96, 0.72 })
    -- clouds drifting right
    local span = W + 60 * P
    for i = 0, 8 do
        local cw = (10 + math.floor(hash(i, 11) * 14)) * P * 2
        local ch = (2 + math.floor(hash(i, 12) * 2)) * P * 2
        local speed = 4 + hash(i, 13) * 5
        local cx = (hash(i, 14) * span + t * speed * P * 0.5) % span - 30 * P
        cx = round(cx / P) * P
        local cy = round((H * 0.06 + hash(i, 15) * H * 0.30) / P) * P
        rect(cx, cy, cw, ch - P * 2, { 1, 1, 1 }, 0.82)
        rect(cx, cy + ch - P * 2, cw, P * 2, { 0.86, 0.90, 0.96 }, 0.82)
    end
    -- hills: three layers of columns
    local layers = {
        { base = 0.58, amp = 0.20, speed = 5,  scale = 0.045, seed = 21, top = { 0.50, 0.66, 0.70 }, body = { 0.42, 0.58, 0.64 }, deep = { 0.50, 0.66, 0.76 }, trees = false },
        { base = 0.70, amp = 0.12, speed = 12, scale = 0.07,  seed = 22, top = { 0.33, 0.62, 0.28 }, body = { 0.45, 0.34, 0.24 }, deep = { 0.36, 0.27, 0.20 }, trees = true },
        { base = 0.82, amp = 0.10, speed = 24, scale = 0.09,  seed = 23, top = { 0.38, 0.70, 0.30 }, body = { 0.50, 0.37, 0.25 }, deep = { 0.30, 0.30, 0.32 }, trees = true },
    }
    local col = P * 2
    for _, Ly in ipairs(layers) do
        local scroll = t * Ly.speed * P * 0.25
        local first = math.floor(scroll / col) - 6
        local count = math.floor(W / col) + 12
        for c = first, first + count - 1 do
            local x = c * col - scroll
            local n = noise(c * Ly.scale, Ly.seed) * 0.75 + noise(c * Ly.scale * 3.1, Ly.seed + 50) * 0.25
            local top = round((H * Ly.base - n * H * Ly.amp) / P) * P
            local hazy = not Ly.trees
            local edge = P * (hazy and 1 or 2)
            rect(x, top, col, edge, Ly.top)
            gradient(x, top + edge, col, H - top, { Ly.body[1], Ly.body[2], Ly.body[3], 1 }, hazy and { Ly.body[1], Ly.body[2], Ly.body[3], 1 } or { Ly.deep[1], Ly.deep[2], Ly.deep[3], 1 })
            if Ly.trees and hash(c, Ly.seed + 7) < 0.07 then
                local trunk = P * (6 + math.floor(hash(c, Ly.seed + 8) * 4))
                rect(x + col * 0.25, top - trunk, col * 0.5, trunk, { 0.40, 0.29, 0.18 })
                local lw, lh = col * 3, P * 7
                rect(x - col, top - trunk - lh * 0.6, lw, lh, { 0.22, 0.50, 0.20 })
                rect(x - col, top - trunk - lh * 0.6 + lh - P, lw, P, { 0.17, 0.40, 0.16 })
            end
        end
    end
end

-- ===========================================================================
-- DRAWING THE PARTS
-- ===========================================================================

local function box(x, y, w, h, r, c, a)
    rect(x + r, y, w - 2 * r, h, c, a)
    rect(x, y + r, r, h - 2 * r, c, a)
    rect(x + w - r, y + r, r, h - 2 * r, c, a)
end
local function outline(x, y, w, h, r, c, a)
    rect(x + r, y, w - 2 * r, 1, c, a); rect(x + r, y + h - 1, w - 2 * r, 1, c, a)
    rect(x, y + r, 1, h - 2 * r, c, a); rect(x + w - 1, y + r, 1, h - 2 * r, c, a)
    if r >= 2 then
        rect(x + 1, y + 1, 1, 1, c, a); rect(x + w - 2, y + 1, 1, 1, c, a)
        rect(x + 1, y + h - 2, 1, 1, c, a); rect(x + w - 2, y + h - 2, 1, 1, c, a)
    end
end
local WHITE = { 1, 1, 1 }

local function narrate(id, label)
    if narrator and narrator.hover then narrator.hover("title:" .. id, label .. ", " .. (narrator.word and narrator.word("button") or "button")) end
end

local function button_label(b) return tr(b.label_key, b.label or b.id) end

-- a game's initial on a coloured tile (a game with no icon)
local function placeholder_color(name, off)
    local h = 2166136261
    for i = 1, #name do h = ((h ~ name:byte(i)) * 16777619) % 4294967296 end
    local hue = (h % 360) / 360
    return 0.30 + 0.22 * math.cos(6.2832 * (hue + off))
end

function M.draw_bar(W, H, L, g, mx, my, list, sel)
    local bar = L.bar
    gradient(0, 0, W, bar, { 0.02, 0.03, 0.05, 0.72 }, { 0.02, 0.03, 0.05, 0.52 })
    rect(0, bar, W, 1, WHITE, 0.14)
    rect(0, bar + 1, W, 2, { 0, 0, 0 }, 0.18)

    -- the scroll arrows
    for _, side in ipairs({ -1, 1 }) do
        local a = side < 0 and L.arrow_left or L.arrow_right
        if a then
            local can = (side < 0) and game_scroll > 0 or (side > 0 and game_scroll + L.shown < L.others)
            local hov = can and inside(mx, my, a)
            box(a.x, a.y, a.w, a.h, 3, WHITE, hov and 0.17 or (can and 0.07 or 0.03))
            outline(a.x, a.y, a.w, a.h, 3, WHITE, hov and 0.50 or (can and 0.22 or 0.08))
            local cs = math.max(2, round(a.h / 14))
            local cx, cy = round(a.x + a.w * 0.5), round(a.y + a.h * 0.5)
            local alpha = can and (hov and 1 or 0.85) or 0.25
            for k = 0, 3 do
                local dx = (3 - k) * cs * 0.7 * side
                local ox = round(cx - cs * 0.5 + dx - side * cs * 1.05)
                rect(ox, cy - cs * (k + 1), cs, cs, WHITE, alpha)
                rect(ox, cy + cs * k, cs, cs, WHITE, alpha)
            end
        end
    end

    -- the game tiles
    L.hover_game = nil
    for i, game in ipairs(list) do
        local t = L.tiles[i]
        if t then
            local is_sel = i == sel
            local hov = inside(mx, my, t)
            if hov then L.hover_game = i end
            local grow, r = 3, 3
            if game.icon and game.icon ~= "" then
                ui.draw_image(game.icon, t.x, t.y, t.h, t.h)
                if not is_sel and not hov then rect(t.x, t.y, t.h, t.h, { 0.02, 0.03, 0.05 }, 0.50) end
            else
                local name = game.folder or "?"
                box(t.x, t.y, t.h, t.h, 2, { placeholder_color(name, 0), placeholder_color(name, 0.33), placeholder_color(name, 0.67) })
                rect(t.x + 2, t.y + t.h - 3, t.h - 4, 3, { 0, 0, 0 }, 0.25)
                local title = game.title ~= "" and game.title or name
                local letter = title:sub(1, 1):upper()
                local cap = round(t.h * 0.42)
                local d = (is_sel or hov) and 1.0 or 0.55
                shadowed(letter, round(t.x + (t.h - text_width(letter, cap)) * 0.5), round(t.y + (t.h + cap) * 0.5), cap, { d, d, d, 1 })
            end
            if is_sel then
                local fx, fy, fw, fh = t.x - grow, t.y - grow, t.w + 2 * grow, t.h + 2 * grow
                box(fx, fy, fw, fh, r, WHITE, hov and 0.16 or 0.11)
                outline(fx, fy, fw, fh, r, WHITE, 0.28)
                rect(fx + r, fy + fh - 2, fw - 2 * r, 2, M.theme.gold, 0.95)
                local capT, capS = math.max(8, round(t.h * 0.27)), math.max(7, round(t.h * 0.19))
                local title = game.title ~= "" and game.title or game.folder
                local sub = (game.author and game.author ~= "") and (tr("menu.by", "by") .. " " .. game.author) or tr("menu.game", "Game")
                local tx = t.x + t.h + round(L.bar * 0.16 * 1.4)
                shadowed(title, tx, round(t.y + t.h * 0.47), capT, { 1, 1, 1, 1 })
                shadowed(sub, tx, round(t.y + t.h * 0.86), capS, { 0.72, 0.74, 0.78, 1 })
                sel_title_w = math.ceil(math.max(text_width(title, capT), text_width(sub, capS)))
            elseif hov then
                local fx, fy, fw, fh = t.x - grow, t.y - grow, t.w + 2 * grow, t.h + 2 * grow
                box(fx, fy, fw, fh, r, WHITE, 0.12)
                outline(fx, fy, fw, fh, r, WHITE, 0.22)
                local cap = math.max(7, round(t.h * 0.22))
                local title = game.title ~= "" and game.title or game.folder
                shadowed(title, round(math.max(4, t.x + t.w * 0.5 - text_width(title, cap) * 0.5)), round(bar + cap + 8), cap, { 1, 0.92, 0.65, 1 })
            end
        end
    end

    -- Language / Textures / Mods
    for i, b in ipairs(M.top_right) do
        local r = L.top_right[i]
        if r then
            local hov = inside(mx, my, r)
            if hov then ui.set_cursor("hand"); narrate(b.id, button_label(b)) end
            box(r.x, r.y, r.w, r.h, 3, WHITE, hov and 0.17 or 0.07)
            outline(r.x, r.y, r.w, r.h, 3, WHITE, hov and 0.50 or 0.22)
            local is = round(r.h * 0.44)
            local ix, iy = round(r.x + r.h * 0.36), round(r.y + (r.h - is) * 0.5)
            local q = round(is * 0.5)
            local a = hov and 1 or 0.85
            if b.icon_only then      -- no label: the icon, bigger and in the middle
                is = round(r.h * 0.58); ix = round(r.x + (r.w - is) * 0.5); iy = round(r.y + (r.h - is) * 0.5); q = round(is * 0.5)
            end
            if b.icon == "textures" then
                rect(ix, iy, q - 1, q - 1, { 0.45, 0.75, 0.35 }, a); rect(ix + q, iy, q - 1, q - 1, { 0.60, 0.45, 0.30 }, a)
                rect(ix, iy + q, q - 1, q - 1, { 0.55, 0.58, 0.62 }, a); rect(ix + q, iy + q, q - 1, q - 1, { 0.40, 0.62, 0.90 }, a)
            elseif b.icon == "language" then
                local tail = math.max(2, round(is * 0.25))
                rect(ix, iy, is, is - tail, { 0.55, 0.80, 0.95 }, a)
                rect(ix + round(is * 0.2), iy + is - tail, math.max(2, round(is * 0.2)), tail, { 0.55, 0.80, 0.95 }, a)
            elseif b.icon == "online" then
                -- a tray with an arrow coming down into it
                local k = math.max(2, round(is * 0.22))
                local c = { 0.55, 0.85, 0.60 }
                rect(ix + round(is * 0.4), iy, k, is - k * 2, c, a)
                rect(ix + round(is * 0.2), iy + is - k * 3, k, k, c, a); rect(ix + is - round(is * 0.2) - k, iy + is - k * 3, k, k, c, a)
                rect(ix + round(is * 0.2) + k, iy + is - k * 2, is - round(is * 0.4) - k * 2, k, c, a)
                rect(ix, iy + is - k, is, k, c, a)
            elseif b.icon == "mods" then
                local k = math.max(2, round(is * 0.22))
                local c = { 0.95, 0.80, 0.40 }
                rect(ix, iy + k, is - k, is - k, c, a)
                rect(ix + (is - k) * 0.5 - k * 0.5, iy, k, k, c, a)
                rect(ix + is - k, iy + k + (is - k) * 0.5 - k * 0.5, k, k, c, a)
            end
            if b.icon_only then
                if hov then   -- its name, in a small tag under it
                    local label = button_label(b)
                    local cap = math.max(7, round(r.h * 0.30))
                    local tw = text_width(label, cap)
                    local tx = math.min(r.x + r.w - tw - 8, math.max(4, r.x + (r.w - tw) * 0.5))
                    box(tx - 5, r.y + r.h + 4, tw + 10, cap + 8, 3, { 0.05, 0.06, 0.09 }, 0.92)
                    shadowed(label, tx, r.y + r.h + 4 + cap + 3, cap, { 1, 1, 1, 1 })
                end
            else
                local cap = math.max(7, round(r.h * 0.34))
                local label = button_label(b)
                local icon_right = r.x + r.h * 0.36 + r.h * 0.44
                local tw = text_width(label, cap)
                local tx = round(icon_right + ((r.x + r.w - r.h * 0.25) - icon_right - tw) * 0.5)
                shadowed(label, tx, round(r.y + (r.h + cap) * 0.5), cap, hov and { 1, 1, 1, 1 } or { 0.88, 0.89, 0.92, 1 })
            end
        end
    end
end

local splash_for, splash_text
function M.draw_logo(W, H, L, g)
    local lg = L.logo
    if g and g.header and g.header ~= "" and lg.picture then
        ui.draw_image(g.header, lg.x, lg.y, lg.w, lg.h)
    elseif g and g.title and g.title ~= "" then
        -- no logo picture: the game's name, big and gold
        local cap = lg.h * 0.55
        local tw = text_width(g.title, cap)
        if tw > W * 0.86 then cap = cap * W * 0.86 / tw; tw = text_width(g.title, cap) end
        shadowed(g.title, round((W - tw) * 0.5), round(lg.y + (lg.h + cap) * 0.5), cap, M.theme.title)
    end
    -- the splash under the logo's right end, pulsing
    if g and g.splashes and #g.splashes > 0 then
        if splash_for ~= g.folder then
            splash_for = g.folder
            splash_text = g.splashes[math.random(#g.splashes)]
        end
        local pulse = 1 + 0.07 * math.abs(math.sin(seconds() * 6.2832 * 0.9))
        local cap = clamp(H * 0.022, 9, 22) * pulse
        local tw = text_width(splash_text, cap)
        local cx = math.min(lg.x + lg.w * 0.80, W - tw * 0.5 - 8)
        shadowed(splash_text, round(cx - tw * 0.5), round(lg.y + lg.h + cap * 1.6), cap, M.theme.splash)
    end
end

function M.draw_buttons(W, H, L, g, mx, my)
    L.hover_button = nil
    for i, b in ipairs(M.buttons) do
        local r = L.buttons[i]
        local hov = inside(mx, my, r)
        if hov then L.hover_button = i; ui.set_cursor("hand"); narrate(b.id, button_label(b)) end
        if not ui.draw_button(r.x, r.y, r.w, r.h, hov and "hover" or "normal") then
            -- the engine's own plain button
            rect(r.x - 2, r.y - 2, r.w + 4, r.h + 4, { 0.08, 0.08, 0.08, 1 })
            rect(r.x, r.y, r.w, r.h, hov and { 0.35, 0.35, 0.45, 0.95 } or { 0.20, 0.20, 0.20, 0.90 })
        end
        local cap = math.max(8, r.h * 0.42)
        local label = button_label(b)
        local cr, cg, cb = ui.get_button_text_color(hov)
        shadowed(label, round(r.x + (r.w - text_width(label, cap)) * 0.5), round(r.y + (r.h + cap) * 0.5), cap, { cr, cg, cb, 1 })
    end
end

function M.draw_footer(W, H, L, g, mx, my)
    local cap, margin, base = L.foot_cap, L.foot_margin, L.foot_base
    local info = engine.get_update_info and engine.get_update_info() or {}
    shadowed("BlockSmith " .. tostring(info.current or ""), margin, base, cap, M.theme.grey)
    L.update_rect = nil
    local notice
    if info.required then notice = tr("menu.update_required", "Update required") .. ": " .. tostring(info.latest)
    elseif info.available then notice = tr("menu.update_available", "Update available") .. ": " .. tostring(info.latest) end
    if notice and info.download and info.download ~= "" then notice = notice .. " - " .. tr("menu.update_click", "click to download") end
    if notice then
        local y = round(base - cap * 2.4)
        local w = text_width(notice, cap)
        L.update_rect = { x = margin - 4, y = y - cap * 1.4, w = w + 8, h = cap * 2 }
        local hov = inside(mx, my, L.update_rect)
        local c = info.required and (hov and { 1, 0.62, 0.58, 1 } or { 1, 0.45, 0.40, 1 }) or (hov and { 1, 0.88, 0.55, 1 } or { 1, 0.78, 0.28, 1 })
        if hov then ui.set_cursor("hand") end
        shadowed(notice, margin, y, cap, c)
    end
    local cw = text_width(M.copyright, cap)
    shadowed(M.copyright, round(W - margin - cw), base, cap, M.theme.grey)
end

-- ===========================================================================
-- THE HOOKS THE ENGINE CALLS
-- ===========================================================================

function render_main_menu(W, H)
    if not ui or not ui.draw_rect then return end
    local list = games()
    local sel = selected_index()
    local g = list[sel]
    local mx, my = ui.get_mouse()
    local L = M.layout(W, H, list, sel)
    M.last = L

    if not (g and g.has_panorama) then M.draw_scene(W, H, g) end

    -- readability: the scene a little darker, darker still at the bottom and the sides
    rect(0, 0, W, H, { 0, 0, 0 }, 0.22)
    gradient(0, H * 0.72, W, H * 0.28, { 0, 0, 0, 0 }, { 0, 0, 0, 0.45 })
    local e = W * 0.16
    gradient(0, 0, e, H, { 0, 0, 0, 0.32 }, { 0, 0, 0, 0 }, true)
    gradient(W - e, 0, e, H, { 0, 0, 0, 0 }, { 0, 0, 0, 0.32 }, true)

    M.draw_bar(W, H, L, g, mx, my, list, sel)
    M.draw_logo(W, H, L, g)
    M.draw_buttons(W, H, L, g, mx, my)
    M.draw_footer(W, H, L, g, mx, my)
    if L.hover_game or L.update_rect and inside(mx, my, L.update_rect) then ui.set_cursor("hand") end
    if L.arrow_left and inside(mx, my, L.arrow_left) or L.arrow_right and inside(mx, my, L.arrow_right) then ui.set_cursor("hand") end
end

local function run(action)
    if type(action) == "function" then return action() end
    if type(action) == "string" and engine.menu_action then return engine.menu_action(action) end
end

function handle_main_menu_click(mx, my, W, H)
    local list = games()
    local sel = selected_index()
    local L = M.last
    if not L or L.W ~= W or L.H ~= H then L = M.layout(W, H, list, sel); M.last = L end
    if L.update_rect and inside(mx, my, L.update_rect) then run("update"); return true end
    for _, side in ipairs({ -1, 1 }) do
        local a = side < 0 and L.arrow_left or L.arrow_right
        if a and inside(mx, my, a) then game_scroll = clamp(game_scroll + side, 0, math.max(0, L.others - L.shown)); return true end
    end
    for i, t in pairs(L.tiles) do
        if mx >= t.x - 3 and mx < t.x + t.w + 3 and my >= t.y - 3 and my < t.y + t.h + 3 then
            if menu and menu.select_game then menu.select_game(i); games_cache = nil end
            return true
        end
    end
    for i, b in ipairs(M.buttons) do
        if inside(mx, my, L.buttons[i]) then run(b.action); return true end
    end
    for i, b in ipairs(M.top_right) do
        if inside(mx, my, L.top_right[i]) then run(b.action); return true end
    end
    return false
end

print("[UI] main_menu.lua loaded")
