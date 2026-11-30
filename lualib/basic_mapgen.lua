local M = {}

local floor = math.floor
local sin = math.sin
local abs = math.abs
local max = math.max
local min = math.min

local function finite(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function M.install(engine)
    local biomes = {}
    local biome_indices = {}
    local biomes_dirty = true
    local world_seed = 0
    local seed_offset_x, seed_offset_z = 0, 0
    local generator_installed = false
    local mod_mapgen_style
    local superflat_layers
    local superflat_version = 0

    engine._basic_mapgen_biomes = biomes

    local function read_world_option(name)
        if type(engine.get_storage) ~= "function" then return nil end
        return engine.get_storage("world:" .. name)
    end

    local function saved_raw()
        local value = read_world_option("mapgen_style")
        if type(value) == "string" and value ~= "" then return value end
        return nil
    end
    -- The style the world forces on the generator. "normal" is what the New World screen saves when you leave the
    -- style alone: it means no override (the game's own generate_chunk, or the style the mod chose), so it is
    -- none here - for a new world and for a save that already has it. "superflat", "v6" and "v7" are authoritative.
    local function saved_style()
        local value = saved_raw()
        if value == nil or value == "normal" then return nil end
        return value
    end

    local function saved_style()
        local value = saved_raw()
        if value == nil or value == "normal" then return nil end
        return value
    end

    local function current_style()
        return saved_style() or mod_mapgen_style
    end

    local function is_flat()
        return current_style() == "superflat"
    end

    engine.set_mapgen_style = function(style)
        if generator_installed then
            return false, "the simple mapgen is already installed"
        end
        if style == "normal" then
            -- "normal" is no override: whatever the game's mod chose stays (clearing it left a world with no
            -- generator at all - empty chunks, and the player fell through)
            return true
        end
        if style ~= "v6" and style ~= "v7" and style ~= "superflat" then
            return false, "mapgen style must be 'v6', 'v7' or 'superflat'"
        end

        mod_mapgen_style = style

        local saved = saved_style()
        if saved then
            if saved ~= style then return true, saved end
            return true
        end

        if type(engine.set_storage) == "function" and saved_raw() == nil then
            engine.set_storage("world:mapgen_style", style)
        end

        return true
    end

    engine.set_superflat_layers = function(layers)
        if type(layers) ~= "table" or #layers == 0 or #layers > 16 then
            return false, "superflat layers must contain 1 to 16 entries"
        end
        local validated, total = {}, 0
        for i, layer in ipairs(layers) do
            if type(layer) ~= "table" or type(layer.node) ~= "string" or
                not layer.node:match("^[%w_:%-%.]+$") then
                return false, "layer " .. i .. " needs a valid node name"
            end
            if not finite(layer.depth) or layer.depth < 1 or layer.depth > 256 or
                layer.depth ~= floor(layer.depth) then
                return false, "layer " .. i .. " depth must be a whole number from 1 to 256"
            end
            total = total + layer.depth
            if total > 256 then return false, "superflat layers cannot exceed 256 blocks total" end
            validated[i] = { node = layer.node, depth = layer.depth }
        end
        superflat_layers = validated
        superflat_version = superflat_version + 1
        return true
    end

    engine.register_biome = function(def)
        if type(def) ~= "table" then
            return false, "expected a biome definition table"
        end
        if type(def.name) ~= "string" or def.name == "" then
            return false, "biome name must be a non-empty string"
        end
        if type(def.node_top) ~= "string" or def.node_top == "" then
            return false, "node_top must be a non-empty block name"
        end

        local function number_field(key, default, minimum, maximum)
            local value = def[key]
            if value == nil then value = default end
            if not finite(value) or value < minimum or value > maximum then
                return nil, key .. " must be a number from " .. minimum .. " to " .. maximum
            end
            return value
        end

        local function string_field(key, default)
            local value = def[key]
            if value == nil then value = default end
            if type(value) ~= "string" or value == "" then
                return nil, key .. " must be a non-empty block name"
            end
            return value
        end

        local filler, err = string_field("node_filler", "dirt")
        if not filler then return false, err end
        local stone
        stone, err = string_field("node_stone", "stone")
        if not stone then return false, err end
        local water
        water, err = string_field("node_water", "water")
        if not water then return false, err end

        local depth_top
        depth_top, err = number_field("depth_top", 1, 1, 64)
        if not depth_top then return false, err end
        local depth_filler
        depth_filler, err = number_field("depth_filler", 3, 0, 64)
        if not depth_filler then return false, err end
        local heat
        heat, err = number_field("heat_point", 50, 0, 100)
        if not heat then return false, err end
        local humidity
        humidity, err = number_field("humidity_point", 50, 0, 100)
        if not humidity then return false, err end
        local y_min
        y_min, err = number_field("y_min", 0, 0, 255)
        if not y_min then return false, err end
        local y_max
        y_max, err = number_field("y_max", 255, 0, 255)
        if not y_max then return false, err end
        if y_min > y_max then return false, "y_min must not be greater than y_max" end

        local biome = {
            name = def.name,
            node_top = def.node_top,
            node_filler = filler,
            node_stone = stone,
            node_water = water,
            depth_top = depth_top,
            depth_filler = depth_filler,
            heat_point = heat,
            humidity_point = humidity,
            y_min = y_min,
            y_max = y_max
        }

        local index = biome_indices[biome.name]
        if index then
            biomes[index] = biome
        else
            biomes[#biomes + 1] = biome
            biome_indices[biome.name] = #biomes
        end
        biomes_dirty = true
        return true
    end

    local function update_seed(seed)
        world_seed = finite(seed) and seed or 0
        local s1 = sin(world_seed * 0.00137) * 10000
        local s2 = sin(world_seed * 0.00293 + 1.7) * 10000
        seed_offset_x = s1 - floor(s1)
        seed_offset_z = s2 - floor(s2)
    end

    local function hash(x, z, salt)
        local value = sin((x + seed_offset_x) * 12.9898 +
                          (z + seed_offset_z) * 78.233 + salt) * 43758.5453
        return value - floor(value)
    end

    local function value_noise(x, z, salt)
        local ix, iz = floor(x), floor(z)
        local fx, fz = x - ix, z - iz
        fx = fx * fx * fx * (fx * (fx * 6 - 15) + 10)
        fz = fz * fz * fz * (fz * (fz * 6 - 15) + 10)
        local n00 = hash(ix, iz, salt)
        local n10 = hash(ix + 1, iz, salt)
        local n01 = hash(ix, iz + 1, salt)
        local n11 = hash(ix + 1, iz + 1, salt)
        local a = n00 + (n10 - n00) * fx
        local b = n01 + (n11 - n01) * fx
        return a + (b - a) * fz
    end

    local function surface_height(x, z)
        local broad = value_noise(x * 0.003, z * 0.003, 17) - 0.5
        local detail = value_noise(x * 0.02, z * 0.02, 39) - 0.5
        local height
        if current_style() == "v6" then
            height = 58 + broad * 42 + detail * 14
        else
            local continents = value_noise(x * 0.0015, z * 0.0015, 53) - 0.5
            local ridges = 1 - abs(value_noise(x * 0.004, z * 0.004, 71) - 0.5) * 2
            height = 62 + continents * 70 + ridges * 38 + detail * 12
        end
        return max(1, min(254, floor(height)))
    end

    local function climate(x, z)
        local heat = value_noise(x * 0.0008, z * 0.0008, 101) * 0.7 +
                     value_noise(x * 0.003, z * 0.003, 103) * 0.3
        local humidity = value_noise(x * 0.0008, z * 0.0008, 211) * 0.7 +
                         value_noise(x * 0.003, z * 0.003, 223) * 0.3
        return heat * 100, humidity * 100
    end

    local function choose_biome(x, z)
        local height = surface_height(x, z)
        local heat, humidity = climate(x, z)
        local chosen, best_score

        local function consider(biome, require_height)
            if require_height and (height < biome.y_min or height > biome.y_max) then return end
            local dh = heat - biome.heat_point
            local du = humidity - biome.humidity_point
            local score = dh * dh + du * du
            if not best_score or score < best_score then
                chosen, best_score = biome, score
            end
        end

        for _, biome in ipairs(biomes) do consider(biome, true) end
        if not chosen then
            for _, biome in ipairs(biomes) do consider(biome, false) end
        end
        return chosen
    end

    local function resolve_block(name)
        local id = engine.get_block_id(name)
        if type(id) == "number" and id > 0 then return id end
        return nil
    end

    local function selected_superflat_layers()
        local encoded = read_world_option("mapgen_layers")
        local layers = {}
        if type(encoded) == "string" and encoded ~= "" then
            for entry in encoded:gmatch("[^,]+") do
                local node, depth = entry:match("^(.-):(%d+)$")
                if not node or not node:match("^[%w_:%-%.]+$") then
                    return nil, "invalid superflat layer '" .. entry .. "'"
                end
                layers[#layers + 1] = { node = node, depth = tonumber(depth) }
                if #layers > 16 then return nil, "superflat layers cannot contain more than 16 entries" end
            end
        elseif superflat_layers then
            for i, layer in ipairs(superflat_layers) do
                layers[i] = { node = layer.node, depth = layer.depth }
            end
        else
            layers = {
                { node = "grass", depth = 1 },
                { node = "dirt", depth = 3 },
                { node = "bedrock", depth = 1 }
            }
        end

        if #layers == 0 then return nil, "superflat needs at least one layer" end
        local total = 0
        for i, layer in ipairs(layers) do
            if not layer.depth or layer.depth < 1 or layer.depth > 256 or layer.depth ~= floor(layer.depth) then
                return nil, "layer " .. i .. " depth must be a whole number from 1 to 256"
            end
            total = total + layer.depth
            if total > 256 then return nil, "superflat layers cannot exceed 256 blocks total" end
            layer.id = (layer.node == "air") and 0 or resolve_block(layer.node)
            if not layer.id then
                return nil, "superflat layer " .. i .. " references missing block '" .. layer.node .. "'"
            end
        end
        return layers, total
    end

    local FLAT_BIOMES = {
        plains         = { grass = { 145, 189, 89 },  foliage = { 119, 171, 47 } },
        forest         = { grass = { 121, 192, 90 },  foliage = { 78, 156, 51 } },
        birch_forest   = { grass = { 136, 187, 103 }, foliage = { 107, 169, 64 } },
        taiga          = { grass = { 134, 183, 131 }, foliage = { 104, 164, 100 } },
        snowy_plains   = { grass = { 128, 180, 151 }, foliage = { 96, 161, 123 }, cold = true },
        desert         = { grass = { 191, 183, 85 },  foliage = { 174, 164, 42 } },
        savanna        = { grass = { 191, 183, 85 },  foliage = { 174, 164, 42 } },
        jungle         = { grass = { 89, 201, 60 },   foliage = { 48, 187, 11 } },
        swamp          = { grass = { 106, 112, 57 },  foliage = { 106, 112, 57 } },
        ocean          = { grass = { 142, 185, 113 }, foliage = { 113, 167, 77 } },
        the_void       = { grass = { 145, 189, 89 },  foliage = { 119, 171, 47 } },
    }

    local function flat_biome_name()
        local name = read_world_option("mapgen_flat_biome")
        if type(name) == "string" and FLAT_BIOMES[name] then return name end
        return "plains"
    end

    -- ---- superflat ----
    local flat_key, flat_layers, flat_total, flat_error
    local function flat_state()
        local key = tostring(read_world_option("mapgen_layers") or "") .. "\0" .. tostring(superflat_version)
        if key ~= flat_key or (not flat_layers and not flat_error) then
            flat_key = key
            flat_layers, flat_total = selected_superflat_layers()
            flat_error = (not flat_layers) and flat_total or nil
        end
        if not flat_layers then return nil, flat_error end
        return flat_layers, flat_total
    end

    local function generate_flat(chunk, layers)
        for lx = 0, 15 do
            for lz = 0, 15 do
                local y = 0
                for i = #layers, 1, -1 do
                    local layer = layers[i]
                    for _ = 1, layer.depth do
                        chunk:set_block(lx, y, lz, layer.id)
                        y = y + 1
                    end
                end
            end
        end
    end

    -- ---- simple biome generator (v6 / v7) ----
    local biome_generator, biome_error
    local function build_biome_generator()
        local style = current_style()
        if style ~= "v6" and style ~= "v7" then return nil, nil end

        if not biomes_dirty and (biome_generator or biome_error) then
            return biome_generator, biome_error
        end

        biome_generator, biome_error = nil, nil
        if #biomes == 0 then
            biome_error = "no biomes were registered"
            return nil, biome_error
        end

        local bedrock = resolve_block("bedrock")
        for _, biome in ipairs(biomes) do
            biome.ids = {
                top = resolve_block(biome.node_top),
                filler = resolve_block(biome.node_filler),
                stone = resolve_block(biome.node_stone),
                water = resolve_block(biome.node_water)
            }
            for _, field in ipairs({ "top", "filler", "stone" }) do
                if not biome.ids[field] then
                    biome_error = "biome '" .. biome.name .. "' references missing node_" .. field .. " '" .. biome["node_" .. field] .. "'"
                    return nil, biome_error
                end
            end
        end

        biomes_dirty = false
        biome_generator = function(chunk, chunk_x, chunk_z)
            for lx = 0, 15 do
                for lz = 0, 15 do
                    local wx, wz = chunk_x * 16 + lx, chunk_z * 16 + lz
                    local height = surface_height(wx, wz)
                    local biome = choose_biome(wx, wz)
                    local ids = biome.ids
                    for y = 0, height do
                        local id
                        if y == 0 and bedrock then
                            id = bedrock
                        elseif y > height - biome.depth_top then
                            id = ids.top
                        elseif y > height - biome.depth_top - biome.depth_filler then
                            id = ids.filler
                        else
                            id = ids.stone
                        end
                        chunk:set_block(lx, y, lz, id)
                    end
                    if ids.water and height < 62 then
                        for y = height + 1, 62 do chunk:set_block(lx, y, lz, ids.water) end
                    end
                end
            end
        end
        return biome_generator
    end

    local function wrap_hook(name, flat_fn, fallback)
        local original = _G[name]
        if type(original) ~= "function" and not fallback then return end
        _G[name] = function(...)
            if is_flat() then return flat_fn(...) end
            if type(original) == "function" then return original(...) end
            return fallback(...)
        end
    end

    local wrapped_weather = setmetatable({}, { __mode = "k" })
    local function wrap_weather()
        if type(weather) ~= "table" or type(weather.is_cold) ~= "function" or wrapped_weather[weather.is_cold] then return end
        local original = weather.is_cold
        local function wrapper(...)
            if is_flat() then return FLAT_BIOMES[flat_biome_name()].cold == true end
            return original(...)
        end
        wrapped_weather[wrapper] = true
        weather.is_cold = wrapper
    end

    local function install_simple_mapgen()
        if generator_installed then return true end
        local custom = type(_G.generate_chunk) == "function" and _G.generate_chunk or nil
        local mod_set_seed = _G.set_world_seed

        _G.set_world_seed = function(seed)
            update_seed(seed)
            if type(mod_set_seed) == "function" then return mod_set_seed(seed) end
        end

        wrap_hook("get_biome", function() return flat_biome_name() end, function(x, z)
            if not build_biome_generator() then return "plains" end
            local biome = choose_biome(floor(x), floor(z))
            return biome and biome.name or "plains"
        end)

        local function flat_height()
            local _, total = flat_state()
            return (total or 1) - 1
        end

        -- Only wrap height hooks if the game already defines them (do not invent
        -- a global get_surface_height when no generator provides terrain heights)
        wrap_hook("get_surface_height", flat_height)
        wrap_hook("get_terrain_height", flat_height)
        wrap_hook("get_grass_color", function() local c = FLAT_BIOMES[flat_biome_name()].grass; return c[1], c[2], c[3] end)
        wrap_hook("get_foliage_color", function() local c = FLAT_BIOMES[flat_biome_name()].foliage; return c[1], c[2], c[3] end)

        wrap_weather()
        do
            local previous_update = _G.on_update
            local checked_weather = false
            _G.on_update = function(...)
                if not checked_weather then
                    checked_weather = true
                    wrap_weather()
                end
                if type(previous_update) == "function" then return previous_update(...) end
            end
        end

        _G.generate_chunk = function(chunk, chunk_x, chunk_z, ...)
            if is_flat() then
                local layers, why = flat_state()
                if not layers then error(why, 0) end
                _G._basic_mapgen_disable_caves = true
                if type(_G.get_surface_height) ~= "function" then
                    _G.get_surface_height = flat_height
                end
                return generate_flat(chunk, layers)
            end
            _G._basic_mapgen_disable_caves = false
            if custom then return custom(chunk, chunk_x, chunk_z, ...) end
            local generate, why = build_biome_generator()
            if not generate then
                if why then error(why, 0) end
                return
            end
            return generate(chunk, chunk_x, chunk_z)
        end

        if not custom then _G.terrain_version = _G.terrain_version or 1 end
        generator_installed = true

        if custom then return false, "a custom generate_chunk already exists" end
        if not mod_mapgen_style then return false, "no simple mapgen style was selected" end
        return true
    end

    return {
        install_simple_mapgen = install_simple_mapgen,
        is_simple_mapgen_installed = function() return generator_installed end
    }
end

return M