-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- legacy_prompt.lua - "Join without encryption?" for older servers
-- ---------------------------------------------------------------------------
-- BlockSmith encrypts every multiplayer connection. A server older than that cannot answer the encrypted handshake.
-- The engine notices (engine.get_connection_status().legacy_pending) and waits; this file asks the player. It sits on top
-- of the Multiplayer screen, like the other dialogs there.
--   Join without encryption  -> engine.accept_legacy_server(remember)
--   Cancel                   -> engine.decline_legacy_server()
-- ---------------------------------------------------------------------------

local remember = false

local function pending()
    if not (engine and engine.get_connection_status and engine.accept_legacy_server) then return nil end
    local st = engine.get_connection_status()
    if st and st.legacy_pending then return st end
    return nil
end

local function layout(W, H)
    local S = math.max(1, math.floor(H / 360 + 0.5))
    local w, h = math.min(W - 20 * S, 300 * S), 150 * S
    local x, y = (W - w) / 2, (H - h) / 2
    return { S = S, x = x, y = y, w = w, h = h,
        join   = { x = x + 12 * S, y = y + h - 30 * S, w = (w - 36 * S) * 0.62, h = 20 * S },
        cancel = { x = x + 12 * S + (w - 36 * S) * 0.62 + 12 * S, y = y + h - 30 * S, w = (w - 36 * S) * 0.38, h = 20 * S },
        check  = { x = x + 12 * S, y = y + h - 54 * S, w = w - 24 * S, h = 16 * S } }
end

local function inside(b, mx, my) return mx >= b.x and mx < b.x + b.w and my >= b.y and my < b.y + b.h end

local function wrap(text, scale, maxw)
    local lines, line = {}, ""
    for word in text:gmatch("%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if ui.text_width(try, scale) > maxw and line ~= "" then lines[#lines + 1] = line; line = word else line = try end
    end
    if line ~= "" then lines[#lines + 1] = line end
    return lines
end

local function button(b, label, S, hover, primary)
    local r, g, bl = 0.18, 0.2, 0.25
    if primary then r, g, bl = 0.55, 0.32, 0.12 end
    if hover then r, g, bl = r + 0.12, g + 0.12, bl + 0.12 end
    ui.draw_rect(b.x, b.y, b.w, b.h, r, g, bl, 1)
    local fs = 0.5 * S
    local tw = ui.text_width(label, fs)
    ui.draw_text(label, b.x + (b.w - tw) / 2, b.y + b.h / 2 + ui.text_height(fs) / 2, fs, 1, 1, 1, 1)
end

local function draw(W, H)
    local st = pending()
    if not st then remember = false; return end
    local L = layout(W, H)
    local S, fs = L.S, 0.5 * L.S
    ui.draw_rect(0, 0, W, H, 0, 0, 0, 0.6)
    ui.draw_rect(L.x, L.y, L.w, L.h, 0.09, 0.10, 0.13, 1)
    ui.draw_rect(L.x, L.y, L.w, 2 * S, 1, 0.55, 0.2, 1)
    local title = "This server does not use encryption"
    ui.draw_text(title, L.x + (L.w - ui.text_width(title, fs * 1.1)) / 2, L.y + 8 * S + ui.text_height(fs * 1.1), fs * 1.1, 1, 0.8, 0.4, 1)
    local body = (st.address ~= "" and (st.address .. " ") or "") ..
        "did not answer the encrypted handshake. It is probably an older BlockSmith. If you join anyway, everything you send, " ..
        "your chat and your login, can be read by anyone on the network between you and the server."
    local y = L.y + 26 * S
    for _, line in ipairs(wrap(body, fs * 0.9, L.w - 24 * S)) do
        ui.draw_text(line, L.x + 12 * S, y + ui.text_height(fs * 0.9), fs * 0.9, 0.85, 0.85, 0.9, 1)
        y = y + ui.text_height(fs * 0.9) + 2 * S
    end
    local mx, my = ui.get_mouse()
    local c = L.check
    ui.draw_rect(c.x, c.y + 2 * S, 12 * S, 12 * S, 0.3, 0.32, 0.38, 1)
    if remember then ui.draw_rect(c.x + 3 * S, c.y + 5 * S, 6 * S, 6 * S, 1, 0.8, 0.4, 1) end
    ui.draw_text("Remember this server", c.x + 18 * S, c.y + 2 * S + ui.text_height(fs), fs, 0.9, 0.9, 0.95, 1)
    button(L.join, "Join without encryption", S, inside(L.join, mx, my), true)
    button(L.cancel, "Cancel", S, inside(L.cancel, mx, my), false)
end

local function click(mx, my, W, H)
    if not pending() then return false end
    local L = layout(W, H)
    if inside(L.check, mx, my) then remember = not remember
    elseif inside(L.join, mx, my) then local r = remember; remember = false; engine.accept_legacy_server(r)
    elseif inside(L.cancel, mx, my) then remember = false; engine.decline_legacy_server() end
    return true
end

-- Sit on top of the Multiplayer screen
do
    local orig_render, orig_click, orig_key = render_multiplayer, handle_multiplayer_click, handle_multiplayer_key
    if orig_render then
        function render_multiplayer(W, H, ...)
            orig_render(W, H, ...)
            draw(W, H)
        end
    end
    if orig_click then
        function handle_multiplayer_click(mx, my, W, H, ...)
            if click(mx, my, W, H) then return true end
            return orig_click(mx, my, W, H, ...)
        end
    end
    if orig_key then
        function handle_multiplayer_key(key, action, mods, ...)
            if pending() then
                if action == 1 and key == 256 then engine.decline_legacy_server() end     -- Escape
                return true
            end
            return orig_key(key, action, mods, ...)
        end
    end
end
print("[UI] legacy_prompt.lua loaded")
