-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- loading.lua — the loading screen
-- ---------------------------------------------------------------------------
-- Shown while a world opens, a server is joined or the spawn area builds. The engine draws the game's
-- rotating panorama behind it (or nothing, when the game has none) and calls render_loading(W, H) every frame.
--
--   • the world's name and the game's name, with a little block bobbing above them
--   • what the game is doing right now ("Loading terrain", "Building the landscape" ...) with animated dots
--   • a progress bar made of grass blocks that fill up one by one
--   • a "Did you know?" tip underneath, changing every few seconds; tips can name the player's own keys
--
-- For games and mods:
--
--   loading.register_tip("Hold {key:sprint} to run.")   add a tip. {key:action} becomes the player's key for that
--                                                       control (forward, jump, sneak, sprint, inventory, chat, command,
--                                                       player_list, third_person, hide_hud, debug_info, pick_block)
--   loading.set_icon("core_blocks:grass")               the block that bobs above the name (default: the first of
--                                                       grass_block, grass, dirt, stone that exists)
--   loading.theme.<name> = { r, g, b }                  colours: bar_fill, bar_top, bar_empty, card, accent, title, muted
--   loading.stage_text(info) -> string                  replace this function to say your own things
--   function render_loading(W, H) ... end               or replace the whole screen (engine.get_loading_info() has the data)
--
--   loading.register_dimension("mod:dim", look)         the screen shown while a player travels INTO that dimension (like Minecraft's
--                                                       "Loading terrain" on the way to the Nether). look = {
--                                                         title = "Entering The Rift", subtitle = "The Fractured Dimension",
--                                                         gradient = { {r,g,b}, {r,g,b} }       top and bottom colour of the backdrop
--                                                         theme = { accent=, bar_fill=, bar_top=, bar_empty=, card=, title=, muted= }
--                                                         icon = "mod:block"                    the block that bobs above the title
--                                                         motes = { r, g, b }                   drifting specks (omit for none)
--                                                         tips = { "...", ... }                 shown instead of the general tips
--                                                         stage = function(info) return "text" end }   all fields optional
--                                                       A dimension without a look gets a plain dark screen saying "Entering <name>".
--
-- engine.get_loading_info() -> { progress 0..1, elapsed seconds, world, game (folder name), multiplayer, address,
--                                spawn_placed, spawn_waiting, reloading, backdrop, chunks_done, chunks_total, radius }
-- ---------------------------------------------------------------------------

loading = loading or {}
local L = loading

local function tr(s)
    if type(s) == "string" and lang and lang.gettext then return lang.gettext(s) end
    return s
end

-- ===========================================================================
-- THEME
-- ===========================================================================

L.theme = L.theme or {
    bar_fill  = { 0.42, 0.30, 0.18 },     -- the dirt of a filled block
    bar_top   = { 0.36, 0.72, 0.28 },     -- its grass
    bar_empty = { 0.07, 0.08, 0.10 },
    card      = { 0.06, 0.07, 0.09 },
    accent    = { 0.98, 0.82, 0.36 },
    title     = { 1.00, 1.00, 1.00 },
    muted     = { 0.70, 0.74, 0.80 },
}
local T = L.theme

-- ===========================================================================
-- TIPS
-- ===========================================================================

local tips = {
    "Hold {key:sprint} while moving to run. {key:sneak} walks slowly and keeps you from falling off edges.",
    "Press {key:third_person} to see yourself from the outside.",
    "Hold {key:player_list} to see who is playing.",
    "Press {key:chat} to chat, or {key:command} to start a command. Tab completes names and commands.",
    "Press {key:debug_info} for the frame rate and network information.",
    "Press {key:hide_hud} to hide the interface for a screenshot.",
    "Middle click (or {key:pick_block}) picks the block you are looking at.",
    "Every key can be changed in Settings > Controls, including the keys client mods add.",
    "Client mods are small scripts that run only in your game: a minimap, waypoints, a voice chat. Switch them on in Mods, no restart needed.",
    "A server can give you its own client mods. The game asks first: answer with .servermods yes or .servermods no.",
    "Voice chat needs your permission once: Settings > Accessibility > Voice chat.",
    "Slabs and stairs can hold water. Place them in a stream and the water stays.",
    "A mirror shows the room it hangs in. Frame one with blocks for a nicer look.",
    "Lava lights its surroundings and stays dangerous: don't swim in it.",
    "Mods and texture packs can be switched on from the title screen. Languages too, under Settings > Accessibility.",
    "The narrator can read menus and chat aloud: Settings > Accessibility.",
}
local custom_tips = {}
L.dimension_looks = L.dimension_looks or {}
function L.register_dimension(name, look)
    if type(name) == "string" and type(look) == "table" then L.dimension_looks[name] = look end
end
local function pretty(name)
    local n = tostring(name):gsub("^[%w_]+:", ""):gsub("_", " ")
    return (n:gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b end))
end

function L.register_tip(text)
    if type(text) == "string" and text ~= "" then custom_tips[#custom_tips + 1] = text end
end
function L.tips()
    local out = {}
    for _, t in ipairs(custom_tips) do out[#out + 1] = t end     -- the game's own tips come first
    for _, t in ipairs(tips) do out[#out + 1] = t end
    return out
end

-- {key:action} -> the player's key
local key_names
local function refresh_keys()
    key_names = {}
    if engine.get_keybinds then
        for _, b in ipairs(engine.get_keybinds()) do key_names[b.action] = b.key_name end
    end
end
local function expand(text)
    return (tr(text):gsub("{key:([%w_]+)}", function(action)
        return key_names[action] or action
    end))
end

-- ===========================================================================
-- DRAWING HELPERS
-- ===========================================================================

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function lerp(a, b, t) return a + (b - a) * t end
local function rect(x, y, w, h, c, a)
    if w > 0 and h > 0 then ui.draw_rect(x, y, w, h, c[1], c[2], c[3], a or c[4] or 1) end
end
local function text_w(s, scale) return ui.text_width and ui.text_width(s, scale) or #s * 5 * scale end
local function text_h(scale) return ui.text_height and ui.text_height(scale) or 7 * scale end
-- `y` is the top of the text
local function text(s, x, y, scale, c, a, shadow)
    local base = y + text_h(scale)
    if shadow ~= false then ui.draw_text(s, x + scale * 2, base + scale * 2, scale, c[1] * 0.2, c[2] * 0.2, c[3] * 0.2, (a or 1) * 0.9) end
    ui.draw_text(s, x, base, scale, c[1], c[2], c[3], a or 1)
end
local function text_c(s, cx, y, scale, c, a, shadow) text(s, cx - text_w(s, scale) / 2, y, scale, c, a, shadow) end

local function wrap(s, scale, max_w)
    local lines, line = {}, ""
    for word in s:gmatch("%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if text_w(try, scale) > max_w and line ~= "" then
            lines[#lines + 1] = line
            line = word
        else
            line = try
        end
    end
    if line ~= "" then lines[#lines + 1] = line end
    return lines
end

-- the block that bobs above the name
local icon_name
local function pick_icon()
    if icon_name then return icon_name end
    local def = engine.get_block_def
    for _, n in ipairs({ "grass_block", "grass", "dirt", "stone" }) do
        local ok, d = pcall(function() return def and def(n) end)
        if ok and d then icon_name = n; return n end
    end
    -- the game's own names have a mod prefix: look through the list
    if engine.list_blocks then
        local ok, list = pcall(engine.list_blocks)
        if ok and type(list) == "table" then
            for _, want in ipairs({ "grass", "dirt", "stone" }) do
                for _, n in ipairs(list) do
                    local name = type(n) == "table" and (n.name or n.id) or n
                    if type(name) == "string" and name:find(want, 1, true) then icon_name = name; return name end
                end
            end
        end
    end
    icon_name = false
    return false
end
function L.set_icon(name) icon_name = name end

-- ===========================================================================
-- WHAT IS HAPPENING
-- ===========================================================================

function L.stage_text(info)
    if info.reloading then return tr("Loading mods") end
    if info.multiplayer and info.progress <= 0.01 and info.elapsed < 8 then
        return tr("Joining") .. " " .. (info.address ~= "" and info.address or tr("the server"))
    end
    if info.travel then
        if info.progress < 0.45 then return tr("Loading terrain") end
        if info.progress < 0.85 then return tr("Building the landscape") end
        return tr("Arriving")
    end
    if info.elapsed < 0.6 and info.progress <= 0.01 then return tr("Opening the world") end
    if info.progress < 0.45 then return tr("Loading terrain") end
    if info.progress < 0.85 then return tr("Building the landscape") end
    return tr("Placing you in the world")
end

-- ===========================================================================
-- THE SCREEN
-- ===========================================================================

local shown = 0                 -- the bar's fill, easing towards the real progress
local last_time = nil
local tip_start = nil           -- ui time the tips started rotating
local tip_offset = 0
local last_elapsed = 1e9

local TIP_SECONDS = 7

function render_loading(W, H)
    if not ui or not ui.draw_rect then return end
    local info = engine.get_loading_info and engine.get_loading_info() or { progress = 0, elapsed = 0, world = "", game = "", game_title = "" }
    local now = ui.get_time and ui.get_time() or 0
    if not key_names then refresh_keys() end

    -- a new loading starts: begin the bar and the tips again
    if info.elapsed < last_elapsed then
        shown = 0
        tip_start = now
        tip_offset = math.floor((now * 1000) % 997)
        refresh_keys()
    end
    last_elapsed = info.elapsed
    local dt = last_time and clamp(now - last_time, 0, 0.1) or 0
    last_time = now
    shown = shown + (clamp(info.progress, 0, 1) - shown) * clamp(dt * 6, 0, 1)
    if shown > info.progress then shown = info.progress end

    local S = clamp(math.floor(math.min(W / 480, H / 360) * 2) / 2, 1, 4)

    -- a trip to another dimension: that dimension's own look
    local look, T = nil, L.theme
    if info.travel then
        look = L.dimension_looks[info.dimension] or {}
        T = setmetatable(look.theme or {}, { __index = L.theme })
    end

    -- behind everything: the game's panorama, dimmed; or a plain dark sky
    if look then
        local g = look.gradient or { { 0.10, 0.10, 0.14 }, { 0.02, 0.02, 0.04 } }
        ui.draw_gradient(0, 0, W, H, { g[1][1], g[1][2], g[1][3], 1 }, { g[2][1], g[2][2], g[2][3], 1 })
        if look.motes then          -- specks drifting slowly upward (cheap, no state: positions come from the clock)
            local c = look.motes
            for i = 1, 70 do
                local sx = (math.sin(i * 12.9898) * 43758.5453) % 1
                local sy = (math.sin(i * 78.233) * 12345.678) % 1
                local sp = 0.02 + (i % 7) * 0.008
                local px = (sx + math.sin(now * 0.3 + i) * 0.01) * W
                local py = ((sy - now * sp) % 1) * H
                local a = 0.25 + 0.45 * (0.5 + 0.5 * math.sin(now * 1.7 + i))
                local sz = (1 + (i % 3)) * S
                rect(px, py, sz, sz, c, a * 0.8)
            end
        end
    elseif info.backdrop then
        rect(0, 0, W, H, { 0, 0, 0 }, 0.42)
    else
        ui.draw_gradient(0, 0, W, H, { 0.10, 0.13, 0.19, 1 }, { 0.03, 0.04, 0.06, 1 })
    end
    ui.draw_gradient(0, 0, W, H * 0.22, { 0, 0, 0, 0.55 }, { 0, 0, 0, 0 })
    ui.draw_gradient(0, H * 0.70, W, H * 0.30, { 0, 0, 0, 0 }, { 0, 0, 0, 0.60 })

    local cx = W / 2
    local y = H * 0.17

    -- the bobbing block
    local size = 24 * S
    local icon = look and look.icon or pick_icon()
    if icon and ui.draw_block_icon then
        local bob = math.sin(now * 2.2) * 2.5 * S
        local shadow_w = size * (0.8 - 0.1 * math.sin(now * 2.2))
        ui.draw_ring = ui.draw_ring
        ui.draw_circle(cx, y + size + 5 * S, shadow_w * 0.5, 0, 0, 0, 0.30)
        pcall(ui.draw_block_icon, icon, cx - size / 2, y + bob, size)
    end
    y = y + size + 12 * S

    -- the world and the game
    local world = info.world ~= "" and info.world or tr("Multiplayer")
    if info.multiplayer and info.address ~= "" then world = info.address end
    if look then world = tr(look.title or ("Entering " .. pretty(info.dimension))) end
    local title_scale = 0.9 * S
    text_c(world, cx, y, title_scale, T.title)
    y = y + text_h(title_scale) + 4 * S
    local game = info.game_title
    if (not game or game == "") and engine.get_game_info then
        local gi = engine.get_game_info() or {}
        game = gi.title
    end
    if not game or game == "" then game = info.game end
    if look then game = look.subtitle and tr(look.subtitle) or "" end
    if game and game ~= "" then text_c(game, cx, y, 0.5 * S, T.muted, 0.9) end
    y = y + text_h(0.5 * S) + 16 * S

    -- the stage, with dots that come and go
    local status = (look and look.stage) and look.stage(info) or L.stage_text(info)
    local dots = string.rep(".", math.floor(now * 2.5) % 4)
    local sw = text_w(status, 0.55 * S)
    text(status, cx - sw / 2, y, 0.55 * S, T.accent)
    text(dots, cx + sw / 2 + 1 * S, y, 0.55 * S, T.accent)
    y = y + text_h(0.55 * S) + 7 * S

    -- the bar: grass blocks that fill in
    local segs = 20
    local bar_w = clamp(W * 0.56, 120 * S, 320 * S)
    local seg_w = math.floor(bar_w / segs)
    bar_w = seg_w * segs
    local seg_h = 12 * S
    local gap = math.max(1, math.floor(S * 0.5))
    local bx = math.floor(cx - bar_w / 2)
    rect(bx - 3 * S, y - 3 * S, bar_w + 6 * S, seg_h + 6 * S, T.card, 0.85)
    rect(bx - 3 * S, y - 3 * S, bar_w + 6 * S, S, { 1, 1, 1 }, 0.10)
    local fill = shown * segs
    for i = 0, segs - 1 do
        local x = bx + i * seg_w
        local w = seg_w - gap
        local f = clamp(fill - i, 0, 1)
        rect(x, y, w, seg_h, T.bar_empty)
        if f > 0 then
            local h = seg_h * f
            rect(x, y + seg_h - h, w, h, T.bar_fill)                                  -- dirt
            rect(x, y + seg_h - h, w, math.min(h, 4 * S), T.bar_top)                  -- grass on top
            rect(x, y + seg_h - h, w, math.min(h, S), { 1, 1, 1 }, 0.25)              -- a bit of light
            rect(x, y + seg_h - math.min(h, S), w, math.min(h, S), { 0, 0, 0 }, 0.25) -- and shadow
        end
        -- the block being placed right now pulses
        if f > 0 and f < 1 then rect(x, y, w, seg_h, { 1, 1, 1 }, 0.10 + 0.10 * math.sin(now * 8)) end
    end
    y = y + seg_h + 8 * S

    local percent = math.floor(clamp(info.progress, 0, 1) * 100 + 0.5) .. "%"
    local counts = ""
    if info.chunks_total and info.chunks_total > 0 then
        counts = "   -   " .. math.min(info.chunks_done or 0, info.chunks_total) .. " / " .. info.chunks_total .. " " .. tr("chunks")
    end
    text_c(percent .. counts, cx, y, 0.45 * S, T.muted)

    -- what went wrong while the mods loaded (reported by the engine, a mod or the recipe checks): a card with
    -- the latest few problems, each with a coloured chip naming where it came from. The game carries on.
    local tip_min_y = 0
    local probs = engine.get_load_problems and engine.get_load_problems() or {}
    if #probs > 0 then
        local pal = { { 0.88, 0.45, 0.20 }, { 0.30, 0.55, 0.90 }, { 0.62, 0.42, 0.85 }, { 0.25, 0.70, 0.60 }, { 0.85, 0.35, 0.45 } }
        local pw = clamp(W * 0.72, 200 * S, 460 * S)
        local px = math.floor(cx - pw / 2)
        local fs = 0.42 * S
        local row_h = text_h(fs) + 7 * S
        local head_h = text_h(0.5 * S) + 10 * S
        local shown = math.min(#probs, 3)
        local ph = head_h + shown * row_h + 5 * S
        local py = math.floor(y + text_h(0.45 * S) + 10 * S)
        rect(px, py, pw, ph, T.card, 0.86)
        rect(px, py, pw, S, { 1, 1, 1 }, 0.12)
        rect(px, py, 3 * S, ph, { 0.98, 0.72, 0.22 }, 0.95)
        rect(px + 3 * S, py + head_h - S, pw - 3 * S, S, { 1, 1, 1 }, 0.07)
        rect(px + 10 * S, py + 4 * S, 7 * S, 7 * S, { 0.98, 0.72, 0.22 }, 1)
        local head = #probs .. " " .. tr(#probs == 1 and "problem while loading the mods - the game carries on" or "problems while loading the mods - the game carries on")
        text(head, px + 22 * S, py + 4 * S, 0.5 * S, { 0.98, 0.82, 0.36 }, 1, false)
        local ry = py + head_h
        for i = #probs - shown + 1, #probs do
            local line = tostring(probs[i]):gsub("\n.*", "")
            local src, msg = line:match("^(.-): (.*)$")
            if not src or #src > 28 then src, msg = "mods", line end
            local h = 0
            for k = 1, (src:find(" ") or #src + 1) - 1 do h = (h * 31 + src:byte(k)) % 4294967296 end
            local col = pal[h % 5 + 1]
            local cw = text_w(src, fs) + 8 * S
            rect(px + 10 * S, ry + 2 * S, cw, row_h - 4 * S, col, 0.95)
            text(src, px + 14 * S, ry + 3.5 * S, fs, { 1, 1, 1 }, 1, false)
            local tx = px + 10 * S + cw + 8 * S
            local maxw = px + pw - 8 * S - tx
            while #msg > 8 and text_w(msg, fs) > maxw do msg = msg:sub(1, math.floor(#msg * 0.9) - 3) .. "..." end
            text(msg, tx, ry + 3.5 * S, fs, T.title, 1, false)
            ry = ry + row_h
        end
        tip_min_y = py + ph + 8 * S
    end

    -- the tip
    local list = (look and look.tips) or L.tips()
    if #list > 0 then
        local card_w = clamp(W * 0.62, 160 * S, 380 * S)
        local card_x = math.floor(cx - card_w / 2)
        local fs = 0.5 * S
        local elapsed_tip = now - (tip_start or now)
        local idx = (tip_offset + math.floor(elapsed_tip / TIP_SECONDS)) % #list + 1
        local phase = elapsed_tip % TIP_SECONDS
        local alpha = clamp(math.min(phase / 0.4, (TIP_SECONDS - phase) / 0.4), 0, 1)
        local body = wrap(expand(list[idx]), fs, card_w - 20 * S)
        local card_h = 14 * S + text_h(fs) + 6 * S + #body * (text_h(fs) + 3 * S) + 10 * S
        local card_y = math.max(math.floor(H * 0.76), math.floor(tip_min_y))
        rect(card_x, card_y, card_w, card_h, T.card, 0.78)
        rect(card_x, card_y, card_w, S, { 1, 1, 1 }, 0.12)
        rect(card_x, card_y, 3 * S, card_h, T.accent, 0.9)
        text(tr(look and look.tip_title or "DID YOU KNOW?"), card_x + 12 * S, card_y + 8 * S, 0.4 * S, T.accent, 0.95, false)
        local ty = card_y + 8 * S + text_h(0.4 * S) + 8 * S
        for _, line in ipairs(body) do
            text(line, card_x + 12 * S, ty, fs, T.title, alpha, false)
            ty = ty + text_h(fs) + 3 * S
        end
        -- which tip of how many (small dots)
        local dots_n = math.min(#list, 12)
        local dx = card_x + card_w - 8 * S - dots_n * 6 * S
        for i = 1, dots_n do
            local on = ((idx - 1) % dots_n) + 1 == i
            rect(dx + (i - 1) * 6 * S, card_y + 8 * S, 3 * S, 3 * S, T.muted, on and 0.95 or 0.25)
        end
    end

    -- the ground can't be loaded yet: say so, and how to leave
    if info.spawn_waiting then
        local warn = { 1.0, 0.8, 0.4 }
        text_c(tr("The ground where you are can't be loaded yet - still trying."), cx, H * 0.92 - 12 * S, 0.5 * S, warn)
        text_c(tr("Press Esc to go back to the menu."), cx, H * 0.92 + 2 * S, 0.5 * S, warn)
    end
end

print("[UI] loading.lua loaded")
