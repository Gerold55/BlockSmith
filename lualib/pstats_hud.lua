-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
--
-- pstats_hud: the hearts, the hunger bar and the death screen of a player whose health the server keeps (lualib/pstats.lua).
-- Loaded by pstats on the player's game when the first snapshot arrives; it draws nothing when the game has its own survival mod
-- running there (then that mod's HUD is the one). Pictures come from the server:  pstats.set_hud_icons{ heart_full = "heart_full.png", ... }
-- (names, or a list of names to try in order); without them the rows are drawn as plain coloured pips.
--
--   pstats_hud.icons          { heart_full, heart_half, heart_empty, hunger_full, hunger_half, hunger_empty }
--   pstats_hud.enabled = true (false hides everything)
--   pstats_hud.death_text(reason) -> title, subtitle, hint   (replace for another language / look)
-- Click to respawn (sends pstats:respawn). While dead the player cannot move (engine.set_player_controls).

local H = rawget(_G, "pstats_hud") or {}
_G.pstats_hud = H
H.enabled = true
H.icons = H.icons or {}
H.reason = H.reason or ""

function H.death_text(reason)
    return "You died!", (reason and reason ~= "") and ("You " .. reason) or "", "Click to respawn"
end

local function pick(v)
    if type(v) == "table" then
        for _, n in ipairs(v) do
            if not engine or not engine.find_texture then return n end
            local f = engine.find_texture(n)
            if f then return f end
        end
        return v[1]
    end
    if type(v) == "string" and engine and engine.find_texture then return engine.find_texture(v) or v end
    return v
end

local function row(ui, kind, value, max, x, y, size, step, right_to_left, pip)
    local ic = H.icons
    local full, half, empty = pick(ic[kind .. "_full"]), pick(ic[kind .. "_half"]), pick(ic[kind .. "_empty"])
    local count = math.ceil(max / 2)
    for i = 1, count do
        local px = right_to_left and (x - i * step) or (x + (i - 1) * step)
        local left = value - (i - 1) * 2
        if full or empty then
            if empty then ui.draw_image(empty, px, y, size, size) end
            if left >= 2 and full then ui.draw_image(full, px, y, size, size)
            elseif left >= 1 and (half or full) then
                ui.draw_image(half or full, px, y, size, size, (not half) and { alpha = 0.55 } or nil)
            end
        else                                              -- no pictures: pips
            local r, g, b = pip[1], pip[2], pip[3]
            ui.draw_rect(px + size * 0.15, y + size * 0.15, size * 0.7, size * 0.7, r * 0.25, g * 0.25, b * 0.25, 0.8)
            if left >= 2 then ui.draw_rect(px + size * 0.15, y + size * 0.15, size * 0.7, size * 0.7, r, g, b, 1)
            elseif left >= 1 then ui.draw_rect(px + size * 0.15, y + size * 0.15, size * 0.35, size * 0.7, r, g, b, 1) end
        end
    end
end

function H.draw(W, Hh)
    local m = rawget(_G, "pstats") and pstats.mirror
    if not H.enabled or not m or rawget(_G, "survival") or not ui then return false end
    local bx, by, bw = 0.5 * W - 182, Hh - 22, 364
    if hotbar and hotbar.get_rect then
        local ok, x, y, w = pcall(hotbar.get_rect, W, Hh)
        if ok and x then bx, by, bw = x, y, w end
    end
    local size = math.floor(math.max(12, bw / 20))
    local step = size * 0.92
    local y = by - size - size * 0.35
    if m.dead then
        ui.draw_rect(0, 0, W, Hh, 0.45, 0, 0, 0.55)
        local big, small = Hh / 540 * 1.6, Hh / 540 * 0.8
        local title, sub, hint = H.death_text(H.reason)
        ui.draw_text(title, (W - ui.text_width(title, big)) / 2, Hh * 0.32, big, 1, 1, 1)
        if sub ~= "" then ui.draw_text(sub, (W - ui.text_width(sub, small)) / 2, Hh * 0.45, small, 0.9, 0.85, 0.85) end
        local pulse = 0.7 + 0.3 * math.sin((ui.get_time and ui.get_time() or 0) * 4)
        ui.draw_text(hint, (W - ui.text_width(hint, small)) / 2, Hh * 0.58, small, pulse, pulse, 0.6)
        return true
    end
    row(ui, "heart", math.ceil(m.hp or 20), 20, bx, y, size, step, false, { 0.85, 0.15, 0.15 })
    row(ui, "hunger", math.ceil(m.food or 20), 20, bx + bw, y, size, step, true, { 0.8, 0.55, 0.2 })
    if H.flash and H.flash > 0 and ui.draw_rect then ui.draw_rect(0, 0, W, Hh, 0.8, 0, 0, math.min(0.4, H.flash * 0.6)) end
    return true
end

local was_dead = false
local function setup()
    if H._installed then return end
    H._installed = true
    local ev = rawget(_G, "events")
    if not (ev and ev.on) then return end
    ev.on("render_hud", function(e) pcall(H.draw, e.W, e.H) end)
    local last_hp
    ev.on("update", function(e)
        local m = pstats and pstats.mirror
        if not m or rawget(_G, "survival") then return end
        local dt = type(e) == "table" and e.dt or 0.05
        H.flash = math.max(0, (H.flash or 0) - dt)
        if last_hp and m.hp < last_hp then H.flash = 0.35 end
        last_hp = m.hp
        if m.dead ~= was_dead then
            was_dead = m.dead
            if engine and engine.set_player_controls then
                pcall(engine.set_player_controls, m.dead and { move = false, jump = false, sprint = false, sneak = false }
                                                         or { move = true, jump = true, sprint = true, sneak = true })
            end
        end
    end)
    ev.on("player_click", function()
        local m = pstats and pstats.mirror
        if m and m.dead and not rawget(_G, "survival") and engine and engine.send_to_server then
            engine.send_to_server("pstats:respawn", "")
            return true
        end
        return false
    end)
end
H.setup = setup
setup()

return H
