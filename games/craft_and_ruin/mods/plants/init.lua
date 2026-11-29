-- plants - the vegetation that isn't a full block:
--   on land:   tall grass, large fern, rose bush, peony, lilac and sunflower (two blocks tall),
--              fern, dandelion, cornflower and lily of the valley (one block)
--   in water:  kelp (a column that grows up from the sea floor, swaying) and seagrass
--
-- The terrain mod (terrain_gen) plants them when it makes the world. Other mods can add their
-- own tall plants:
--   plants.register_double("mymod:thistle", { description = "Thistle", bottom = "a.png", top = "b.png" })
--   registers the bottom ("mymod:thistle", the one you place and carry) and the top
--   ("mymod:thistle_top", only ever made with it). Placing the bottom makes the top above it;
--   breaking either half removes both.
--   def: description, bottom, top (pictures), tint = true (takes the biome's grass colour: the
--        pictures should then be grey), drops = "" (nothing; default: itself), light = 0..15

plants = plants or {}
local pair = {}      -- block name -> { other = the other half, upper = true for a top }

local function props(def, extra)
    local p = {
        description = def.description,
        transparent = true, walkable = false, selectable = true,
        pattern = "plantlike", tint = def.tint or false,
    }
    if def.light then p.light = def.light end
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
end

function plants.register_double(name, def)
    local top = name .. "_top"
    local drops = def.drops
    engine.register_block(name, 1, 1, 1, def.bottom, nil, props(def, { drops = drops }))
    engine.register_block(top, 1, 1, 1, def.top, nil, props(def, { drops = "", in_creative = false, pick = name }))
    pair[name] = { other = top, upper = false }
    pair[top] = { other = name, upper = true }
end

function plants.is_double(name) return pair[name] ~= nil end

-- ---------------------------------------------------------------------------
-- Two blocks tall
-- ---------------------------------------------------------------------------
plants.register_double("tall_grass", { description = "Tall Grass", bottom = "plants_tall_grass_bottom.png",
                                       top = "plants_tall_grass_top.png", tint = true, drops = "" })
plants.register_double("large_fern", { description = "Large Fern", bottom = "plants_large_fern_bottom.png",
                                       top = "plants_large_fern_top.png", tint = true, drops = "" })
plants.register_double("rose_bush", { description = "Rose Bush", bottom = "plants_rose_bush_bottom.png", top = "plants_rose_bush_top.png" })
plants.register_double("peony", { description = "Peony", bottom = "plants_peony_bottom.png", top = "plants_peony_top.png" })
plants.register_double("lilac", { description = "Lilac", bottom = "plants_lilac_bottom.png", top = "plants_lilac_top.png" })
plants.register_double("sunflower", { description = "Sunflower", bottom = "plants_sunflower_bottom.png", top = "plants_sunflower_top.png" })

-- ---------------------------------------------------------------------------
-- One block
-- ---------------------------------------------------------------------------
engine.register_block("fern", 120, 200, 85, "plants_fern.png", nil, props({ description = "Fern", tint = true }))
engine.register_block("dandelion", 1, 1, 0.3, "plants_dandelion.png", nil, props({ description = "Dandelion" }))
engine.register_block("cornflower", 0.3, 0.4, 0.9, "plants_cornflower.png", nil, props({ description = "Cornflower" }))
engine.register_block("lily_of_the_valley", 1, 1, 1, "plants_lily_of_the_valley.png", nil, props({ description = "Lily of the Valley" }))

-- ---------------------------------------------------------------------------
-- In the water: they stand in it (the engine draws the water around a waterlogged plant)
-- and sway. Each picture is a strip of 8 frames.
-- ---------------------------------------------------------------------------
engine.register_block("seagrass", 0.2, 0.55, 0.25, "plants_seagrass.png", nil, props({ description = "Seagrass" }, {
    waterlogged = true, animation = { frame_time = 0.18 },
}))
engine.register_block("kelp", 0.2, 0.5, 0.2, "plants_kelp.png", nil, props({ description = "Kelp" }, {
    waterlogged = true, animation = { frame_time = 0.18 },
}))
engine.register_block("kelp_top", 0.2, 0.5, 0.2, "plants_kelp_top.png", nil, props({ description = "Kelp" }, {
    waterlogged = true, animation = { frame_time = 0.18 }, in_creative = false, pick = "kelp", drops = "kelp",
}))

-- ---------------------------------------------------------------------------
-- Placing and breaking two-block plants
-- ---------------------------------------------------------------------------
local previous_placed = on_block_placed
function on_block_placed(x, y, z, block, ...)
    local d = pair[block]
    if d and not d.upper then
        if engine.is_replaceable(x, y + 1, z) then
            engine.set_block(x, y + 1, z, d.other)
        else
            -- no room for the top half: nothing is placed, and the plant goes back to the hand
            engine.set_block(x, y, z, "air")
            if engine.give_item and not (engine.is_creative and engine.is_creative()) then engine.give_item(block, 1) end
        end
    end
    if previous_placed then return previous_placed(x, y, z, block, ...) end
end

local previous_broken = on_block_broken
function on_block_broken(x, y, z, block, meta, ...)
    local d = pair[block]
    if d then
        local oy = d.upper and y - 1 or y + 1
        if engine.get_block_name(x, oy, z) == d.other then engine.set_block(x, oy, z, "air") end
    end
    if previous_broken then return previous_broken(x, y, z, block, meta, ...) end
end

print("[Plants] tall grass, ferns, flowers, kelp and seagrass ready")
