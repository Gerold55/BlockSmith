-- Copyright (c) 2026 Gerold55. All Rights Reserved.
-- Part of Craft & Ruin, NOT open source.
-- See games/craft_and_ruin/LICENSE
--
-- Fences, fence gates, walls and iron bars.
--
-- Uses BlockSmith's Bedrock geometry model system.
--
-- Geometry files:
--
-- models/fence_post.geo.json
-- models/fence_side.geo.json
-- models/fence_gate.geo.json
-- models/fence_gate_open.geo.json
-- models/wall_post.geo.json
-- models/wall_side.geo.json
-- models/iron_bars_post.geo.json
-- models/iron_bars_side.geo.json
--
-- All wood types share the same geometry.
-- Individual block registrations provide their textures.
--
-- Public API:
--
-- fences.register_fence(name, def)
-- fences.register_wall(name, def)
-- fences.register_bars(name, def)
-- fences.register_pane(name, def)


fences = fences or {}

local F = fences


-- ============================================================
-- DEBUGGING
-- ============================================================

local function log(message)
    print("[Fences] " .. tostring(message))
end


log("Initializing Craft & Ruin fences")


-- ============================================================
-- UTILITIES
-- ============================================================

local function has(name)

    return engine.get_block_id
        and engine.get_block_id(name) ~= 0

end


local function copy_table(source)

    local result = {}

    for k, v in pairs(source) do
        result[k] = v
    end

    return result

end


local function merge_tables(a, b)

    local result = copy_table(a)

    for k, v in pairs(b) do
        result[k] = v
    end

    return result

end


-- ============================================================
-- SHARED MODEL REFERENCES
-- ============================================================

-- These names must match the identifiers recognized by
-- BlockSmith's Bedrock geometry loader.
--
-- Model lookup is handled by the engine, not Lua.
--
-- Do not include .geo.json unless your model loader
-- specifically requires the full filename.

local MODELS = {

    -- The file names, as they are in models/ (the engine looks a model up by its file name;
    -- without ".geo.json" nothing is found and the block is invisible).
    -- The textures come from the block's own name: fence_oak -> fence_oak.png,
    -- fence_oak_gate -> fence_oak_gate.png, wall_cobble -> wall_cobble.png, iron_bars -> iron_bars.png.

    fence_post = "fence_post.geo.json",
    fence_side = "fence_side.geo.json",

    fence_gate = "fence_gate.geo.json",
    fence_gate_open = "fence_gate_open.geo.json",

    wall_post = "wall_post.geo.json",
    wall_side = "wall_side.geo.json",

    bars_post = "iron_bars_post.geo.json",
    bars_side = "iron_bars_side.geo.json",

    -- Nothing: what an arm towards the block above or below draws (bars are not tipped up into a flat plate)
    none = { textures = {}, elements = {} }

}


-- ============================================================
-- FENCE REGISTRATION
-- ============================================================

function F.register_fence(name, def)

    def = def or {}

    local texture = assert(
        def.texture,
        "Fence requires a texture: " .. name
    )

    local description = def.description or name

    local hardness = def.hardness or 2

    local tool = def.tool or "axe"


    -- ========================================================
    -- FENCE BLOCK
    -- ========================================================

    engine.register_block(
        name,
        0.4, 1.0, 0.4,
        texture,
        nil,
        {

            description = description,
            inventory_image = name .. "_item.png",

            -- Main Bedrock model
            model = MODELS.fence_post,

            -- Connected Bedrock model
            connect_model = MODELS.fence_side,

            connects_to = {
                "solid",
                "fence",
                "wall"
            },

            joins = "fence",

            selection_box = {
                0.375, 0, 0.375,
                0.625, 1, 0.625
            },

            collision_box = true,
            collision_height = 1.5,

            hardness = hardness,
            tool = tool,

            transparent = true,
            walkable = true,

            groups = {
                fence = 1,
                flammable = 5
            }

        }
    )


    log("Registered fence: " .. name)


    -- ========================================================
    -- FENCE GATE NAMES
    -- ========================================================

    local gate = name .. "_gate"

    local opened = name .. "_gate_open"


    -- ========================================================
    -- GATE TOGGLE
    -- ========================================================

    local function toggle(target)

        return function(pos)

            local metadata = engine.get_metadata(
                pos.x,
                pos.y,
                pos.z
            )

            engine.set_block_meta(
                pos.x,
                pos.y,
                pos.z,
                target,
                metadata
            )

            if engine.play_sound then

                local sound

                if target == opened then
                    sound = "door_open"
                else
                    sound = "door_close"
                end

                pcall(
                    engine.play_sound,
                    sound,
                    pos.x + 0.5,
                    pos.y + 0.5,
                    pos.z + 0.5
                )

            end

            return true

        end

    end


    -- ========================================================
    -- SHARED GATE PROPERTIES
    -- ========================================================

    local common = {

        description = description .. " Gate",
        inventory_image = name .. "_gate_item.png",

        rotation = "facing",

        connects_to = {
            "solid",
            "fence"
        },

        joins = "fence",

        transparent = true,

        hardness = hardness,
        tool = tool,

        groups = {
            fence_gate = 1,
            flammable = 5
        }

    }


    -- ========================================================
    -- CLOSED FENCE GATE
    -- ========================================================

    engine.register_block(
        gate,
        1, 1, 1,
        texture,
        nil,
        merge_tables(common, {

            model = MODELS.fence_gate,

            walkable = true,

            selection_box = {
                0, 0, 0.4375,
                1, 1, 0.5625
            },

            collision_box = true,

            collision_height = 1.5,

            on_rightclick = toggle(opened)

        })
    )


    -- ========================================================
    -- OPEN FENCE GATE
    -- ========================================================

    engine.register_block(
        opened,
        1, 1, 1,
        texture,
        nil,
        merge_tables(common, {

            model = MODELS.fence_gate_open,

            walkable = false,

            in_creative = false,

            selection_box = {
                0, 0, 0.4375,
                1, 1, 0.9375
            },

            drops = gate,

            pick = gate,

            on_rightclick = toggle(gate)

        })
    )


    log("Registered gate: " .. gate)

end


-- ============================================================
-- WALL REGISTRATION
-- ============================================================

function F.register_wall(name, def)

    def = def or {}

    local texture = assert(
        def.texture,
        "Wall requires a texture: " .. name
    )

    engine.register_block(
        name,
        0.5, 1.0, 0.5,
        texture,
        nil,
        {

            inventory_image = name .. "_item.png",

            description = def.description or name,

            model = MODELS.wall_post,

            connect_model = MODELS.wall_side,

            connects_to = {
                "solid",
                "wall",
                "fence",
                "pane"
            },

            joins = "wall",

            selection_box = {
                0.25, 0, 0.25,
                0.75, 1, 0.75
            },

            collision_box = true,

            collision_height = 1.5,

            hardness = def.hardness or 2,

            tool = def.tool or "pickaxe",

            walkable = true,

            groups = {
                wall = 1,
                stone = 1
            }

        }
    )

    log("Registered wall: " .. name)

end


-- ============================================================
-- IRON BARS REGISTRATION
-- ============================================================

function F.register_bars(name, def)

    def = def or {}

    local texture = assert(
        def.texture,
        "Iron bars require a texture: " .. name
    )

    engine.register_block(
        name,
        0.2, 1.0, 0.2,
        texture,
        nil,
        {

            description = def.description or name,

            inventory_image = def.inventory_image,

            placeable = true,

            model = MODELS.bars_post,

            connect_model = MODELS.bars_side,

            connect_models = {
                up = MODELS.none,
                down = MODELS.none
            },

            connects_to = {
                "solid",
                "pane",
                "wall"
            },

            joins = "pane",

            selection_box = {
                0.4375, 0, 0.4375,
                0.5625, 1, 0.5625
            },

            collision_box = true,

            collision_height = 1.0,

            hardness = def.hardness or 5,

            tool = def.tool or "pickaxe",

            transparent = true,

            walkable = true,

            groups = {
                bars = 1,
                metal = 1
            }

        }
    )

    log("Registered iron bars: " .. name)

end


-- ============================================================
-- GLASS PANE COMPATIBILITY
-- ============================================================

-- Glass panes remain in core_blocks/panes.lua.

function F.register_pane(name, def)

    return glass_panes.register(name, def)

end


-- ============================================================
-- WOOD TYPES
-- ============================================================

local woods = {

    {
        "oak",
        "Oak",
        "planks_oak.png",
        "planks_oak"
    },

    {
        "birch",
        "Birch",
        "planks_birch.png",
        "planks_birch"
    },

    {
        "spruce",
        "Spruce",
        "cw_spruce_planks.png",
        "planks_spruce"
    },

    {
        "jungle",
        "Jungle",
        "planks_jungle.png",
        "planks_jungle"
    },

    {
        "dark_oak",
        "Dark Oak",
        "planks_dark_oak.png",
        "planks_dark_oak"
    },

    {
        "mangrove",
        "Mangrove",
        "planks_mangrove.png",
        "planks_mangrove"
    },

    {
        "cherry",
        "Cherry",
        "planks_cherry.png",
        "planks_cherry"
    },

    {
        "balsa",
        "Balsa",
        "planks_balsa.png",
        "planks_balsa"
    }

}


-- ============================================================
-- REGISTER ALL WOODEN FENCES AND GATES
-- ============================================================

for _, wood in ipairs(woods) do

    local id = wood[1]

    local description = wood[2]

    local texture = wood[3]

    F.register_fence(
        "fence_" .. id,
        {

            texture = texture,

            description = description .. " Fence"

        }
    )

end


-- ============================================================
-- REGISTER WALLS
-- ============================================================

F.register_wall(
    "wall_cobble",
    {

        texture = "cw_cobblestone.png",

        description = "Cobblestone Wall"

    }
)


F.register_wall(
    "wall_stonebricks",
    {

        texture = "stone_brick.png",

        description = "Stone Brick Wall"

    }
)


-- ============================================================
-- REGISTER IRON BARS
-- ============================================================

F.register_bars(
    "iron_bars",
    {

        texture = "iron_bars.png",

        inventory_image = "iron_bars_item.png",

        description = "Iron Bars"

    }
)


-- ============================================================
-- CRAFTING RECIPES
-- ============================================================

if survival and survival.register_craft then

    local S = "stick"


    -- ========================================================
    -- WOODEN FENCES AND GATES
    -- ========================================================

    for _, wood in ipairs(woods) do

        local id = wood[1]

        local plank = wood[4]

        if has(plank) then

            -- 4 planks + 2 sticks = 3 fences

            survival.register_craft({

                id = "fences:fence_" .. id,

                output = "fence_" .. id,

                count = 3,

                recipe = {

                    {
                        plank,
                        S,
                        plank
                    },

                    {
                        plank,
                        S,
                        plank
                    }

                }

            })


            -- 2 planks + 4 sticks = 1 gate

            survival.register_craft({

                id = "fences:gate_" .. id,

                output = "fence_" .. id .. "_gate",

                count = 1,

                recipe = {

                    {
                        S,
                        plank,
                        S
                    },

                    {
                        S,
                        plank,
                        S
                    }

                }

            })

        end

    end


    -- ========================================================
    -- COBBLESTONE WALL
    -- ========================================================

    if has("cobble") then

        survival.register_craft({

            id = "fences:wall_cobble",

            output = "wall_cobble",

            count = 6,

            recipe = {

                {
                    "cobble",
                    "cobble",
                    "cobble"
                },

                {
                    "cobble",
                    "cobble",
                    "cobble"
                }

            }

        })

    end


    -- ========================================================
    -- STONE BRICK WALL
    -- ========================================================

    if has("stonebricks") then

        survival.register_craft({

            id = "fences:wall_stonebricks",

            output = "wall_stonebricks",

            count = 6,

            recipe = {

                {
                    "stonebricks",
                    "stonebricks",
                    "stonebricks"
                },

                {
                    "stonebricks",
                    "stonebricks",
                    "stonebricks"
                }

            }

        })

    end


    -- ========================================================
    -- IRON BARS
    -- ========================================================

    if has("iron_ingot") then

        survival.register_craft({

            id = "fences:iron_bars",

            output = "iron_bars",

            count = 16,

            recipe = {

                {
                    "iron_ingot",
                    "iron_ingot",
                    "iron_ingot"
                },

                {
                    "iron_ingot",
                    "iron_ingot",
                    "iron_ingot"
                }

            }

        })

    end

end


-- ============================================================
-- INITIALIZATION COMPLETE
-- ============================================================

log("========================================")

log("Craft & Ruin fences initialized")

log("Registered wooden fence types: " .. #woods)

log("Using Bedrock geometry model references")

log("========================================")