-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
--
-- A game's own screens. The title screen, Settings and the other menus in this folder are the FALLBACK: they work for every game. A game can bring its
-- own look by putting Lua files in games/<game>/menu/ with the name of the screen they change:
--
--   main_menu.lua  settings_menu.lua  pause_menu.lua  world_select.lua  multiplayer.lua  mods_menu.lua  language_menu.lua  texture_packs.lua  loading.lua
--
-- The engine runs the file of the game that is selected (on the title screen) or being played, right AFTER this mod has set the screens up, so the file
-- can change a little (main_menu.add_button{...}, main_menu.theme.splash = {...}) or everything (replace render_main_menu / handle_main_menu_click,
-- render_settings / handle_settings_click ... or any main_menu.draw_* part). Pick another game on the title screen and the previous game's changes are
-- undone first, so each game starts from this mod's screens. A game without such files shows exactly these screens.
--
-- A game's file may change: the tables main_menu, settings_menu, pause_menu, loading, world_select, mods_menu, language_menu, texture_packs, multiplayer
-- (their fields, buttons and theme), and the global hooks render_* / handle_* / on_*_opened of these screens. Anything else it does stays (it is
-- not undone). `menu_skin_game` holds the game's folder name while its file runs. Errors are shown on the Mods screen's problem list and the
-- base screens go on working.

local TABLES = { "main_menu", "settings_menu", "pause_menu", "loading", "world_select", "mods_menu", "language_menu", "texture_packs", "multiplayer", "multiplayer_menu" }
local SCREENS = { "main_menu", "settings_menu", "pause_menu", "world_select", "multiplayer", "mods_menu", "language_menu", "texture_packs", "loading" }

local function is_hook(name)
    return type(name) == "string" and (name:match("^render_") or name:match("^handle_") or name:match("^on_.*_opened$") or name:match("^settings_")) and name ~= "render_hud"
end

local function copy(v, depth)
    if type(v) ~= "table" or depth <= 0 then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x, depth - 1) end
    return t
end

local snap

local function take()
    snap = { globals = {}, tables = {} }
    for k, v in pairs(_G) do
        if is_hook(k) and type(v) == "function" then snap.globals[k] = v end
    end
    for _, name in ipairs(TABLES) do
        local t = rawget(_G, name)
        if type(t) == "table" then snap.tables[name] = copy(t, 3) end
    end
end

-- put every screen back as this mod made it (the contents of each table, in place: the base files hold on to the same tables)
local function restore()
    if not snap then return end
    for k in pairs(_G) do
        if is_hook(k) and snap.globals[k] == nil and type(rawget(_G, k)) == "function" then _G[k] = nil end
    end
    for k, v in pairs(snap.globals) do if rawget(_G, k) ~= v then _G[k] = v end end
    for name, saved in pairs(snap.tables) do
        local t = rawget(_G, name)
        if type(t) ~= "table" then t = {}; _G[name] = t end
        for k in pairs(t) do if saved[k] == nil then t[k] = nil end end
        for k, v in pairs(saved) do t[k] = copy(v, 3) end
    end
end

-- the engine calls this when the game on the title screen changes, and when a session starts
function on_menu_game_changed(folder)
    if not (menu and menu.run_game_script) then return end
    if not snap then take() else restore() end
    menu_skin_game = folder
    for _, screen in ipairs(SCREENS) do
        local ok, why = menu.run_game_script(folder, screen)
        if ok == false then print("[Menu] " .. tostring(folder) .. "/menu/" .. screen .. ".lua: " .. tostring(why)) end
    end
end
