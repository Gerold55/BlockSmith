-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Breathing under water. Three things give you air back:
--   * air-vent sponges (group air_source = 2): stand within 2 blocks of one
--   * the diving bell (air_source = 4): within 4 blocks. Any block with  groups = { air_source = <radius> }  works the same way
--   * the copper air tank: keep it anywhere in your hotbar; when your air runs low under water it feeds you and wears out
-- Runs where the player's game runs (single player, hosting): it needs survival's air.
reef.refill_per_second = 6          -- seconds of air gained per second near a source
reef.tank_trigger = 6               -- the tank starts feeding you below this much air
reef.tank_gain = 3                  -- seconds of air per second of tank use (the tank wears 1 use per second)

if not (events and events.on and survival and survival.get_air) then return end
local floor = math.floor
local timer, tank_acc = 0, 0
local sources = {}          -- block name -> radius (filled when first asked)
local function radius_of(name)
    local r = sources[name]
    if r ~= nil then return r end
    r = 0
    local def = engine.get_block_def and engine.get_block_def(name)
    local g = def and def.groups
    if type(g) == "table" and g.air_source then r = g.air_source end
    if name == "air_vent_sponge" then r = 2 elseif name == "diving_bell" then r = 4 end
    sources[name] = r
    return r
end
local function wet(x, y, z)
    local n = engine.get_block_name(floor(x), floor(y), floor(z))
    return n and (n:find("water", 1, true) ~= nil)
end
local function near_source(px, py, pz)
    local best = 0
    for dx = -4, 4 do for dy = -3, 4 do for dz = -4, 4 do
        local n = engine.get_block_name(floor(px) + dx, floor(py) + dy, floor(pz) + dz)
        if n and n ~= "air" and n ~= "water" then
            local r = radius_of(n)
            if r > 0 and math.max(math.abs(dx), math.abs(dy - 1), math.abs(dz)) <= r then best = math.max(best, r) end
        end
    end end end
    return best > 0
end
local function tank_slot()
    if not (hotbar and hotbar.get_slot_count) then return nil end
    for i = 1, hotbar.get_slot_count() do
        local name = hotbar.get_slot(i)
        if name == "reef:air_tank" then return i end
    end
end
events.on("update", function(e)
    if engine.is_server and engine.is_server() then return end
    timer = timer + (e.dt or 0.016)
    if timer < 0.5 then return end
    local dt = timer; timer = 0
    if survival.is_dead and survival.is_dead() then return end
    local air = survival.get_air()
    local max = (survival.get_max_air and survival.get_max_air()) or 15
    if air >= max then return end
    local px, py, pz = engine.get_player_position()
    if not wet(px, py + 1.6, pz) then return end              -- head under water
    if near_source(px, py, pz) then
        survival.set_air(math.min(max, air + reef.refill_per_second * dt)); return
    end
    if air < reef.tank_trigger then
        local slot = tank_slot()
        if slot and tools and tools.wear then
            survival.set_air(math.min(max, air + reef.tank_gain * dt))
            tank_acc = tank_acc + dt
            if tank_acc >= 1 then tools.wear(slot, 1); tank_acc = tank_acc - 1 end
        end
    end
end)
