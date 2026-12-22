-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Beds: two blocks long, sleep through the night, and a respawn point - like Minecraft's.
--
--   * Place one (right-click a block's top): the foot goes where you aim, the head one block ahead, the way you
--     look. Both parts are placed or neither; breaking either takes the other with it and drops one bed.
--     (The engine does that: engine.register_multiblock, Multiblock.h.)
--   * A bed is 9/16 of a block high (you step onto it with a jump) and needs nothing under it.
--   * Right-click a bed: your respawn point is set there. At night you also go to sleep, the screen fades, and it is
--     morning. By day: "You can sleep only at night". Left-click while you sleep gets you up.
--   * If your bed is gone (or something stands on it) when you respawn, you start at the world's spawn instead.
--
--   beds.register(colour, { description = "Red Bed", color = {r, g, b} })   -- 16 colours are made already
--   beds.is_bed(name), beds.sleeping() -> true while someone sleeps, beds.wake()
--
-- Bed models are models/bed_<colour>_foot.json and _head.json (Minecraft block-model style), textures
-- bed_<colour>_top_foot / _top_head / _side, bed_wood and bed_pillow_side.

beds = beds or {}
local B = beds
local is_server = engine.is_server and engine.is_server()
local registered = {}

-- (the sixteen dye colours; r, g, b for the bed's block colour)
local COLOURS = {
    { "white", "White", 0.98, 1.0, 1.0 }, { "orange", "Orange", 0.98, 0.5, 0.11 },
    { "magenta", "Magenta", 0.78, 0.31, 0.74 }, { "light_blue", "Light Blue", 0.23, 0.7, 0.85 },
    { "yellow", "Yellow", 1.0, 0.85, 0.24 }, { "lime", "Lime", 0.5, 0.78, 0.12 },
    { "pink", "Pink", 0.95, 0.55, 0.67 }, { "gray", "Gray", 0.28, 0.31, 0.32 },
    { "light_gray", "Light Gray", 0.62, 0.62, 0.59 }, { "cyan", "Cyan", 0.09, 0.61, 0.61 },
    { "purple", "Purple", 0.54, 0.2, 0.72 }, { "blue", "Blue", 0.24, 0.27, 0.67 },
    { "brown", "Brown", 0.51, 0.33, 0.2 }, { "green", "Green", 0.37, 0.49, 0.09 },
    { "red", "Red", 0.69, 0.18, 0.15 }, { "black", "Black", 0.11, 0.11, 0.13 },
}

local function say(text, r, g, b)
    if chat and chat.send then chat.send(text, r or 1, g or 1, b or 1) end
end

-- ---------------------------------------------------------------------------
-- Registration
-- ---------------------------------------------------------------------------
local BOX = { 0, 0, 0, 1, 0.5625, 1 }     -- 9/16 high: what you aim at and bump into

local function sleep_on(pos) return B.use(pos) end

function B.is_bed(name) return registered[name] ~= nil end

function B.register(colour, def)
    def = def or {}
    local foot, head = "bed_" .. colour, "bed_" .. colour .. "_head"
    registered[foot], registered[head] = colour, colour
    local r, g, b = 1, 1, 1
    if def.color then r, g, b = def.color[1], def.color[2], def.color[3] end
    local common = {
        rotation = "facing",                  -- the model turns the way the bed faces (metadata bits 0-1)
        selection_box = BOX, collision_box = true,
        hardness = 0.2,
        on_rightclick = function(pos, node, clicker) return sleep_on(pos) end,
    }
    local function props(extra)
        local t = {}
        for k, v in pairs(common) do t[k] = v end
        for k, v in pairs(extra) do t[k] = v end
        return t
    end
    engine.register_block(foot, r, g, b, "bed_wood.png", nil, props({
        description = def.description or (colour .. " bed"),
        model = "models/bed_" .. colour .. "_foot.json",
        item_model = "models/bed_" .. colour .. "_item.json",   -- the whole bed in the hotbar, inventory and hand, like Minecraft's
    }))
    engine.register_block(head, r, g, b, "bed_wood.png", nil, props({
        description = def.description or (colour .. " bed"),
        model = "models/bed_" .. colour .. "_head.json",
        in_creative = false,
        drops = foot,                         -- (the part you break drops the bed; the other part drops nothing)
    }))
    -- The foot is what you hold and place; the head is one block ahead (forward = 1)
    engine.register_multiblock(foot, { parts = {
        { block = foot },
        { block = head, forward = 1 },
    } })
end

for _, c in ipairs(COLOURS) do
    B.register(c[1], { description = c[2] .. " Bed", color = { c[3], c[4], c[5] } })
end

-- ---------------------------------------------------------------------------
-- Respawn point
-- ---------------------------------------------------------------------------
local function parse(key)
    local s = engine.get_storage(key)
    local x, y, z = s and s:match("^(-?%d+),(-?%d+),(-?%d+)$")
    if x then return tonumber(x), tonumber(y), tonumber(z) end
end

local function solid(x, y, z)
    return not engine.is_replaceable(x, y, z)
end

-- Where you stand beside a bed: next to the head, on solid ground with room for you; nil if there is none
local function stand_spot(head, foot)
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local x, z = head.x + d[1], head.z + d[2]
        if not (x == foot.x and z == foot.z) then
            for dy = 0, -1, -1 do
                local y = head.y + dy
                if solid(x, y - 1, z) and not solid(x, y, z) and not solid(x, y + 1, z) then
                    return x + 0.5, y, z + 0.5
                end
            end
        end
    end
    return nil
end

-- the bed you last used: its head's cell; "" once it's gone
local function home_bed()
    local x, y, z = parse("beds:spawn")
    if not x then return nil end
    local info = engine.multiblock_info(x, y, z)
    if not info or not registered[info.parts[1].block] or not info.complete then return nil, true end
    return info
end

if survival and survival.set_spawn_provider then
    survival.set_spawn_provider(function()
        local info, gone = home_bed()
        if gone then
            engine.set_storage("beds:spawn", nil)
            say("Your home bed was missing or obstructed", 1, 0.8, 0.4)
            return nil
        end
        if not info then return nil end
        local x, y, z = stand_spot(info.parts[2], info.parts[1])
        if not x then
            say("Your home bed was missing or obstructed", 1, 0.8, 0.4)
            return nil
        end
        return x, y, z
    end)
end

-- ---------------------------------------------------------------------------
-- Sleeping
-- ---------------------------------------------------------------------------
local sleeping          -- { t = seconds, head = {x,y,z}, foot = {x,y,z}, done = false }
local FADE_IN, BLACK, FADE_OUT = 1.5, 2.5, 4.0

function B.sleeping() return sleeping ~= nil end

local function is_night()
    -- 0 = sunset, 0.25 = midnight, 0.5 = sunrise (DayTime.h): dark until the sun is back
    local t = sky.get_time()
    return t < 0.49
end

function B.wake()
    if not sleeping then return end
    local s = sleeping
    sleeping = nil
    engine.set_player_controls({ move = true, jump = true, sprint = true, sneak = true })
    if player_anim and player_anim.stand then player_anim.stand() end
    local x, y, z = stand_spot(s.head, s.foot)
    if x then engine.set_player_position(x, y, z)
    else engine.set_player_position(s.head.x + 0.5, s.head.y + 0.6, s.head.z + 0.5) end
end

function B.use(pos)
    if is_server then return false end
    local info = engine.multiblock_info(pos.x, pos.y, pos.z)
    if not info then return false end
    local foot, head = info.parts[1], info.parts[2]
    if not info.complete then return true end
    if sleeping then return true end
    if survival and survival.is_dead and survival.is_dead() then return true end
    -- your respawn point is set whenever you use a bed (Minecraft does too, even by day)
    local first_time = engine.get_storage("beds:spawn") ~= string.format("%d,%d,%d", head.x, head.y, head.z)
    engine.set_storage("beds:spawn", string.format("%d,%d,%d", head.x, head.y, head.z))
    if not is_night() then
        say("You can sleep only at night", 1, 0.9, 0.6)
        if first_time then say("Respawn point set", 0.8, 0.9, 1) end
        return true
    end
    -- close enough? (3 blocks across, 2 up, like Minecraft)
    local p = engine.get_player_state and engine.get_player_state()
    if p and (math.abs(p.x - (head.x + 0.5)) > 4 or math.abs(p.z - (head.z + 0.5)) > 4 or math.abs(p.y - head.y) > 3) then
        say("You are too far away from the bed", 1, 0.9, 0.6)
        return true
    end
    if not engine.set_player_position(head.x + 0.5, head.y + 0.5625, head.z + 0.5) then return true end
    engine.set_player_controls({ move = false, jump = false, sprint = false, sneak = false })
    if player_anim and player_anim.sleep then player_anim.sleep(true) end
    if first_time then say("Respawn point set", 0.8, 0.9, 1) end
    sleeping = { t = 0, head = head, foot = foot, done = false }
    return true
end

local recipes_added = false
events.on("update", function(e)
    local dt = e.dt
    if sleeping then
        sleeping.t = sleeping.t + dt
        if not sleeping.done and sleeping.t >= BLACK - 0.5 then
            sleeping.done = true                      -- the screen is black: it is morning when it comes back
            sky.set_time(0.51, true)
            if weather and weather.clear then pcall(weather.clear) end
        end
        if sleeping.t >= FADE_OUT then B.wake() end
    end
    if recipes_added then return end
    recipes_added = true
    if survival and survival.register_craft then
        -- three cloth over three planks, like Minecraft's wool; this game has no wool yet, so reeds are the cloth
        if engine.get_block_id("planks_oak") ~= 0 and engine.get_block_id("reed") ~= 0 then
            survival.register_craft({ id = "beds:bed_red_from_reed", output = "bed_red", count = 1,
                recipe = { { "reed", "reed", "reed" }, { "planks_oak", "planks_oak", "planks_oak" } } })
        end
        for _, c in ipairs(COLOURS) do
            local wool = "wool_" .. c[1]
            if engine.get_block_id(wool) ~= 0 and engine.get_block_id("planks_oak") ~= 0 then
                survival.register_craft({ id = "beds:bed_" .. c[1], output = "bed_" .. c[1], count = 1,
                    recipe = { { wool, wool, wool }, { "planks_oak", "planks_oak", "planks_oak" } } })
            end
        end
    end
end)

events.on("player_click", function(e)
    local button = e.button
    if sleeping and sleeping.t > 0.4 then B.wake(); return true end
end)

local events = rawget(_G, "events") or require("events")
events.on("render_hud", function(e)
    local W, H = e.W, e.H
    if not sleeping then return end
    local t, a = sleeping.t, 1
    if t < FADE_IN then a = t / FADE_IN
    elseif t > BLACK then a = 1 - (t - BLACK) / (FADE_OUT - BLACK) end
    ui.draw_rect(0, 0, W, H, 0, 0, 0.02, math.max(0, math.min(1, a)))
end)

print("[Beds] Ready")
