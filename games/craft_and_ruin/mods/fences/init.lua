-- Copyright (c) 2026 Gerold55. All Rights Reserved.
-- Part of Craft & Ruin, NOT open source.
-- See games/craft_and_ruin/LICENSE
--
-- Fences, fence gates, walls, and iron bars.
--
-- Uses BlockSmith's model and connect_model systems.
--
-- Public API:
--   fences.register_fence(name, def)
--   fences.register_wall(name, def)
--   fences.register_bars(name, def)
--   fences.register_pane(name, def)
--
-- Models use 0-16 coordinates.


fences = fences or {}

local F = fences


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
-- MODEL HELPERS
-- ============================================================

-- Create a cuboid with proportional 16x16 texture mapping.
--
-- omit:
--   Optional table specifying faces to exclude.
--
-- Example:
--   { north = true, south = true }

local function box(from, to, texture, omit)

    local x0 = from[1]
    local y0 = from[2]
    local z0 = from[3]

    local x1 = to[1]
    local y1 = to[2]
    local z1 = to[3]

    local uv = {

        north = {
            x0, 16 - y1,
            x1, 16 - y0
        },

        south = {
            x0, 16 - y1,
            x1, 16 - y0
        },

        east = {
            z0, 16 - y1,
            z1, 16 - y0
        },

        west = {
            z0, 16 - y1,
            z1, 16 - y0
        },

        up = {
            x0, z0,
            x1, z1
        },

        down = {
            x0, z0,
            x1, z1
        }

    }

    local faces = {}

    local sides = {
        "north",
        "east",
        "south",
        "west",
        "up",
        "down"
    }

    for _, side in ipairs(sides) do

        if not (omit and omit[side]) then

            faces[side] = {
                texture = texture,
                uv = uv[side]
            }

        end

    end

    return {
        from = from,
        to = to,
        faces = faces
    }

end


local function model(id, texture, elements)

    engine.register_model(id, {

        textures = {
            ["0"] = texture
        },

        elements = elements

    })

end


-- ============================================================
-- FENCE MODELS
-- ============================================================

local function register_fence_models(base, texture)

    -- Center post: 4x16x4.

    model(base .. "_post", texture, {

        box(
            { 6, 0, 6 },
            { 10, 16, 10 },
            "#0"
        )

    })


    -- Two horizontal connecting rails.
    --
    -- Arms face north and are rotated by BlockSmith.
    -- Rails overlap the central post to prevent gaps.
    --
    -- Internal end faces are omitted.

    local hidden_ends = {
        north = true,
        south = true
    }

    model(base .. "_arm", texture, {

        -- Upper rail

        box(
            { 7, 12, 0 },
            { 9, 15, 8 },
            "#0",
            hidden_ends
        ),

        -- Lower rail

        box(
            { 7, 6, 0 },
            { 9, 9, 8 },
            "#0",
            hidden_ends
        )

    })

end


-- ============================================================
-- FENCE GATE MODELS
-- ============================================================

local function register_gate_models(base, texture)

    local T = "#0"

    -- Stationary gate post.

    local function gate_post(x)

        return box(
            { x, 5, 6 },
            { x + 2, 16, 10 },
            T
        )

    end


    -- ========================================================
    -- CLOSED GATE
    -- ========================================================

    local closed = {

        -- Left and right posts

        gate_post(0),
        gate_post(14),


        -- Lower left rail

        box(
            { 2, 6, 7 },
            { 7, 9, 9 },
            T,
            {
                west = true,
                east = true
            }
        ),


        -- Lower right rail

        box(
            { 9, 6, 7 },
            { 14, 9, 9 },
            T,
            {
                west = true,
                east = true
            }
        ),


        -- Upper left rail

        box(
            { 2, 12, 7 },
            { 7, 15, 9 },
            T,
            {
                west = true,
                east = true
            }
        ),


        -- Upper right rail

        box(
            { 9, 12, 7 },
            { 14, 15, 9 },
            T,
            {
                west = true,
                east = true
            }
        ),


        -- Center latch

        box(
            { 7, 6, 7 },
            { 9, 15, 9 },
            T
        )

    }

    model(base .. "_gate", texture, closed)


    -- ========================================================
    -- OPEN GATE
    -- ========================================================

    local opened = {

        -- Stationary posts keep their original positions.

        gate_post(0),
        gate_post(14)

    }


    -- ========================================================
    -- LEFT GATE LEAF
    -- ========================================================

    -- Lower horizontal rail.
    --
    -- Ends at Z=13, where the vertical support begins.

    opened[#opened + 1] = box(
        { 0, 6, 10 },
        { 2, 9, 13 },
        T,
        {
            north = true,
            south = true
        }
    )


    -- Upper horizontal rail.

    opened[#opened + 1] = box(
        { 0, 12, 10 },
        { 2, 15, 13 },
        T,
        {
            north = true,
            south = true
        }
    )


    -- Vertical end support.
    --
    -- Touches the rails without overlapping their volumes.

    opened[#opened + 1] = box(
        { 0, 6, 13 },
        { 2, 15, 15 },
        T,
        {
            north = true
        }
    )


    -- ========================================================
    -- RIGHT GATE LEAF
    -- ========================================================

    -- Lower horizontal rail.

    opened[#opened + 1] = box(
        { 14, 6, 10 },
        { 16, 9, 13 },
        T,
        {
            north = true,
            south = true
        }
    )


    -- Upper horizontal rail.

    opened[#opened + 1] = box(
        { 14, 12, 10 },
        { 16, 15, 13 },
        T,
        {
            north = true,
            south = true
        }
    )


    -- Vertical end support.

    opened[#opened + 1] = box(
        { 14, 6, 13 },
        { 16, 15, 15 },
        T,
        {
            north = true
        }
    )


    model(base .. "_gate_open", texture, opened)

end


-- ============================================================
-- REGISTER FENCE
-- ============================================================

function F.register_fence(name, def)

    def = def or {}

    local texture = assert(
        def.texture,
        "Fence requires a texture: " .. name
    )

    local base = name:gsub(":", "_")

    register_fence_models(base, texture)
    register_gate_models(base, texture)


    -- ========================================================
    -- FENCE BLOCK
    -- ========================================================

    engine.register_block(
        name,
        0.4, 1.0, 0.4,
        texture,
        nil,
        {

            description = def.description or name,

            model = base .. "_post",

            connect_model = base .. "_arm",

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

            hardness = def.hardness or 2,

            tool = def.tool or "axe",

            transparent = true,

            walkable = true,

            groups = {
                fence = 1,
                flammable = 5
            }

        }
    )


    -- ========================================================
    -- FENCE GATE BLOCKS
    -- ========================================================

    local gate = name .. "_gate"
    local opened = name .. "_gate_open"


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


    local common = {

        description = (
            def.description or name
        ) .. " Gate",

        rotation = "facing",

        connects_to = {
            "solid",
            "fence"
        },

        joins = "fence",

        transparent = true,

        hardness = def.hardness or 2,

        tool = def.tool or "axe",

        groups = {
            fence_gate = 1,
            flammable = 5
        }

    }


    -- Closed gate

    engine.register_block(
        gate,
        1, 1, 1,
        texture,
        nil,
        merge_tables(common, {

            model = base .. "_gate",

            walkable = true,

            selection_box = {
                0, 0, 0.375,
                1, 1, 0.625
            },

            collision_box = true,

            collision_height = 1.5,

            on_rightclick = toggle(opened)

        })
    )


    -- Open gate

    engine.register_block(
        opened,
        1, 1, 1,
        texture,
        nil,
        merge_tables(common, {

            model = base .. "_gate_open",

            walkable = false,

            in_creative = false,

            selection_box = {
                0, 0, 0.375,
                1, 1, 0.9375
            },

            drops = gate,

            pick = gate,

            on_rightclick = toggle(gate)

        })
    )

end


-- ============================================================
-- WALL MODELS
-- ============================================================

local function register_wall_models(base, texture)

    -- Center wall post.
    --
    -- 8 pixels wide, full block height.

    model(base .. "_post", texture, {

        box(
            { 4, 0, 4 },
            { 12, 16, 12 },
            "#0"
        )

    })


    -- Connecting wall section.
    --
    -- 6 pixels wide and 14 pixels tall.
    -- Extends into the central post.

    model(base .. "_arm", texture, {

        box(
            { 5, 0, 0 },
            { 11, 14, 8 },
            "#0",
            {
                north = true,
                south = true
            }
        )

    })

end


-- ============================================================
-- REGISTER WALL
-- ============================================================

function F.register_wall(name, def)

    def = def or {}

    local texture = assert(
        def.texture,
        "Wall requires a texture: " .. name
    )

    local base = name:gsub(":", "_")

    register_wall_models(base, texture)


    engine.register_block(
        name,
        0.5, 1.0, 0.5,
        texture,
        nil,
        {

            description = def.description or name,

            model = base .. "_post",

            connect_model = base .. "_arm",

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

            tool = "pickaxe",

            walkable = true,

            groups = {
                wall = 1,
                stone = 1
            }

        }
    )

end


-- ============================================================
-- IRON BAR MODELS
-- ============================================================

local function register_bar_models(base, texture)

    local function face(u0, v0, u1, v1)

        return {
            texture = "#0",

            uv = {
                u0, v0,
                u1, v1
            }
        }

    end


    -- Empty model for vertical connections.

    model(base .. "_none", texture, {})


    -- ========================================================
    -- CENTER POST
    -- ========================================================

    model(base .. "_post", texture, {

        {

            from = { 7, 0, 7 },

            to = { 9, 16, 9 },

            faces = {

                north = face(7, 0, 9, 16),

                south = face(7, 0, 9, 16),

                east = face(7, 0, 9, 16),

                west = face(7, 0, 9, 16),

                up = face(7, 7, 9, 9),

                down = face(7, 7, 9, 9)

            }

        }

    })


    -- ========================================================
    -- CONNECTING BAR
    -- ========================================================

    model(base .. "_arm", texture, {

        {

            from = { 7, 0, 0 },

            to = { 9, 16, 8 },

            faces = {

                east = face(
                    0, 0,
                    8, 16
                ),

                west = face(
                    0, 0,
                    8, 16
                ),

                up = face(
                    7, 0,
                    9, 8
                ),

                down = face(
                    7, 0,
                    9, 8
                )

            }

        }

    })

end


-- ============================================================
-- REGISTER IRON BARS
-- ============================================================

function F.register_bars(name, def)

    def = def or {}

    local texture = assert(
        def.texture,
        "Iron bars require a texture: " .. name
    )

    local base = name:gsub(":", "_")

    register_bar_models(base, texture)


    engine.register_block(
        name,
        0.2, 1.0, 0.2,
        texture,
        nil,
        {

            description = def.description or name,

            inventory_image = def.inventory_image,

            placeable = true,

            model = base .. "_post",

            connect_model = base .. "_arm",

            connect_models = {
                up = base .. "_none",
                down = base .. "_none"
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

            tool = "pickaxe",

            transparent = true,

            walkable = true,

            groups = {
                bars = 1,
                metal = 1
            }

        }
    )

end


-- ============================================================
-- GLASS PANE COMPATIBILITY
-- ============================================================

-- Glass panes are registered by core_blocks/panes.lua.
--
-- This wrapper keeps older mods compatible.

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
-- REGISTER WOODEN FENCES AND GATES
-- ============================================================

for _, wood in ipairs(woods) do

    local id = wood[1]
    local label = wood[2]
    local texture = wood[3]

    F.register_fence(
        "fence_" .. id,
        {
            texture = texture,
            description = label .. " Fence"
        }
    )

end


-- ============================================================
-- REGISTER STONE WALLS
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


            -- 2 planks + 4 sticks = 1 fence gate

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