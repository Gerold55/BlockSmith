-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- fire - animated flames. They light up their surroundings (light 15) and burn anyone standing
-- in them (the survival mod's damage, if it's running). The picture is a strip of 8 frames.

engine.register_block("fire", 1.0, 0.5, 0.1, "fire_flames.png", nil, {
    description = "Fire",
    transparent = true, walkable = false, selectable = true,
    pattern = "plantlike", tint = false,
    light = 15, light_color = { 255, 170, 70 },
    animation = { frame_time = 0.09 },
    drops = "",
})

local timer = 0
events.on("update", function(e)
    local dt = e.dt
    timer = timer + dt
    if timer >= 0.5 then
        timer = 0
        if survival and survival.damage and engine.get_player_position and engine.get_block_name then
            local x, y, z = engine.get_player_position()
            if x and (engine.get_block_name(math.floor(x), math.floor(y), math.floor(z)) == "fire"
                      or engine.get_block_name(math.floor(x), math.floor(y + 1), math.floor(z)) == "fire") then
                survival.damage(2, "burned in the fire")
            end
        end
    end
end)

print("[Fire] ready")
