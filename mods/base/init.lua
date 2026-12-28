-- init.lua: entry point for the base mod.
-- The engine runs this file instead of loading the other scripts directly.
-- Load order is set here.
--
-- READING GUIDE FOR MODDERS
--   The base mod is the part of BlockSmith that is written in Lua instead of C++. It has two halves:
--     1. LIBRARIES (lualib/*.lua, loaded with require): data and logic with no screens. They become globals here,
--        so every other mod can call `recipes.register(...)`, `events.on(...)`, `physics.body.create(...)` without
--        requiring anything itself. Each has a guide in docs/guides/ and a chapter in docs/MODDING.md (N1-N16).
--     2. SCREENS AND SYSTEMS (mods/base/*.lua, loaded with loadScript): the menus, chat, HUD, loading screen,
--        explosions, ranged weapons... They use the libraries and can be changed or replaced by another mod.
--   ORDER MATTERS: a library must be loaded before the script that uses it, and a later script may wrap (chain) a
--   hook an earlier one set. If you add a script, put it after everything it depends on.
--   A failing script is printed as "[Mod] FAILED to load ..." and the rest still load, so read the log first.
--   Porting a Luanti mod? The optional mod mods/luanti_compat (off unless you enable it) adds the core/minetest names; the engine itself has no Luanti layer.

-- The folder this mod was loaded from (the engine sets g_CurrentModPath before running init.lua).
local modPath = g_CurrentModPath or "."

-- Run another file of this mod. Returns true, or false + the reason. A broken file is reported, not fatal.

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

-- ---- Libraries (lualib/): each line makes one global. The comment says what it is for. ----
registry = require("registry")   -- registries, ids, mod info (also the global `mods`): lualib/registry.lua
tags = require("tags")                  -- named sets of things: #logs, #tool/pickaxe, group:wood (lualib/tags.lua)
recipes = require("recipes")              -- every recipe, Lua or JSON, with ids; crafting screens ask it (lualib/recipes.lua)
loot = require("loot")                    -- what blocks, mobs and chests drop: tables, chances, tool/enchant conditions (lualib/loot.lua)
events = require("events")                  -- listen to what happens: events.on("block_broken", function(e) ... end) (lualib/events.lua)
itemdata = require("itemdata")              -- names, lore and your own numbers on one item: itemdata.with_name(meta, "Excalibur") (lualib/itemdata.lua)
effects = require("effects")                -- status effects: effects.apply("Alex", "speed", { duration = 30, level = 2 }) (lualib/effects.lua)
experience = require("experience")          -- experience points, levels, orbs, the bar (opt-in: experience.enable{}) (lualib/experience.lua)
criticals = require("criticals")            -- harder hits while falling (opt-in: criticals.enable{}) (lualib/criticals.lua)
biomes = require("biomes")                  -- what biomes exist and what they are like: climate, tags (lualib/biomes.lua)
particles_ext = require("particles_ext")    -- named particle types + particles from the server: particles.register / emit (lualib/particles_ext.lua)
sounds = require("sounds")                  -- named sound events for the players who should hear them: sounds.register / play (lualib/sounds.lua)
ambient_fx = require("ambient_fx")          -- blocks that smoke, flicker, pop for every player: ambient_fx.register (lualib/ambient_fx.lua)
capabilities = require("capabilities")    -- items / energy / fluids any mod can offer and use, changeable on the fly: capabilities.provide / get (lualib/capabilities.lua)
world_fluids = require("world_fluids")        -- the water/lava in the world as the fluid capability: world_fluids.at / scoop / pour (lualib/world_fluids.lua)
accessories = require("accessories")        -- hats, visible backpacks, capes on the player model, seen by everyone: accessories.register / wear / bind (lualib/accessories.lua)
items = require("items")                    -- items as data: food, armour, tooltips in one table, in the registry (lualib/items.lua)
players = require("players")                  -- player objects: players.get(name), e.who in events (lualib/players.lua)
setblock = require("setblock")                  -- engine.set_block(x, y, z, name, { update = false }): a silent edit (lualib/setblock.lua)
clock = require("clock")                    -- the engine's own clock: real and game time, stopwatches, after/every timers, cooldowns (lualib/clock.lua)
physics = require("physics")                -- free physical bodies for mods: physics.body.create / physics.move (lualib/physics.lua)
structures = require("structures")          -- buildings, ruins, villages: templates + where they generate (lualib/structures.lua)
require("entity_ext")                     -- self.data (saved), self:set_scale / set_rotation for every mob (lualib/entity_ext.lua)
projectiles = require("projectiles")      -- arrows, fireballs: projectiles.register / shoot (lualib/projectiles.lua)
breeding = require("breeding")            -- feed two animals, a baby appears (lualib/breeding.lua)
riding = require("riding")                -- sit on a mob and steer it, also joined players (lualib/riding.lua)
difficulty = require("difficulty")           -- Peaceful / Easy / Normal / Hard (opt-in: difficulty.enable{}) (lualib/difficulty.lua)
vitals = require("vitals")                   -- health, food, saturation, extra hearts and their bars for a game's survival rules (lualib/vitals.lua)
wardrobe = require("wardrobe")            -- characters, hats and capes picked on the Skins screen (lualib/wardrobe.lua)
mob_trail = require("mob_trail")          -- necks and tails that follow a mob's turns (lualib/mob_trail.lua)
nav = require("navigation")               -- flying and swimming helpers: nav.fly_to, nav.swim_to, nav.wander_air/water (lualib/navigation.lua)
pinv = require("pinv")                -- the player's inventory kept by the server (opt-in: pinv.enable()) (lualib/pinv.lua)
assembly_persist = require("assembly_persist"); assembly_persist.enable()   -- assemblies survive restarts (lualib/assembly_persist.lua)
pstats = require("pstats")            -- a player's hunger kept by the server (opt-in: pstats.enable()) (lualib/pstats.lua)
attributes = require("attributes")      -- numbers many mods change together: speed, max_health, reach; modifiers per source (lualib/attributes.lua)
protection = require("protection")      -- who may change what, where: claimed areas, flags, rules (lualib/protection.lua)
schematics = require("schematics")      -- copy part of the world as data, turn it, put it down elsewhere: schematics.capture / place (lualib/schematics.lua)
worldedit = require("worldedit")          -- build tools: //set //copy //paste //undo and a Lua API (lualib/worldedit.lua)

-- ---- Screens and systems (mods/base/): order matters, see the guide at the top. ----
loadScript("product.lua")       -- single-game builds: which menu buttons are there
loadScript("lang.lua")          -- language support (translations)
loadScript("narrator.lua")      -- narrator: text to speech for menus, chat and events
loadScript("keybinds.lua")      -- keybinds: controls game mods add to Settings > Controls
loadScript("controller.lua")  -- game controller: settings, button setup, pointer
loadScript("loading.lua")       -- the loading screen (world, progress bar, tips)
loadScript("main_menu.lua")    -- the title screen (the engine draws the panorama; this decides the rest)
loadScript("fog.lua")           -- fog settings
loadScript("clouds.lua")        -- cloud looks (clouds.register_look)
loadScript("player_params.lua")  -- player movement numbers (engine.set_player_params)
loadScript("sunshafts.lua")   -- sun shaft look (sky.set_sun_shafts{...})
loadScript("lightwells.lua")   -- light-well look (sky.set_light_wells{...}; volumetric shafts from ceiling lenses)
loadScript("bloom.lua")       -- bloom look (sky.set_bloom{...})
loadScript("chat.lua")          -- chat commands
loadScript("hud.lua")           -- HUD pieces servers and mods show: timers, scoreboards, titles...
loadScript("forms.lua")         -- declarative forms: screens described as data, opened by the server (forms.open)
loadScript("explosions.lua")    -- explosions: attach blasts to blocks and items
loadScript("ranged.lua")        -- throwing, bows and arrows, fishing rods (on the physics bodies)
loadScript("portals.lua")       -- portals between dimensions
loadScript("signs.lua")         -- signs: standing and wall signs with text on both sides
loadScript("mirrors.lua")       -- mirrors: framed mirrors that reflect the room
loadScript("trees.lua")         -- trees: tree and sapling API (JSON tree definitions)
loadScript("advancements.lua")  -- advancements (achievements)
loadScript("mods_menu.lua")     -- mods menu
loadScript("mod_install.lua")    -- Online content + installing packages (title screen and Mods screen)
loadScript("texture_packs.lua") -- texture pack picker
loadScript("language_menu.lua")  -- language picker
loadScript("skin_menu.lua")      -- skin screen: title screen "Skins" and Game Menu "Skins..." (3D preview)
loadScript("settings_menu.lua") -- settings (controls, video)
loadScript("world_select.lua")  -- world selection
loadScript("multiplayer.lua")     -- the server list, direct connect, joining
loadScript("legacy_prompt.lua")   -- the question for older servers without encryption
loadScript("pause_menu.lua")       -- the Esc menu in a world
loadScript("player_list.lua")      -- the Tab list of players
loadScript("server_manager.lua")   -- starting and managing a hosted server from the menu
loadScript("menu_games.lua")      -- a game's own title / settings screens on top of these (games/<game>/menu/*.lua)

-- ---- Built-in chat commands. They show the two ways to add a command: ----
--   (a) chain the old global hook `on_chat_command` (the /explain example), or
--   (b) listen to the "chat_command" event and call e:handle() (the /ticks and /locate examples; preferred, because
--       any number of mods can listen at once and nobody can overwrite anybody).
--   In both, chat.register_command(name, usage, help) is what makes the command appear in the command list.
-- /explain <id>: who added this block, item or mob, and which mods changed what (registry.explain)
if chat and chat.register_command then
    chat.register_command("explain", "/explain <id>", "Show every mod that added or changed an item, block or mob")
    local previous_command = on_chat_command
    function on_chat_command(text, player, is_operator, reply)
        local cmd, id = text:match("^(%S+)%s*(%S*)")
        if cmd ~= "explain" then
            if previous_command then return previous_command(text, player, is_operator, reply) end
            return false
        end
        local say = reply or function(t) chat.send(t, 0.8, 0.9, 1) end
        if id == "" then say("Usage: /explain <id>   (for example /explain iron_pickaxe)") return true end
        for _, line in ipairs(registry.explain_text(id)) do say(line) end
        return true
    end
end

-- /ticks: look at and steer the block-update clock (operators). /ticks, /ticks freeze, /ticks run, /ticks step [n], /ticks rate <n>
if chat and chat.register_command and events and engine.tick_info then
    chat.register_command("ticks", "/ticks [freeze|run|step [n]|rate <n>]", "Block updates: show, freeze, step or slow down the clock (operators)")
    events.on("chat_command", function(e)
        local cmd, a, b = e.text:match("^(%S+)%s*(%S*)%s*(%S*)")
        if cmd ~= "ticks" then return end
        e:handle()
        local say = e.reply or function(t) chat.send(t, 0.8, 0.9, 1) end
        if a ~= "" and not e.is_operator then say("Only operators can change the tick clock.") return end
        if a == "freeze" then engine.tick_control{ frozen = true }
        elseif a == "run" then engine.tick_control{ frozen = false, rate = 20 }
        elseif a == "step" then engine.tick_control{ frozen = true, step = tonumber(b) or 1 }
        elseif a == "rate" then
            local r = tonumber(b)
            if not r then say("Usage: /ticks rate <ticks per second>  (20 is normal)") return end
            engine.tick_control{ rate = r }
        elseif a ~= "" then say("Usage: /ticks [freeze|run|step [n]|rate <n>]") return end
        local i = engine.tick_info()
        say(string.format("tick %d, %s at %g/s; %d scheduled, %d waiting, %d updates last tick%s", i.tick or 0,
            i.frozen and "frozen" or "running", i.rate, i.scheduled or 0, i.queued or 0, i.last_updates or 0,
            i.throttled and " (throttled!)" or ""))
    end, { name = "ticks" })
end

-- /locate <structure>: where is the nearest one? (needs a game whose terrain code gives get_world_seed, get_surface_height, get_biome)
if chat and chat.register_command and events and structures and structures.find then
    chat.register_command("locate", "/locate <structure id>", "Show where the nearest village, ruin... is")
    events.on("chat_command", function(e)
        local cmd, id = e.text:match("^(%S+)%s*(%S*)")
        if cmd ~= "locate" then return end
        e:handle()
        local say = e.reply or function(t) chat.send(t, 0.8, 0.9, 1) end
        if id == "" then
            say("Structures: " .. table.concat(structures.list(), ", "))
            return
        end
        if not structures.has(id) then say("No structure called '" .. id .. "'. /locate alone lists them.") return end
        if not get_world_seed then say("This game's terrain does not tell the structures its seed (get_world_seed).") return end
        local px, pz = 0, 0
        if engine.get_player_position then local x, _, z = engine.get_player_position(); px, pz = x or 0, z or 0 end
        local f = structures.find(id, math.floor(px), math.floor(pz), 3000, { seed = get_world_seed() })
        if f then say(string.format("%s: x = %d, z = %d (%d blocks away)", id, f.x, f.z, math.floor(math.sqrt((f.x - px) ^ 2 + (f.z - pz) ^ 2)))) else say("None within 3000 blocks.") end
    end, { name = "locate" })
end
