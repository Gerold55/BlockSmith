-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Sun Magnifier: a bronze stand with a big lens that gathers the sun. Put it in the open above a buried sun-well (a dungeon, a cave), directly over the
-- middle of the pool, and right-click it: it burns a straight 1x1 shaft of golden light (prism:shaft) down through the ground, so the well below sees the sun.
-- (A sun-well out in the open needs nothing of this: clear sky above the pool is enough.) Breaking the Magnifier closes the shaft again (it leaves air, not the old stone).
-- The shaft stops above the well's own parts (the pool, tiles, pedestal, bronze, glass) or at B.depth blocks.
-- Modders: prism.magnifier.open(get, set, x, y, z) / close(get, set, x, y, z) are pure (see tests/magnifier_test.lua); prism.magnifier.depth = 96.
prism = prism or {}
local M = {}; prism.magnifier = M
M.depth = 96
local STOP = { ["prism:portal"] = true, ["prism:lens_socket"] = true, ["prism:tile"] = true, ["prism:bronze"] = true, ["prism:gilded_glass"] = true, ["prism:refracting"] = true,
    ["prism:pylon"] = true, ["prism:pylon_top"] = true, ["prism:solar_glass"] = true, ["prism:mirror_a"] = true, ["prism:mirror_b"] = true }
local function sky_clear(get, x, y, z)
    for yy = y + 1, math.min(y + 200, 255) do
        local n = get(x, yy, z)
        if not ((n == "air" or n == "prism:shaft" or n == "prism:beam" or (PRISM and PRISM.is_light and PRISM.is_light(n))) or n == "prism:gilded_glass" or n == "prism:solar_glass") then return false end
    end
    return true
end
-- burn the shaft below (x, y, z); returns how many blocks it made, or nil and the reason
function M.open(get, set, x, y, z)
    if not sky_clear(get, x, y, z) then return nil, "The Sun Magnifier needs the open sky above it." end
    local made = 0
    for yy = y - 1, math.max(1, y - M.depth), -1 do
        local n = get(x, yy, z)
        if n == nil or STOP[n] or n:find("bedrock") then break end
        if n ~= "prism:shaft" then set(x, yy, z, "prism:shaft"); made = made + 1 end
    end
    if made == 0 then return nil, "Nothing below to burn through." end
    return made
end
-- close it again: the shaft below becomes air
function M.close(get, set, x, y, z)
    local n = 0
    for yy = y - 1, math.max(1, y - M.depth - 1), -1 do
        if get(x, yy, z) ~= "prism:shaft" then break end
        set(x, yy, z, "air"); n = n + 1
    end
    return n
end

if not (engine and engine.register_block and engine.get_block_name) then return end
local function box(f, t, tex) local faces = {}; for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do faces[s] = { texture = tex } end return { from = f, to = t, faces = faces } end
engine.register_model("prism_magnifier_m", { textures = { ["0"] = "prism_sun_lens", ["1"] = "prism_bronze" }, elements = {
    box({ 3, 0, 3 }, { 13, 2, 13 }, "#1"), box({ 7, 2, 7 }, { 9, 8, 9 }, "#1"),
    box({ 1, 7, 1 }, { 15, 8, 15 }, "#1"), box({ 2, 8, 2 }, { 14, 9, 14 }, "#0") } })
local get = engine.get_block_name
local function set(x, y, z, n) engine.set_block(x, y, z, n, { update = false }) end
engine.register_block("prism:sun_magnifier", 1, 1, 1, "prism_sun_lens.png", nil, { description = "Sun Magnifier", model = "prism_magnifier_m", transparent = true, hardness = 2.5,
    tool = "pickaxe", behavior = "solid", walkable = true, light = 6, light_color = { 1.0, 0.92, 0.6 }, groups = { prism = 1 },
    on_rightclick = function(pos)
        local made, why = M.open(get, set, pos.x, pos.y, pos.z)
        if engine.chat_message then pcall(engine.chat_message, made and ("The sun is gathered: a shaft of light %d blocks deep."):format(made) or why) end
        return true
    end })
local prev_broken = on_block_broken
function on_block_broken(x, y, z, block, ...)
    if block == "prism:sun_magnifier" then pcall(M.close, get, set, x, y, z) end
    if prev_broken then return prev_broken(x, y, z, block, ...) end
end
if survival and survival.register_craft then
    survival.register_craft({ id = "prism:sun_magnifier", output = "prism:sun_magnifier", count = 1,
        recipe = { { "glass", "glass", "glass" }, { "prism:sun_crystal", "gold_ingot", "prism:sun_crystal" }, { "prism:bronze", "prism:limestone", "prism:bronze" } } })
end
if creative and creative.register_tab then pcall(creative.register_tab, { name = "Prism Sun", icon = "prism:sun_magnifier", items = { "prism:sun_magnifier" } }) end
