-- COPY of games/wastelands_survival/menu/main_menu.lua: this engine only loads mods/base before a world is
-- opened. Edit the original and copy it here again. Not needed if your engine runs a game's menu/ script.
-- WasteLands: Survival title screen and title music.
-- menu/ui/ holds the background and, as separate pictures, the logo, button panel, news box and footer.
-- This lays them out for any window shape and puts working, lit-up areas over the painted buttons.
-- It only takes over while WasteLands is the selected game: other games keep their own menu.
if rawget(_G, "ws_title_menu") or not (ui and ui.draw_image and render_main_menu) then return end
ws_title_menu = true

local GAME = "wastelands_survival"
local DISCORD_URL = ""            -- put your invite link here: https://discord.gg/...
local MUSIC_GAIN = 0.75

local root
for _, p in ipairs({ "games/" .. GAME .. "/menu/", "../../games/" .. GAME .. "/menu/" }) do
    if ui.get_image_size(p .. "ui/background.jpg") then root = p break end
end
if not root then print("[WasteLands] menu/ui/background.jpg not found: keeping the normal title screen") return end
local ART_W, ART_H = 2000, 1125
local TRACK = root .. "music/wasteland_theme.ogg"

local PATCH_NOTES = {
    "WasteLands: Survival, now on BlockSmith",
    "- Survival: health, food, water and radiation",
    "- Caves with stalactites, ruins and loot barrels",
    "- Barrels, pot furnace, water filter and dew barrel",
    "- Dust storms, acid rain, doors and fire",
    "- New title screen and theme music",
}

local notes, toast, toast_until = false, "", 0
local function say(s) toast, toast_until = s, (ui.get_time and ui.get_time() or 0) + 4 end

-- The base screen's own button with this id or label (skins adds itself this way)
local function base_button(id, label)
    for _, list in ipairs({ main_menu.buttons, main_menu.top_right }) do
        for _, b in ipairs(list or {}) do if b.id == id or b.label == label then return b end end
    end
end

local in_skins = false
local function new_survival()
    local name, err = engine.create_world("Wasteland", "", { game_mode = "survival" })
    if not name then say(tostring(err)) return end
    local ok, why = engine.play_world(name)
    if not ok then say(tostring(why)) end
end

-- Pictures and where they sit on a 2000 x 1125 screen. anchor: which window corner or edge they keep to
-- (x: 0 left, 1 right; y: 0 top, 0.5 middle, 1 bottom).
local PARTS = {
    logo    = { 60, 70, 920, 330, 0, 0.5 },
    panel   = { 172, 430, 508, 614, 0, 0.5 },
    patch   = { 1546, 34, 422, 186, 1, 0 },
    version = { 12, 1086, 422, 32, 0, 1 },
    engine  = { 1506, 1086, 154, 32, 1, 1 },
}
-- x, y, w, h on that same screen, and the picture each button is part of
local choosing = false            -- the "Change Game" list is open
local BUTTONS = {
    { "panel", 217, 486, 416, 90, new_survival },
    { "panel", 221, 590, 408, 52, function() engine.menu_action("play") end },
    { "panel", 221, 650, 408, 52, function() engine.menu_action("multiplayer") end },
    { "panel", 221, 710, 408, 52, function()
        local b = base_button("skins", "Skins")
        if b and type(b.action) == "function" then in_skins = true; b.action() else say("No skin screen in this build") end
    end },
    { "panel", 221, 770, 408, 52, function() engine.menu_action("settings") end },
    { "panel", 221, 830, 408, 52, function() engine.menu_action("mods") end },
    { "panel", 221, 890, 408, 52, function() choosing = true end },
    { "panel", 221, 950, 408, 52, function() engine.menu_action("quit") end },
    { "patch", 1590, 147, 122, 34, function()
        if DISCORD_URL ~= "" and engine.open_url then engine.open_url(DISCORD_URL) else say("No Discord link set yet") end
    end },
    { "patch", 1732, 147, 164, 34, function() notes = true end },
}

local function games()
    local list = menu and (menu.get_menu_games or menu.get_games)
    return list and list() or {}
end
local function pick_game(index, g)
    choosing = false
    if menu.select_game then menu.select_game(index) else menu.set_active_game(g.folder) end
end
-- the rows of the "Change Game" list: { x, y, w, h, game, index }
local function game_rows(W, H)
    local s = math.min(W / ART_W, H / ART_H)
    local list = games()
    local rh = math.min(78 * s, H * 0.72 / math.max(1, #list))
    local w = 760 * s
    local x, y = (W - w) / 2, (H - rh * #list) / 2 + 30 * s
    local rows = {}
    for i, g in ipairs(list) do rows[i] = { x = x, y = y + (i - 1) * rh, w = w, h = rh - 8 * s, game = g, index = i } end
    return rows, s
end
local function inside(mx, my, r) return mx and mx >= r.x and mx < r.x + r.w and my >= r.y and my < r.y + r.h end

-- where a point of the 2000 x 1125 layout lands, for the picture it belongs to
local function place(part, x, y, W, H)
    local s = math.min(W / ART_W, H / ART_H)
    local a = PARTS[part]
    return math.floor(x * s + (W - ART_W * s) * a[5] + 0.5), math.floor(y * s + (H - ART_H * s) * a[6] + 0.5), s
end
local function area(b, W, H)
    local x, y, s = place(b[1], b[2], b[3], W, H)
    return x, y, b[4] * s, b[5] * s
end
local function over(mx, my, b, W, H)
    local x, y, w, h = area(b, W, H)
    return mx and mx >= x and mx < x + w and my >= y and my < y + h
end
local function line(text, x, y, cap, r, g, b)
    local sc = cap / math.max(0.01, ui.text_height(1))
    ui.draw_text(text, x + 2, y + 2, sc, 0, 0, 0, 0.8)
    ui.draw_text(text, x, y, sc, r, g, b, 1)
end

local function selected() return not (menu and menu.get_active_game) or menu.get_active_game() == GAME end

local function music()
    if not (sound and sound.play_music) then return end
    if selected() and not (engine.is_in_game and engine.is_in_game()) then
        if sound.get_music() ~= TRACK then sound.play_music(TRACK, { fade = 3, loop = true, gain = MUSIC_GAIN }) end
    elseif sound.get_music() == TRACK then
        sound.stop_music(2)
    end
end

local function draw(W, H)
    local s = math.min(W / ART_W, H / ART_H)
    -- the background fills the window, cropping whichever way it has to
    local cover = math.max(W / ART_W, H / ART_H)
    ui.draw_image(root .. "ui/background.jpg", (W - ART_W * cover) / 2, (H - ART_H * cover) / 2, ART_W * cover, ART_H * cover)
    for _, name in ipairs({ "logo", "panel", "patch", "version", "engine" }) do
        local a = PARTS[name]
        local x, y = place(name, a[1], a[2], W, H)
        ui.draw_image(root .. "ui/" .. name .. ".png", x, y, a[3] * s, a[4] * s)
    end
    local mx, my = ui.get_mouse()
    if choosing then
        local rows, k = game_rows(W, H)
        ui.draw_rect(0, 0, W, H, 0, 0, 0, 0.6)
        if rows[1] then
            local x, y, w = rows[1].x - 30 * k, rows[1].y - 90 * k, rows[1].w + 60 * k
            local h = rows[#rows].y + rows[#rows].h - y + 70 * k
            ui.draw_rect(x - 4, y - 4, w + 8, h + 8, 0.45, 0.28, 0.16, 1)
            ui.draw_rect(x, y, w, h, 0.11, 0.10, 0.09, 0.98)
            line("CHANGE GAME", rows[1].x, y + 26 * k, 34 * k, 1, 0.75, 0.4)
            line("Click outside the list to close", rows[1].x, y + h - 45 * k, 20 * k, 0.65, 0.6, 0.55)
        end
        for _, r in ipairs(rows) do
            local hover, current = inside(mx, my, r), r.game.folder == GAME
            ui.draw_rect(r.x, r.y, r.w, r.h, hover and 0.45 or 0.26, hover and 0.27 or 0.24, hover and 0.14 or 0.22, 1)
            if current then ui.draw_rect(r.x, r.y, 6 * k, r.h, 1.0, 0.62, 0.2, 1) end
            line((r.game.title or r.game.folder) .. (current and "  (current)" or ""), r.x + 26 * k, r.y + (r.h + 26 * k) / 2, 26 * k, 0.96, 0.9, 0.8)
            if hover and ui.set_cursor then ui.set_cursor("hand") end
        end
    elseif not notes then
        for _, b in ipairs(BUTTONS) do
            if over(mx, my, b, W, H) then
                local x, y, w, h = area(b, W, H)
                local t = math.max(2, math.floor(3 * s))
                ui.draw_rect(x, y, w, h, 1.0, 0.62, 0.2, 0.16)
                ui.draw_rect(x, y, w, t, 1.0, 0.62, 0.2, 1); ui.draw_rect(x, y + h - t, w, t, 1.0, 0.62, 0.2, 1)
                ui.draw_rect(x, y, t, h, 1.0, 0.62, 0.2, 1); ui.draw_rect(x + w - t, y, t, h, 1.0, 0.62, 0.2, 1)
                if ui.set_cursor then ui.set_cursor("hand") end
            end
        end
    else
        ui.draw_rect(0, 0, W, H, 0, 0, 0, 0.6)
        local w, h = 900 * s, 440 * s
        local x, y = (W - w) / 2, (H - h) / 2
        ui.draw_rect(x - 4, y - 4, w + 8, h + 8, 0.45, 0.28, 0.16, 1)
        ui.draw_rect(x, y, w, h, 0.11, 0.10, 0.09, 0.98)
        for i, text in ipairs(PATCH_NOTES) do
            line(text, x + 40 * s, y + (20 + i * 54) * s, (i == 1 and 30 or 24) * s, 1, i == 1 and 0.75 or 0.93, i == 1 and 0.4 or 0.85)
        end
        line("Click anywhere to close", x + 40 * s, y + h - 24 * s, 20 * s, 0.65, 0.6, 0.55)
    end
    if (ui.get_time and ui.get_time() or 0) < toast_until then
        line(toast, 720 * s, H - 65 * s, 30 * s, 1, 0.8, 0.45)
    end
end

-- while the skin screen is up the base menu isn't drawn: watch for it coming back
local base_drew = false
local base_buttons = main_menu.draw_buttons
function main_menu.draw_buttons(...) base_drew = true; return base_buttons(...) end

local previous_render, previous_click = render_main_menu, handle_main_menu_click
function render_main_menu(W, H)
    music()
    if not selected() then return previous_render(W, H) end
    if in_skins then
        base_drew = false
        previous_render(W, H)
        if not base_drew then return end
        in_skins = false
    end
    draw(W, H)
end

function handle_main_menu_click(mx, my, W, H)
    if not selected() or in_skins then return previous_click(mx, my, W, H) end
    if notes then notes = false return true end
    if choosing then
        for _, r in ipairs((game_rows(W, H))) do
            if inside(mx, my, r) then pick_game(r.index, r.game) return true end
        end
        choosing = false
        return true
    end
    for _, b in ipairs(BUTTONS) do
        if over(mx, my, b, W, H) then
            if sound and sound.play then sound.play(root .. "ui/click.ogg", { group = "ui" }) end
            b[6]()
            return true
        end
    end
    return true
end

-- the world's own sounds take over in game
if events and events.on then events.on("update", music) end
local previous_changed = on_menu_game_changed
function on_menu_game_changed(folder, ...)
    if folder ~= GAME and sound and sound.get_music and sound.get_music() == TRACK then sound.stop_music(1) end
    if previous_changed then return previous_changed(folder, ...) end
end
