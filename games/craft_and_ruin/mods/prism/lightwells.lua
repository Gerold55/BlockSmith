-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Prism Chasm's light-wells: tells the engine's volumetric light shader (source/LightWells.h) where the ceiling lenses are, so the
-- shafts of cyan / gold / violet light fall from them. The light is NOT made of blocks: it is drawn per pixel, passes behind pillars and
-- islands, and lights whatever it lands on. Docs: docs/guides/prism_light_wells.md.
--
--   PRISM.light_tilt     how far the light leans from straight down (0 = vertical; 0.16 = about 9 degrees). Each lens leans its own way.
--   PRISM.light_range    how far from you lenses are sent to the shader, blocks (the nearest 12 are used)
--   PRISM.light_reach    how much of the way from the lens to the meadow the light travels before it has faded out (1.0 = reaches about the meadow, but only as a faint glow)
--   PRISM.light_off      set true to switch the beams off (to compare frame rate with and without them); default false
PRISM = PRISM or {}
local P = PRISM
P.light_tilt = P.light_tilt or 0.16
P.light_range = P.light_range or 300
P.light_reach = P.light_reach or 1.02
if P.light_off == nil then P.light_off = false end
local cos, sin, floor = math.cos, math.sin, math.floor

-- the wells for a player standing at x, z: the list sky.set_light_wells takes
function P.light_wells(px, pz)
    local list = P.aperture_list and P.aperture_list(px, pz, P.light_range) or {}
    table.sort(list, function(a, b) return (a.x - px) ^ 2 + (a.z - pz) ^ 2 < (b.x - px) ^ 2 + (b.z - pz) ^ 2 end)
    local out = {}
    for i = 1, math.min(#list, 12) do
        local a = list[i]
        local ang = P.hash(a.x, a.z, 70) * 6.2832
        local lean = P.light_tilt * (0.5 + P.hash(a.x, a.z, 71))
        local floor_y = (P.water or 72) + 9
        out[#out + 1] = {
            x = a.x + 0.5, y = a.y + 0.5, z = a.z + 0.5,
            radius = a.r * 0.8,
            dir = { cos(ang) * lean, -1, sin(ang) * lean },
            length = math.max(20, (a.y - floor_y) * P.light_reach),
            phase = P.hash(a.x, a.z, 72) * 10,
            intensity = 0.9 + 0.3 * P.hash(a.x, a.z, 73),
        }
    end
    return out
end

if sky and sky.set_light_wells and events and events.on and engine and engine.get_player_position and dimensions and dimensions.current then
    local acc, on = 0, false
    events.on("update", function(e)
        acc = acc + ((e and e.dt) or 0)
        if acc < 0.2 then return end
        acc = 0
        if dimensions.current() == "prism:chasm" and not P.light_off then
            local x, _, z = engine.get_player_position()
            if x then sky.set_light_wells{ wells = P.light_wells(x, z) }; on = true end
        elseif on then
            sky.clear_light_wells(); on = false
        end
    end)
end
