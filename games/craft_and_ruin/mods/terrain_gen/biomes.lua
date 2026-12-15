-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- biomes.lua - Craft & Ruin's biomes described as data (climate, tags). The terrain code in mapgen.lua still decides where
-- each one is; this is for everybody else: a village asks for biomes tagged "village", a mob asks for "forest".
-- Climate numbers run from -1 to 1 (temperature: cold..hot, humidity: dry..wet, continentalness: sea..inland, erosion: flat..rugged).

if not (biomes and biomes.declare) then return end
local function b(id, def) def.tags = def.tags or {}; table.insert(def.tags, "overworld"); biomes.declare(id, def) end

b("plains",          { temperature = { -0.1, 0.5 }, humidity = { -0.2, 0.4 },  continentalness = { 0.1, 1 }, erosion = { -1, 0.2 },  tags = { "grassland", "village" } })
b("meadow",          { temperature = { -0.2, 0.3 }, humidity = { 0.1, 0.6 },   continentalness = { 0.3, 1 }, erosion = { -0.3, 0.5 }, tags = { "grassland", "village", "mountain_slope" } })
b("forest",          { temperature = { -0.1, 0.5 }, humidity = { 0.1, 0.8 },   continentalness = { 0.1, 1 }, tags = { "forest" } })
b("birch_forest",    { temperature = { 0.0, 0.5 },  humidity = { 0.2, 0.7 },   continentalness = { 0.1, 1 }, tags = { "forest" } })
b("dark_forest",     { temperature = { 0.1, 0.5 },  humidity = { 0.5, 1 },     continentalness = { 0.2, 1 }, tags = { "forest", "dark" } })
b("flower_forest",   { temperature = { 0.1, 0.5 },  humidity = { 0.2, 0.7 },   continentalness = { 0.1, 1 }, tags = { "forest" } })
b("taiga",           { temperature = { -0.6, -0.1 }, humidity = { 0.0, 0.8 },  continentalness = { 0.1, 1 }, tags = { "forest", "cold", "village" } })
b("snowy_taiga",     { temperature = { -1, -0.5 },  humidity = { 0.0, 0.8 },   continentalness = { 0.1, 1 }, tags = { "forest", "cold", "snowy" } })
b("snowy_plains",    { temperature = { -1, -0.5 },  humidity = { -1, 0.2 },    continentalness = { 0.1, 1 }, tags = { "cold", "snowy", "village" } })
b("snowy_grove",     { temperature = { -1, -0.4 },  humidity = { 0, 0.8 },     continentalness = { 0.4, 1 }, erosion = { 0, 1 }, tags = { "cold", "snowy", "mountain_slope" } })
b("windswept_hills", { temperature = { -0.3, 0.3 }, humidity = { -0.3, 0.6 },  continentalness = { 0.3, 1 }, erosion = { 0.1, 0.8 }, tags = { "hills" } })
b("mountains",       { temperature = { -0.6, 0.6 }, humidity = { -0.5, 0.6 },  continentalness = { 0.5, 1 }, erosion = { 0.5, 1 },  tags = { "mountain", "hills" } })
b("savanna",         { temperature = { 0.4, 1 },    humidity = { -0.4, 0.2 },  continentalness = { 0.1, 1 }, tags = { "hot", "grassland", "village" } })
b("desert",          { temperature = { 0.6, 1 },    humidity = { -1, -0.4 },   continentalness = { 0.1, 1 }, tags = { "hot", "dry", "village" } })
b("badlands",        { temperature = { 0.6, 1 },    humidity = { -1, -0.3 },   continentalness = { 0.2, 1 }, erosion = { 0.2, 1 }, tags = { "hot", "dry" } })
b("jungle",          { temperature = { 0.4, 1 },    humidity = { 0.5, 1 },     continentalness = { 0.1, 1 }, tags = { "hot", "wet", "forest" } })
b("swamp",           { temperature = { 0.0, 0.8 },  humidity = { 0.6, 1 },     continentalness = { -0.1, 0.3 }, tags = { "wet" } })
b("basalt_hills",    { temperature = { 0.2, 1 },    humidity = { -1, 0 },      continentalness = { 0.3, 1 }, tags = { "volcanic", "hot" } })
b("sulfur_flats",   { temperature = { 0.2, 1 },    humidity = { -1, 0 },      continentalness = { 0.3, 1 }, tags = { "volcanic", "hot", "brimstone" } })
b("beach",           { continentalness = { -0.1, 0.1 }, tags = { "shore" } })
b("river",           { continentalness = { -0.2, 1 }, tags = { "water", "river" } })
b("frozen_river",    { temperature = { -1, -0.4 }, tags = { "water", "river", "snowy" } })
b("ocean",           { continentalness = { -1, -0.2 }, tags = { "water", "ocean" } })
b("deep_ocean",      { continentalness = { -1, -0.6 }, tags = { "water", "ocean" } })
b("cold_ocean",      { continentalness = { -1, -0.2 }, temperature = { -0.6, -0.2 }, tags = { "water", "ocean", "cold" } })
b("warm_ocean",      { continentalness = { -1, -0.2 }, temperature = { 0.4, 1 }, tags = { "water", "ocean", "hot" } })
b("frozen_ocean",    { continentalness = { -1, -0.2 }, temperature = { -1, -0.6 }, tags = { "water", "ocean", "snowy" } })
