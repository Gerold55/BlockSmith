-- init.lua: entry point for the base mod.
-- The engine runs this file instead of loading the other scripts directly.
-- Load order is set here.

local modPath = g_CurrentModPath or "."

local function loadScript(name)
    if not name or type(name) ~= "string" then
        return false, "Invalid script name"
    end

    -- Security Check: Block path traversal sequences (".."),
    -- absolute paths, or Windows drive letters.
    if name:find("%.%.") or name:match("^/") or name:match("^[a-zA-Z]:") then
        print("[Security Warning] Path traversal attempt detected in loadScript: " .. name)
        return false, "Access denied: Unsafe path"
    end

    local fullPath = modPath .. "/" .. name
    local ok, err = pcall(dofile, fullPath)
    if not ok then
        -- Never fail silently: say which script broke and why
        print("[Mod] FAILED to load " .. fullPath .. ": " .. tostring(err))
        return false, err
    end
    print("[Mod] Loaded " .. fullPath)
    return true
end

loadScript("lang.lua")          -- language support (translations)
loadScript("narrator.lua")      -- narrator: text to speech for menus, chat and events
loadScript("keybinds.lua")      -- keybinds: controls game mods add to Settings > Controls
loadScript("controller.lua")  -- game controller: settings, button setup, pointer
loadScript("loading.lua")       -- the loading screen (world, progress bar, tips)
loadScript("main_menu.lua")    -- the title screen (the engine draws the panorama; this decides the rest)
loadScript("fog.lua")           -- fog settings
loadScript("chat.lua")          -- chat commands
loadScript("hud.lua")           -- HUD pieces servers and mods show: timers, scoreboards, titles...
loadScript("explosions.lua")    -- explosions: attach blasts to blocks and items
loadScript("portals.lua")       -- portals between dimensions
loadScript("signs.lua")         -- signs: standing and wall signs with text on both sides
loadScript("mirrors.lua")       -- mirrors: framed mirrors that reflect the room
loadScript("trees.lua")         -- trees: tree and sapling API (JSON tree definitions)
loadScript("advancements.lua")  -- advancements (achievements)
loadScript("mods_menu.lua")     -- mods menu
loadScript("texture_packs.lua") -- texture pack picker
loadScript("language_menu.lua")  -- language picker
loadScript("settings_menu.lua") -- settings (controls, video)
loadScript("world_select.lua")  -- world selection
loadScript("multiplayer.lua")  
loadScript("legacy_prompt.lua")   -- the question for older servers without encryption
loadScript("pause_menu.lua")  
loadScript("player_list.lua")  
loadScript("server_manager.lua")  
