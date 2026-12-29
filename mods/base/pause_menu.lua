-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- pause_menu.lua — Pause Menu
-- ---------------------------------------------------------------------------
-- Opened with Escape while playing. Everything here is editable.
--
-- Uses the same ui.* drawing functions as inventory.lua, plus:
--   engine.resume()        close the menu and go back to the game
--   engine.quit_to_menu()  return to the title screen
--   engine.quit()          close the game
--   engine.is_paused()
--
-- C++ calls:
--   render_pause_menu(width, height)
--   handle_pause_click(mx, my, width, height)
--
-- A game that wants another look (games/<game>/menu/pause_menu.lua) sets these two instead of replacing the functions
-- above, so that screens other mods put over the pause menu (Skins) still work:
--   pause_menu.render(W, H, ctx)          draws it
--   pause_menu.click(mx, my, W, H, ctx)   handles a click; returns true if it used it
-- ctx = { back, host, options, quit, quit_game, extra = { buttons other mods added }, status, is_error }.
-- Each button is { label, action, disabled }.
-- ---------------------------------------------------------------------------

print("[UI] pause_menu.lua loaded")
-- translations: the engine's own texts are in mods/base/lang/*.json (see lang.lua). Texts drawn
-- as they are written here are looked up in a language file's "strings" section.
local function tr(s)
    if type(s) == "string" and lang and lang.gettext then return lang.gettext(s) end
    return s
end


-- ===========================================================================
-- THEME
-- ===========================================================================

local Theme = {
    colors = {
        dim            = { 0.00, 0.00, 0.00, 0.60 },
        title          = { 1.00, 1.00, 1.00, 1.00 },
        outline        = { 0.00, 0.00, 0.00, 1.00 },
        outline_hover  = { 1.00, 1.00, 1.00, 1.00 },
        button         = { 0.44, 0.44, 0.44, 1.00 },
        button_hover   = { 0.50, 0.55, 0.78, 1.00 },
        button_off     = { 0.27, 0.27, 0.27, 1.00 },
        bevel_light    = { 1.00, 1.00, 1.00, 0.30 },
        bevel_dark     = { 0.00, 0.00, 0.00, 0.35 },
        text           = { 0.88, 0.88, 0.88, 1.00 },
        text_hover     = { 1.00, 1.00, 0.63, 1.00 },
        text_off       = { 0.63, 0.63, 0.63, 1.00 },
    },

    -- Keep these in sync with inventory.lua so text looks the same everywhere
    font = { char_w = 10, char_h = 14, base_scale = 0.5, y_offset = 1.0 },

    -- Sizes in GUI pixels (multiplied by the GUI scale)
    button_w   = 200,
    button_h   = 20,
    button_gap = 4,
    title_gap  = 24,
}

-- ===========================================================================
-- BUTTONS — add, remove or reorder freely
--   label    : text on the button
--   action   : function called when clicked
--   disabled : greyed out and not clickable
--   { gap = n } adds n GUI pixels of empty space
-- ===========================================================================

local Title = "Game Menu"

-- Multiplayer: "Host Game" opens this world to other players (its label and the status
-- line below the buttons are updated every frame from engine.get_network_info()).
local HostButton
HostButton = { label = "Host Game", action = function()
    local info = engine.get_network_info()
    if info.hosting then
        engine.stop_hosting()
    else
        local ok, err = engine.host_game()
        if ok == false then HostButton.error = err else HostButton.error = nil end
    end
end }

local QuitButton = { label = "Quit to Title", action = function() engine.quit_to_menu() end }

local Buttons = {
    { label = "Back to Game",  action = function() engine.resume() end },
    { gap = 12 },
    HostButton,
    { label = "Options...",    action = function() engine.open_settings() end },
    { gap = 12 },
    QuitButton,
    { label = "Quit Game",     action = function() engine.quit() end },
}
if not product_has("multiplayer") then                  -- (a single-game build without multiplayer: no hosting)
    for i = #Buttons, 1, -1 do if Buttons[i] == HostButton then table.remove(Buttons, i) end end
end

-- Text shown under the buttons (nil = nothing)
local function update_network_buttons()
    if not engine.get_network_info then return nil end
    local info = engine.get_network_info()
    if info.joined then
        HostButton.label = "Playing on a server"
        HostButton.disabled = true
        QuitButton.label = "Disconnect"
        return tr("Connected to ") .. (info.address or "a server") .. " - " .. info.players .. " online", false
    end
    HostButton.disabled = false
    QuitButton.label = "Quit to Title"
    if info.hosting then
        HostButton.label = "Stop Hosting"
        return tr("Hosting on port ") .. info.port .. " - " .. info.players .. " online. Friends join with your IP address.", false
    end
    HostButton.label = "Host Game"
    if HostButton.error then return HostButton.error, true end
    return nil
end

-- ===========================================================================
-- HELPERS
-- ===========================================================================

local C = Theme.colors

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function inside(mx, my, x, y, w, h)
    return mx >= x and mx < x + w and my >= y and my < y + h
end

local function rect(x, y, w, h, c)
    if w <= 0 or h <= 0 then return end
    ui.draw_rect(x, y, w, h, c[1], c[2], c[3], c[4] or 1)
end

local function text_width(str, scale)
    str = tr(str)
    if ui.text_width then return ui.text_width(str, scale) end   -- exact, from the engine
    return #str * Theme.font.char_w * scale
end
local function text_height(scale)
    if ui.text_height then return ui.text_height(scale) end      -- capital letter height
    return Theme.font.char_h * scale
end

-- `y` is the TOP of the text
local function text(str, x, y, scale, c, S)
    str = tr(str)
    y = y + (ui.text_height and ui.text_height(scale) or Theme.font.char_h * scale) * Theme.font.y_offset
    ui.draw_text(str, x + S, y + S, scale, c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, c[4] or 1)  -- shadow
    ui.draw_text(str, x, y, scale, c[1], c[2], c[3], c[4] or 1)
end

local function text_centered(str, cx, y, scale, c, S)
    text(str, cx - text_width(str, scale) / 2, y, scale, c, S)
end

-- ===========================================================================
-- LAYOUT — shared by drawing and clicking
-- ===========================================================================

-- Buttons other mods add: pause_menu.add_button({ label = "Advancements", action = function() ... end [, disabled = ..., danger = ...] })
-- They sit above "Options...". (The list is shared, so a mod that loads before this file can add its button too.)
pause_menu = pause_menu or {}
pause_menu.extra = pause_menu.extra or {}
if not pause_menu.add_button then
    function pause_menu.add_button(def)
        assert(type(def) == "table" and def.label and def.action, "pause_menu.add_button({ label = ..., action = function })")
        for _, b in ipairs(pause_menu.extra) do if b.label == def.label then return end end
        table.insert(pause_menu.extra, def)
    end
end

local function merged_buttons()
    local extra = pause_menu.extra
    if #extra == 0 then return Buttons end
    local out, placed = {}, false
    for _, b in ipairs(Buttons) do
        if not placed and b.label == "Options..." then
            for _, e in ipairs(extra) do out[#out + 1] = e end
            out[#out + 1] = { gap = 0 }
            placed = true
        end
        out[#out + 1] = b
    end
    if not placed then for _, e in ipairs(extra) do out[#out + 1] = e end end
    return out
end

local function compute_layout(W, H)
    local S = math.min(W / 480, H / 360)
    S = clamp(math.floor(S * 2) / 2, 1, 4)

    local fs = Theme.font.base_scale * S
    local bw, bh = Theme.button_w * S, Theme.button_h * S

    -- Total height of title + buttons, so the whole block is centred
    local list = merged_buttons()
    local total = text_height(fs) + Theme.title_gap * S
    for i, b in ipairs(list) do
        if b.gap then
            total = total + b.gap * S
        else
            total = total + bh
            if i < #list then total = total + Theme.button_gap * S end
        end
    end

    local L = { S = S, fs = fs, items = {} }
    L.cx = W / 2
    local y = math.floor((H - total) / 2)
    L.titleY = y
    y = y + text_height(fs) + Theme.title_gap * S

    local x = math.floor((W - bw) / 2)
    for _, b in ipairs(list) do
        if b.gap then
            y = y + b.gap * S
        else
            table.insert(L.items, { x = x, y = y, w = bw, h = bh, button = b })
            y = y + bh + Theme.button_gap * S
        end
    end
    return L
end

-- ===========================================================================
-- WIDGETS
-- ===========================================================================

local function draw_button(it, hovered, S, fs)
    local b = it.button
    local x, y, w, h = it.x, it.y, it.w, it.h
    if hovered and not b.disabled and narrator and narrator.hover then
        narrator.hover("pause:" .. tostring(b.label), tostring(b.label) .. ", " .. narrator.word("button"))
    end

    local fill = b.disabled and C.button_off or (hovered and C.button_hover or C.button)
    local outline = (hovered and not b.disabled) and C.outline_hover or C.outline

    rect(x, y, w, h, outline)                                   -- outline
    rect(x + S, y + S, w - 2 * S, h - 2 * S, fill)              -- body
    if not b.disabled then
        rect(x + S, y + S, w - 2 * S, S, C.bevel_light)         -- top highlight
        rect(x + S, y + 2 * S, S, h - 3 * S, C.bevel_light)     -- left highlight
        rect(x + S, y + h - 2 * S, w - 2 * S, S, C.bevel_dark)  -- bottom shadow
    end

    local tc = b.disabled and C.text_off or (hovered and C.text_hover or C.text)
    text_centered(b.label or "", x + w / 2, y + (h - text_height(fs)) / 2, fs, tc, S)
end

-- ===========================================================================
-- RENDER / INPUT
-- ===========================================================================

local QuitGameButton = Buttons[#Buttons]
local OptionsButton
for _, b in ipairs(Buttons) do if b.label == "Options..." then OptionsButton = b end end

local function context()
    local status, is_error = update_network_buttons()
    return { back = Buttons[1], host = product_has("multiplayer") and HostButton or nil, options = OptionsButton, quit = QuitButton, quit_game = QuitGameButton,
             extra = pause_menu.extra, status = status, is_error = is_error }
end

function render_pause_menu(W, H)
    if not ui or not ui.draw_rect then return end
    if pause_menu.render then return pause_menu.render(W, H, context()) end

    local L = compute_layout(W, H)
    local mx, my = ui.get_mouse()

    local status, is_error = update_network_buttons()

    rect(0, 0, W, H, C.dim)
    text_centered(Title, L.cx, L.titleY, L.fs, C.title, L.S)

    for _, it in ipairs(L.items) do
        local hovered = inside(mx, my, it.x, it.y, it.w, it.h)
        draw_button(it, hovered, L.S, L.fs)
    end

    if status and #L.items > 0 then
        local last = L.items[#L.items]
        local color = is_error and { 1.0, 0.45, 0.40, 1.0 } or { 0.75, 0.75, 0.75, 1.0 }
        text_centered(status, L.cx, last.y + last.h + 10 * L.S, L.fs * 0.85, color, L.S)
    end
end

function handle_pause_click(mx, my, W, H)
    if pause_menu.click then return pause_menu.click(mx, my, W, H, context()) end
    local L = compute_layout(W, H)
    for _, it in ipairs(L.items) do
        local b = it.button
        if inside(mx, my, it.x, it.y, it.w, it.h) and not b.disabled and b.action then
            b.action()
            return true
        end
    end
    return false
end
