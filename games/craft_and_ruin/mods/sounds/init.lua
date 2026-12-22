-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Default sounds: footsteps, digging, breaking and placing for every block, by material.
--
-- Blocks registered with their own `sounds = {...}` keep them. Everything else gets a set
-- chosen from its name (stone, dirt, wood, sand, leaves). The sounds in sounds/ are simple
-- placeholders: drop in your own files with the same names (.ogg or .wav; add .1, .2, .3
-- variants and one is picked at random each time) and they're used instead.
--
-- Other mods:
--   default_sounds.sets.stone / dirt / wood / sand / leaves   - the sound tables, to reuse
--   default_sounds.material(name) -> "stone" | ... | nil        - what this mod thinks a block is
--   default_sounds.rules  - { { pattern, set }, ... } checked in order; add your own first

default_sounds = default_sounds or {}

local function set(kind, gains)
    gains = gains or {}
    return {
        footstep = { name = "default_" .. kind .. "_footstep", gain = gains.footstep or 0.5 },
        dig      = { name = "default_" .. kind .. "_dig",      gain = gains.dig or 0.6 },
        dug      = { name = "default_" .. kind .. "_dug",      gain = gains.dug or 0.9 },
        place    = { name = "default_place",                   gain = 0.8 },
    }
end

default_sounds.sets = {
    stone  = set("stone"),
    dirt   = set("dirt"),
    wood   = set("wood"),
    sand   = set("sand"),
    leaves = { footstep = { name = "default_leaves_footstep", gain = 0.4 },
               dig = { name = "default_leaves_footstep", gain = 0.5 },
               dug = { name = "default_leaves_dug", gain = 0.8 },
               place = { name = "default_place", gain = 0.6 } },
}

-- First match wins (names are matched as plain text, lower case)
default_sounds.rules = {
    { "leaves", "leaves" }, { "sapling", "leaves" }, { "flower", "leaves" }, { "short_grass", "leaves" },
    { "grass_block", "dirt" },
    { "sandstone", "stone" },
    { "sand", "sand" }, { "snow", "sand" },
    { "log", "wood" }, { "plank", "wood" }, { "wood", "wood" }, { "door", "wood" }, { "fence", "wood" },
    { "chest", "wood" }, { "table", "wood" }, { "bookshelf", "wood" },
    { "dirt", "dirt" }, { "grass", "dirt" }, { "farmland", "dirt" }, { "clay", "dirt" },
    { "gravel", "dirt" }, { "mud", "dirt" },
    { "stone", "stone" }, { "cobble", "stone" }, { "brick", "stone" }, { "ore", "stone" },
    { "obsidian", "stone" }, { "glass", "stone" }, { "granite", "stone" }, { "andesite", "stone" },
    { "diorite", "stone" }, { "deepslate", "stone" }, { "bedrock", "stone" }, { "ice", "stone" },
}

function default_sounds.material(name)
    local n = name:lower()
    for _, rule in ipairs(default_sounds.rules) do
        if n:find(rule[1], 1, true) then return rule[2] end
    end
    return nil
end

-- After every mod has registered its blocks: give the silent ones sounds
local function apply()
    local given = 0
    for _, name in ipairs(engine.list_blocks()) do
        local def = engine.get_block_def(name)
        if def and not def.has_sounds and not def.item then
            local mat = default_sounds.material(name)
            if mat and default_sounds.sets[mat] then
                engine.override_block(name, { sounds = default_sounds.sets[mat] })
                given = given + 1
            end
        end
    end
    print("[Sounds] Gave " .. given .. " blocks their default sounds")
end

-- Water: a splash when you fall or jump in.
-- In your own game the engine tells us how fast you fell. For players who joined a server the server works it out from how
-- their position changes, and plays the "sounds:water_splash" event to them (and to anyone near), so they hear it too.
if sounds and sounds.register and not sounds.has("sounds:water_splash") then
    sounds.register("sounds:water_splash", { file = "default_water_splash", gain = 1, pitch = { 0.9, 1.1 },
                                             group = "effects", max_distance = 24, subtitle = "Splash" })
end

-- Creatures: a sound when one is hurt or dies, played by the world (server side) for everyone near, singleplayer included.
-- These use the digging sounds as stand-ins; give the events your own recordings with
--   sounds.override("sounds:creature_hurt", { files = { "my_hurt" } })      (or per kind: event_sounds.bind(...) with kind = "cow")
if sounds and sounds.register then
    local ok, ev = pcall(require, "event_sounds")
    if ok and ev then
        if not sounds.has("sounds:creature_hurt") then
            sounds.register("sounds:creature_hurt", { file = "default_dig_snappy", gain = 0.7, pitch = { 1.2, 1.5 }, group = "effects",
                                                      max_distance = 20, subtitle = "Creature hurt" })
        end
        if not sounds.has("sounds:creature_die") then
            sounds.register("sounds:creature_die", { file = "default_dig_snappy", gain = 0.9, pitch = { 0.7, 0.9 }, group = "effects",
                                                     max_distance = 24, subtitle = "Creature dies" })
        end
        ev.bind("sounds:hurt", { event = "entity_hurt", sound = "sounds:creature_hurt", cooldown = 0.15 })
        ev.bind("sounds:die", { event = "entity_died", sound = "sounds:creature_die" })
    end
end

local was_in_fluid, applied = true, false
local others = {}           -- name -> { y, wet }  (players of other games, seen from the one that runs the rules)

local function splash_for_others(dt)
    if not (engine.is_authority and engine.is_authority()) or not (sounds and sounds.play) or not engine.get_online_players then return end
    local me = nil      -- the player of this game is handled here too (one path for singleplayer and multiplayer)
    local seen = {}
    for _, p in ipairs(engine.get_online_players()) do
        if p.name ~= me and p.x and (not p.dimension or p.dimension == "overworld") then
            seen[p.name] = true
            local st = others[p.name]
            local wet = engine.get_block_name(math.floor(p.x), math.floor(p.y + 0.2), math.floor(p.z)) == "water"
            if st and wet and not st.wet and dt > 0 then
                local vy = (p.y - st.y) / dt
                if vy < -2 then
                    sounds.play("sounds:water_splash", { pos = { p.x, p.y, p.z }, gain = math.min(1, -vy / 12) })
                end
            end
            others[p.name] = { y = p.y, wet = wet }
        end
    end
    for name in pairs(others) do if not seen[name] then others[name] = nil end end
end

events.on("update", function(e)
    local dt = e.dt
    if engine.is_server and engine.is_server() then splash_for_others(dt); return end
    if not applied then applied = true; apply() end
    splash_for_others(dt)
    if sounds and sounds.play and engine.get_online_players then return end    -- splash_for_others already did it
    local p = engine.get_player_state and engine.get_player_state()
    if not p then return end
    local in_fluid = p.feet_fluid == "water"
    if in_fluid and not was_in_fluid and p.vy < -2 then
        sound.play("default_water_splash", { pos = { x = p.x, y = p.y, z = p.z },
                                             gain = math.min(1, -p.vy / 12), pitch = 0.9 + math.random() * 0.2 })
    end
    was_in_fluid = in_fluid
end)
