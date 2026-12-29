-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- The skin screen: title screen > "Skins", and Game Menu (Esc) > "Skins...". A list of the skins in the skins folder on the left, a preview of the one you point at on the
-- right (the player model in 3D, turning; drag with the mouse to turn it yourself; the flat front view when the game has no 3D preview),
-- buttons to wear it or go back to the game's own skin.
-- Add skins by dropping a .png on the window (or /skin import <path>): see skins.lua and docs/guides/skins.md.
if not (ui and ui.draw_rect and engine.list_skins) then return end
local open, sel, scroll = false, nil, 0
local yaw, last_mx, spin_t = 20, nil, 0
local dragging = false
local names, last_scan = {}, -100
-- On the title screen only the menus are loaded, so the game's player model isn't there yet: load it from the active game's player mod.
-- It follows the game picked on the title screen: a model loaded for one game is dropped when another is picked (it used to stay).
-- In a running game g_PlayerModel is the game's own and is never touched.
local loaded_for, ours                 -- the game whose model WE put in g_PlayerModel, and that model (nil: it is the game's own, or none)
local tried_for
local function player_mods(game)       -- mod folders that may hold the player model: "player" first, then any with "player" in the name
    local list, seen = {}, {}
    local function add(id) if id and not seen[id] then seen[id] = true; list[#list + 1] = id end end
    add("player")
    if engine.list_mods_for_game then
        local ok, mods = pcall(engine.list_mods_for_game, game)
        if ok and type(mods) == "table" then
            for _, m in ipairs(mods) do if type(m) == "table" and type(m.id) == "string" and m.id:find("player", 1, true) then add(m.id) end end
        end
    end
    return list
end
local function ensure_model()
    local game = menu and menu.get_active_game and menu.get_active_game() or "craft_and_ruin"
    if loaded_for and g_PlayerModel ~= ours then loaded_for, ours = nil, nil end   -- a game put its own model there since
    if g_PlayerModel and not loaded_for then return end                    -- the running game's own model
    if loaded_for and loaded_for ~= game then g_PlayerModel, g_PlayerSkinPath, loaded_for, ours, tried_for = nil, nil, nil, nil, nil end
    if g_PlayerModel or tried_for == game then return end
    tried_for = game
    for _, mod in ipairs(player_mods(game)) do
        local root = "games/" .. game .. "/mods/" .. mod .. "/"
        for _, up in ipairs({ "", "../", "../../" }) do
            for _, f in ipairs({ "player_model.json", "player.geo.json", "player.json" }) do
                local ok, m = pcall(engine.load_model, up .. root .. "models/" .. f, up .. root .. "textures/player.png")
                if ok and m and (not m.is_loaded or m:is_loaded()) then g_PlayerModel = m; ours = m; g_PlayerSkinPath = up .. root .. "textures/player.png"; loaded_for = game; return end
            end
        end
    end
end
local function rescan(force)
    local now = ui.get_time and ui.get_time() or 0
    if force or now - last_scan > 1 then names = engine.list_skins(); last_scan = now end
end
local function rect(x, y, w, h, r, g, b, a) if w > 0 and h > 0 then ui.draw_rect(x, y, w, h, r, g, b, a or 1) end end
local function inside(mx, my, x, y, w, h) return mx >= x and mx < x + w and my >= y and my < y + h end
local function text(str, x, y, s, r, g, b) ui.draw_text(str, x, y + (ui.text_height and ui.text_height(s) or 0), s, r or 1, g or 1, b or 1, 1) end   -- (y = the top of the text)

-- one part of the skin picture, drawn at (x, y) w x h: the rectangle (sx, sy, sw, sh) in 64 x 64 skin pixels
local function part(path, iw, ih, x, y, w, h, sx, sy, sw, sh)
    local k = iw / 64
    ui.draw_image(path, x, y, w, h, sx * k / iw, sy * k / ih, (sx + sw) * k / iw, (sy + sh) * k / ih)
end
local function figure(path, x, y, u)       -- the front of a player, u screen pixels per skin pixel, 16 wide, 32 tall
    local iw, ih = 64, 64
    if ui.get_image_size then local w, h = ui.get_image_size(path); if w and w > 0 then iw, ih = w, h end end
    part(path, iw, ih, x + 4 * u, y,        8 * u, 8 * u,  8, 8, 8, 8)                -- head
    part(path, iw, ih, x + 4 * u, y + 8 * u, 8 * u, 12 * u, 20, 20, 8, 12)            -- body
    part(path, iw, ih, x,         y + 8 * u, 4 * u, 12 * u, 44, 20, 4, 12)            -- right arm (on the left of the picture)
    part(path, iw, ih, x + 12 * u, y + 8 * u, 4 * u, 12 * u, 36, 52, 4, 12)           -- left arm (the 1.8 layout; plain skins repeat the right)
    part(path, iw, ih, x + 4 * u, y + 20 * u, 4 * u, 12 * u, 4, 20, 4, 12)            -- legs
    part(path, iw, ih, x + 8 * u, y + 20 * u, 4 * u, 12 * u, 20, 52, 4, 12)
    part(path, iw, ih, x + 4 * u, y,        8 * u, 8 * u,  40, 8, 8, 8)               -- hat layer over the head
end

local function layout(W, H)
    local S = math.max(1, math.min(4, math.floor(math.min(W / 480, H / 360) * 2) / 2))
    local pw, ph = 330 * S, 232 * S
    local x, y = math.floor((W - pw) / 2), math.floor((H - ph) / 2)
    local L = { S = S, x = x, y = y, w = pw, h = ph, rowh = 18 * S, list = { x = x + 8 * S, y = y + 28 * S, w = 140 * S, h = 150 * S } }
    L.rows = math.floor(L.list.h / L.rowh)
    L.prev = { x = x + 156 * S, y = y + 28 * S, w = 166 * S, h = 150 * S }
    local by, bw, bh = y + ph - 30 * S, 100 * S, 20 * S
    L.buttons = {
        { id = "use",   label = "Wear", x = x + 8 * S,  y = by, w = bw, h = bh },
        { id = "reset", label = "Game's skin",    x = x + 114 * S, y = by, w = bw, h = bh },
        { id = "back",  label = "Back",           x = x + 220 * S, y = by, w = 102 * S, h = bh },
        { id = "browse", label = "Browse files...", x = x + 8 * S, y = y + 180 * S, w = 140 * S, h = 18 * S },
    }
    return L
end

-- ---- tabs: Character (when there is more than one), Skins, and one for each kind of accessory add-ons brought ----
local tab = "skins"
local title_game                  -- the game whose cosmetics are loaded for the title screen
local function in_world() return engine.is_in_game and engine.is_in_game() end
local function load_cosmetics()
    if not wardrobe or in_world() then title_game = nil return end
    local game = menu and menu.get_active_game and menu.get_active_game() or "craft_and_ruin"
    if title_game ~= game then title_game = game; wardrobe.load_title(game) end
end
local function tabs()
    local t = {}
    if wardrobe and #wardrobe.models() > 0 then t[#t + 1] = { id = "model", label = "Character" } end
    t[#t + 1] = { id = "skins", label = "Skins" }
    local slots = {}
    for slot in pairs(accessories and accessories.menu_slots() or {}) do slots[#slots + 1] = slot end
    table.sort(slots)
    for _, slot in ipairs(slots) do
        t[#t + 1] = { id = "acc", slot = slot, label = slot:sub(1, 1):upper() .. slot:sub(2):gsub("_", " ") }
    end
    return t
end
local function tab_key(t) return t.slot and ("acc:" .. t.slot) or t.id end
local function current_tab()
    local all = tabs()
    for _, t in ipairs(all) do if tab_key(t) == tab then return t end end
    for _, t in ipairs(all) do if t.id == "skins" then tab = "skins"; return t end end
end
-- the rows of a tab: { id = what to pick (false = none), label }
local function rows()
    local t = current_tab()
    local out = {}
    if t.id == "skins" then
        for _, n in ipairs(names) do out[#out + 1] = { id = n, label = n } end
    elseif t.id == "model" then
        local d = wardrobe.default()
        out[1] = { id = false, label = d and d.label or "The game's own" }
        for _, m in ipairs(wardrobe.models()) do out[#out + 1] = { id = m.name, label = m.label } end
    else
        out[1] = { id = false, label = "None" }
        for _, n in ipairs(accessories.menu_slots()[t.slot] or {}) do out[#out + 1] = { id = n, label = accessories.get(n).label } end
    end
    return out
end
local function worn_now(t)        -- what is picked already
    if t.id == "skins" then local c = engine.get_skin(); return c ~= "" and c or nil end
    if t.id == "model" then return wardrobe.chosen() or false end
    return accessories.picked(t.slot) or false
end
-- the figure as it would look: what is picked, with the row pointed at (or selected) in its place
local function outfit(t, show)
    local m = wardrobe and wardrobe.chosen()
    if t.id == "model" and show ~= nil then m = show or nil end
    local d = m and wardrobe.get(m) or (wardrobe and wardrobe.default())
    local extra = {}
    for slot in pairs(accessories and accessories.menu_slots() or {}) do extra[slot] = accessories.picked(slot) end
    if t.id == "acc" and show ~= nil then extra[t.slot] = show or nil end
    return d, extra
end

local note   -- one line under the list: what the last "Browse files..." did
local function skin_path(name) return "skins/" .. name .. ".png" end

local function render(W, H)
    load_cosmetics()
    rescan(false)
    local L = layout(W, H)
    local mx, my, left_down = ui.get_mouse()
    rect(0, 0, W, H, 0, 0, 0, 0.6)
    rect(L.x, L.y, L.w, L.h, 0.1, 0.1, 0.12, 0.95)
    local t = current_tab()
    local tx = L.x + 8 * L.S
    for _, one in ipairs(tabs()) do
        local tw = ui.text_width(one.label, 0.42 * L.S) + 10 * L.S
        local on = tab_key(one) == tab
        rect(tx, L.y + 6 * L.S, tw, 16 * L.S, on and 0.35 or 0.22, on and 0.4 or 0.22, on and 0.7 or 0.26, 1)
        text(one.label, tx + 5 * L.S, L.y + 10 * L.S, 0.42 * L.S, 1, 1, 1)
        tx = tx + tw + 3 * L.S
    end
    local list = rows()
    local cur = worn_now(t)
    local sc = ui.get_scroll and ui.get_scroll() or 0
    if sc ~= 0 and inside(mx, my, L.list.x, L.list.y, L.list.w, L.list.h) then scroll = scroll - (sc > 0 and 1 or -1) end
    scroll = math.max(0, math.min(math.max(0, #list - L.rows), scroll))
    rect(L.list.x, L.list.y, L.list.w, L.list.h, 0, 0, 0, 0.45)
    local hover
    for i = 1, L.rows do
        local row = list[scroll + i]
        if not row then break end
        local n = row.id
        local ry = L.list.y + (i - 1) * L.rowh
        if inside(mx, my, L.list.x, ry, L.list.w, L.rowh) then hover = n end
        if n == sel then rect(L.list.x, ry, L.list.w, L.rowh, 0.35, 0.4, 0.7, 0.8)
        elseif n == hover then rect(L.list.x, ry, L.list.w, L.rowh, 1, 1, 1, 0.15) end
        text((n == cur and "> " or "") .. row.label, L.list.x + 4 * L.S, ry + 4 * L.S, 0.45 * L.S, n == cur and 1 or 0.9, n == cur and 1 or 0.9, n == cur and 0.6 or 0.9)
    end
    if t.id == "skins" and #names == 0 then
        text("No skins yet.", L.list.x + 4 * L.S, L.list.y + 6 * L.S, 0.42 * L.S, 0.8, 0.8, 0.8)
        text("Use Browse files, or drop", L.list.x + 4 * L.S, L.list.y + 22 * L.S, 0.4 * L.S, 0.7, 0.7, 0.7)
        text("a .png on the window.", L.list.x + 4 * L.S, L.list.y + 32 * L.S, 0.4 * L.S, 0.7, 0.7, 0.7)
    end
    -- the preview: the one you point at, else the one picked in the list, else the one you wear
    local show = hover
    if show == nil then show = sel end
    if show == nil then show = cur end
    local body, extra = outfit(t, show)
    local skin = t.id == "skins" and show or (engine.get_skin() ~= "" and engine.get_skin() or nil)
    rect(L.prev.x, L.prev.y, L.prev.w, L.prev.h, 0.2, 0.22, 0.28, 1)
    -- (nothing picked and nothing worn: the game's own skin, drawn with skin "" = the model's own picture)
    do
        -- (the button state from ui.get_mouse works with every renderer; ui.is_mouse_down does not under Vulkan)
        dragging = (left_down == true) and (dragging or inside(mx, my, L.prev.x, L.prev.y, L.prev.w, L.prev.h))
        local drag = dragging
        local now = ui.get_time()
        if drag and last_mx then yaw = yaw + (mx - last_mx) * 0.8 / L.S * 2 elseif not drag then yaw = yaw + (now - spin_t) * 35 end
        last_mx = drag and mx or nil; spin_t = now
        ensure_model()
        local look = { model = body and body.model or nil, height = body and body.height or nil, accessories = extra }
        if body and body.on_preview and body.model then body.on_preview(body.model, skin or "")
        elseif body and body.on_preview and g_PlayerModel then body.on_preview(g_PlayerModel, skin or "") end
        if not (ui.draw_player_preview and ui.draw_player_preview(L.prev.x, L.prev.y, L.prev.w, L.prev.h, yaw, skin or "", look)) then
            if skin then
                local u = math.max(1, math.floor(L.prev.h / 36 / L.S)) * L.S
                local fx = L.prev.x + math.floor((L.prev.w - 16 * u) / 2)
                figure(skin_path(skin), fx, L.prev.y + math.floor((L.prev.h - 32 * u) / 2), u)
            end
        end
        local caption = body and body.label or "The game's own"
        if body and body.user_skins == false then caption = caption .. " (keeps its own skin)"
        elseif skin then caption = caption .. " - " .. skin end
        text(caption, L.prev.x + 4 * L.S, L.prev.y + 4 * L.S, 0.42 * L.S, 1, 1, 1)
    end
    for _, b in ipairs(L.buttons) do
        if t.id ~= "skins" and (b.id == "browse" or b.id == "reset") then goto continue end
        local off = (b.id == "use" and sel == nil)
        local hv = inside(mx, my, b.x, b.y, b.w, b.h) and not off
        if not (ui.draw_button and ui.draw_button(b.x, b.y, b.w, b.h, off and "disabled" or (hv and "hover" or "normal"))) then
            rect(b.x, b.y, b.w, b.h, off and 0.27 or (hv and 0.5 or 0.44), off and 0.27 or (hv and 0.55 or 0.44), off and 0.27 or (hv and 0.78 or 0.44))
        end
        text(b.label, b.x + (b.w - ui.text_width(b.label, 0.42 * L.S)) / 2, b.y + (b.h - ui.text_height(0.42 * L.S)) / 2 - ui.text_height(0.42 * L.S) * 0.0, 0.42 * L.S, off and 0.6 or 1, off and 0.6 or 1, off and 0.6 or 1)
        ::continue::
    end
    if t.id ~= "skins" then return end
    if note then
        local sz, max_w = 0.36 * L.S, L.prev.w
        local line1, rest = note, ""
        while ui.text_width(line1, sz) > max_w and #line1 > 4 do
            local cut = line1:sub(1, #line1 - 1):match("^(.*)%s+%S*$") or line1:sub(1, #line1 - 1)
            rest = line1:sub(#cut + 1):gsub("^%s+", "") .. (rest ~= "" and " " or "") .. rest
            line1 = cut
        end
        text(line1, L.x + 156 * L.S, L.y + 183 * L.S, sz, 1, 0.8, 0.5)
        if rest ~= "" then text(rest:sub(1, 70), L.x + 156 * L.S, L.y + 183 * L.S + ui.text_height(sz) + 2 * L.S, sz, 1, 0.8, 0.5) end
    else text("or drop a .png on the window", L.x + 156 * L.S, L.y + 185 * L.S, 0.36 * L.S, 0.7, 0.7, 0.7) end
end

local function click(mx, my, W, H)
    local L = layout(W, H)
    local tx = L.x + 8 * L.S
    for _, one in ipairs(tabs()) do
        local tw = ui.text_width(one.label, 0.42 * L.S) + 10 * L.S
        if inside(mx, my, tx, L.y + 6 * L.S, tw, 16 * L.S) then tab = tab_key(one); sel, scroll, note = nil, 0, nil return true end
        tx = tx + tw + 3 * L.S
    end
    local t, list = current_tab(), rows()
    for i = 1, L.rows do
        local row = list[scroll + i]
        if row and inside(mx, my, L.list.x, L.list.y + (i - 1) * L.rowh, L.list.w, L.rowh) then sel = row.id; return true end
    end
    for _, b in ipairs(L.buttons) do
        if inside(mx, my, b.x, b.y, b.w, b.h) then
            if t.id ~= "skins" and (b.id == "browse" or b.id == "reset") then return true end
            if b.id == "use" and sel ~= nil then
                if t.id == "skins" then engine.set_skin(sel)
                elseif t.id == "model" then wardrobe.choose_model(sel or nil)
                else accessories.pick(t.slot, sel or nil) end
            elseif b.id == "reset" then engine.set_skin(nil); sel = nil
            elseif b.id == "browse" then
                -- The system's own Open window (engine.pick_file): the chosen PNG is copied into skins/ and picked in the list
                if not engine.pick_file then
                    note = "This game build has no file window yet - drop a .png on the window"
                    print("[Skins] engine.pick_file is missing: the engine needs the FileDialog.h update (docs: APPLY_FORMS.md)")
                else
                    local ok, path, why = pcall(engine.pick_file, "Choose a skin", "PNG pictures", "png")
                    if not ok then note = "File window failed: " .. tostring(path); print("[Skins] pick_file: " .. tostring(path))
                    elseif path then
                        local name, err = engine.import_skin(path)
                        if name then rescan(true); sel = name; note = "Added " .. name
                        else note = tostring(err or "could not add that file"); print("[Skins] import " .. tostring(path) .. ": " .. note) end
                    elseif why and why ~= "" then note = why end
                end
            elseif b.id == "back" then open = false end
            return true
        end
    end
    return true
end

-- hook into the menus: wrap their functions once they exist (the title screen's and the game menu's), and add the buttons
local function opener() open = true; sel = nil; scroll = 0; note = nil; rescan(true); title_game = nil; load_cosmetics() end
local installed_pause, installed_title = false, false
local function install()
    if not installed_pause and render_pause_menu and handle_pause_click and pause_menu and pause_menu.add_button then
        installed_pause = true
        local r0, c0 = render_pause_menu, handle_pause_click
        function render_pause_menu(W, H) if open then render(W, H) else r0(W, H) end end
        function handle_pause_click(mx, my, W, H) if open then return click(mx, my, W, H) end return c0(mx, my, W, H) end
        pause_menu.add_button({ label = "Skins...", action = opener })
    end
    if not installed_title and render_main_menu and handle_main_menu_click and main_menu and main_menu.add_button then
        installed_title = true
        local r0, c0 = render_main_menu, handle_main_menu_click
        function render_main_menu(W, H) if open then render(W, H) else r0(W, H) end end
        function handle_main_menu_click(mx, my, W, H) if open then return click(mx, my, W, H) end return c0(mx, my, W, H) end
        main_menu.add_button({ id = "skins", label = "Skins", action = opener, before = "settings" })
    end
end
install()
events.on("update", function()
    install()
    if open and engine.is_paused and not engine.is_paused() and engine.is_in_game and engine.is_in_game() then open = false end
end)
