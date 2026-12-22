-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Village homes (Craft & Ruin): the house designs the Hearthfolk builders choose from, and the order they build them in.
--
-- The designs are JSON FILES in creatures/homes/ (cottage, duplex, lodge, stilt, cavern, sanctum): open one and change it, or drop in a
-- new one. See docs/guides/villager_homes.md for the file format. In short, a design is stacked LAYERS of letters:
--
--     "palette": { "P": "$plank", "G": "$glass", "N": { "block": "$stair", "facing": "north" }, "D": { "door": "$door", "facing": "south" } },
--     "layers":  [ { "phase": "shell", "y": 0, "x0": 0, "z0": 0, "rows": [ ".LCCCL.", ".C...C.", ".LCDCL." ] }, ... ]
--
-- Rows run north to south (z), the letters west to east (x), y = 0 is the first block above the ground, y = -1 the floor. The front
-- of the house faces SOUTH (+z); when the village builds it, the whole design (stairs, doors, logs, beds...) is turned to face the street.
-- Phases are the order the builders work in: found (foundation, floor), shell (walls, windows), scaffold (scaffolding that comes down
-- again at the end), roof, inside (furniture). Beds are listed in "beds" and also count for the village's births.
--
-- From Lua:
--   creatures.homes.register_json(table)   add a design from a decoded table (the same thing a file holds)
--   creatures.homes.register(id, def)      add a design built by code: def = { name, beds, needs = fn(ctx) -> weight|nil, build = fn(B, pal) }
--                                          B.set(phase, x, y, z, name [, spec]), B.fill, B.ring, B.walls, B.hip, B.bed(x, y, z, facing 0..3)
--   creatures.homes.pick(ctx) -> id        ctx = { biome, pop, beds, built, near_water, stone }
--   creatures.homes.make(id, biome) -> { blocks = { {x,y,z,name,spec}... }, beds = { {x,y,z,facing}... }, name }
--   creatures.homes.turn(spec, k)          the block's state turned k quarter turns;  creatures.homes.place(x, y, z, name, spec)  places one
--
-- `$name` in a palette is a MATERIAL: the block for it depends on the biome (desert villages use terracotta, snowy ones spruce) and falls
-- back to something plain when a block isn't in the game: plank plank2 log log2 cobble brick glass bars floor roof thatch fence stair door
-- stool hearth pot rift_wall rift_trim rift_roof rift_crystal. A plain block name ("cobble", "mymod:statue") is used as it is.
local C = creatures
if not C then return end
local H = { templates = {}, order = {} }
C.homes = H
local ok_json, json = pcall(require, "json")

local function have(name) return engine.get_block_id and engine.get_block_id(name) ~= 0 end


-- ---------------------------------------------------------------------------------------------------------------------------
-- Materials
-- ---------------------------------------------------------------------------------------------------------------------------
local BASE = { plank = "planks_oak", plank2 = "planks_spruce", log = "log_oak", log2 = "log_spruce", cobble = "cobble", brick = "stonebricks",
               glass = "glass_pane", bars = "iron_bars", floor = "planks_oak", roof = "planks_spruce", thatch = "wool_yellow",
               fence = "fence_oak", rift_wall = "rift:riftstone_bricks", rift_trim = "rift:riftstone", rift_roof = "rift:timber_planks",
               rift_crystal = "rift:cluster", stair = "stairs_oak", stair2 = "stairs_spruce", slab = "slab_oak", slab2 = "slab_spruce", cobble_slab = "slab_stone", cobble_stair = "stairs_stone", door = "door_oak", stool = "workbench", hearth = "blacksmith:furnace", pot = "furnishings:pot_flower_tulip_red" }
local FALLBACK = { stairs_oak = "planks_oak", stairs_spruce = "planks_spruce", slab_oak = "planks_oak", slab_spruce = "planks_spruce",
                   slab_stone = "cobble", stairs_stone = "cobble", glass_pane = "glass", iron_bars = "fence_oak", wool_yellow = "planks_birch", ["rift:riftstone_bricks"] = "stonebricks",
                   ["rift:riftstone"] = "cobble", ["rift:timber_planks"] = "planks_dark_oak", ["rift:cluster"] = "glass",
                   ["blacksmith:furnace"] = "cobble", ["furnishings:pot_flower_tulip_red"] = "air", fence_oak = "planks_oak", workbench = "planks_oak" }
local SWAPS = {
    desert = { plank = "terracotta_yellow", plank2 = "terracotta_orange", log = "terracotta_orange", log2 = "terracotta_orange",
               floor = "terracotta_yellow", roof = "terracotta_orange", cobble = "sand", brick = "terracotta_yellow" },
    badlands = { plank = "terracotta_orange", plank2 = "terracotta_yellow", log = "terracotta_yellow", log2 = "terracotta_yellow", roof = "terracotta_yellow" },
    taiga = { stair = "stairs_spruce", slab = "slab_spruce", plank = "planks_spruce", plank2 = "planks_dark_oak", log = "log_spruce", log2 = "log_spruce", floor = "planks_spruce", roof = "planks_dark_oak" },
    snowy_plains = { stair = "stairs_spruce", slab = "slab_spruce", plank = "planks_spruce", plank2 = "planks_dark_oak", log = "log_spruce", log2 = "log_spruce", floor = "planks_spruce", roof = "planks_dark_oak" },
    savanna = { plank = "planks_acacia", plank2 = "planks_acacia", log = "log_acacia", log2 = "log_acacia", floor = "planks_acacia", roof = "planks_acacia" },
    jungle = { stair = "stairs_jungle", slab = "slab_jungle", plank = "planks_jungle", plank2 = "planks_jungle", log = "log_jungle", log2 = "log_jungle", floor = "planks_jungle", roof = "planks_jungle" },
}
local function make_pal(biome)
    local sw = SWAPS[biome or ""] or {}
    return function(key)
        if key:sub(1, 1) == "$" then key = key:sub(2) end
        local n = sw[key] or BASE[key] or key
        if n ~= "air" and not have(n) then n = FALLBACK[n] or "planks_oak" end
        if n ~= "air" and not have(n) then n = "planks_oak" end
        return n
    end
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- The builder
-- ---------------------------------------------------------------------------------------------------------------------------
local PHASES = { "found", "shell", "scaffold", "roof", "inside", "clean" }
local function new_builder()
    local B = { ph = {}, beds = {}, scaff = {}, top = 0 }
    for _, p in ipairs(PHASES) do B.ph[p] = {} end
    function B.set(ph, x, y, z, n, spec) local l = B.ph[ph]; l[#l + 1] = { x, y, z, n, spec } end
    function B.fill(ph, x0, y0, z0, x1, y1, z1, n)
        for y = y0, y1 do for x = x0, x1 do for z = z0, z1 do B.set(ph, x, y, z, n) end end end
    end
    function B.ring(ph, x0, z0, x1, z1, y, n)
        for x = x0, x1 do for z = z0, z1 do if x == x0 or x == x1 or z == z0 or z == z1 then B.set(ph, x, y, z, n) end end end
    end
    function B.walls(ph, x0, z0, x1, z1, ya, yb, n) for y = ya, yb do B.ring(ph, x0, z0, x1, z1, y, n) end end
    -- A hip roof: the first layer is a full ceiling (with the overhang), each layer above is a ring one block further in.
    function B.hip(ph, x0, z0, x1, z1, y, n)
        B.fill(ph, x0, y, z0, x1, y, z1, n)
        local i = 1
        while x0 + i <= x1 - i and z0 + i <= z1 - i do
            local a, b, c, d = x0 + i, z0 + i, x1 - i, z1 - i
            if a == c or b == d then B.fill(ph, a, y + i, b, c, y + i, d, n) else B.ring(ph, a, b, c, d, y + i, n) end
            i = i + 1
        end
        if x0 + i <= x1 - i or z0 + i <= z1 - i then       -- an odd strip is left: close the ridge
            B.fill(ph, math.min(x0 + i, x1 - i + 0), y + i, math.min(z0 + i, z1 - i + 0), math.max(x0 + i, x1 - i), y + i, math.max(z0 + i, z1 - i), n)
        end
        B.top = math.max(B.top, y + i)
    end
    -- scaffolding round the building: a pole in each corner and a platform ring at the top of the walls
    function B.scaffold(x0, z0, x1, z1, height)
        local sx0, sz0, sx1, sz1 = x0 - 1, z0 - 1, x1 + 1, z1 + 1
        for _, c in ipairs({ { sx0, sz0 }, { sx1, sz0 }, { sx0, sz1 }, { sx1, sz1 } }) do
            for y = 0, height do B.set("scaffold", c[1], y, c[2], "scaffolding"); B.scaff[#B.scaff + 1] = { c[1], y, c[2] } end
        end
        for x = sx0, sx1 do for z = sz0, sz1 do
            if (x == sx0 or x == sx1 or z == sz0 or z == sz1) and not ((x == sx0 or x == sx1) and (z == sz0 or z == sz1)) and ((x + z) % 2 == 0) then
                B.set("scaffold", x, height, z, "scaffolding"); B.scaff[#B.scaff + 1] = { x, height, z }
            end
        end end
    end
    function B.bed(x, y, z, facing) B.beds[#B.beds + 1] = { x, y, z, facing } end
    function B.finish()
        -- (the spec says "only if it still is scaffolding": a block of the house built at the same spot afterwards must stay)
        for i = #B.scaff, 1, -1 do local s = B.scaff[i]; B.set("clean", s[1], s[2], s[3], "air", { kind = "unscaffold" }) end   -- top first
        local out = {}
        for _, p in ipairs(PHASES) do for _, e in ipairs(B.ph[p]) do out[#out + 1] = e end end
        return out
    end
    return B
end


-- ---------------------------------------------------------------------------------------------------------------------------
-- Facing, turning, placing
-- ---------------------------------------------------------------------------------------------------------------------------
local FACES = { "north", "east", "south", "west" }
local FACE_NO = { north = 0, east = 1, south = 2, west = 3 }
local function turn_name(f, k) if FACE_NO[f] then return FACES[(FACE_NO[f] + k) % 4 + 1] end return f end

--- creatures.homes.turn(spec, k) -> the block's extra state turned k quarter turns clockwise (seen from above)
function H.turn(spec, k)
    if not spec then return nil end
    local out = {}
    for key, val in pairs(spec) do out[key] = val end
    if out.kind == "state" then
        out.state = {}
        for key, val in pairs(spec.state) do out.state[key] = val end
        local st = out.state
        if st.facing then st.facing = turn_name(st.facing, k) end
        if st.axis and k % 2 == 1 then st.axis = (st.axis == "x") and "z" or (st.axis == "z" and "x" or st.axis) end
    elseif out.kind == "door" then
        out.facing = (out.facing + k) % 4
    end
    return out
end

--- creatures.homes.place(x, y, z, name, spec): put one block of a design into the world (a stair with its facing, a door with both halves)
function H.place(x, y, z, name, spec)
    if spec and spec.kind == "unscaffold" then       -- (taking scaffolding down never removes a block of the house)
        if engine.get_block_name(x, y, z) == "scaffolding" then engine.set_block(x, y, z, "air") end
        return
    end
    if not spec then engine.set_block(x, y, z, name); return end    if spec.kind == "state" then
        if engine.place_block then engine.place_block(x, y, z, name, spec.state) else engine.set_block(x, y, z, name) end
    elseif spec.kind == "door" then
        engine.set_block(x, y, z, "air"); engine.set_block(x, y + 1, z, "air")
        local meta_extra = spec.hinge_right and 16 or 0
        if engine.place_multiblock and engine.place_multiblock(name, x, y, z, spec.facing, meta_extra) then
            if spec.open and doors and doors.set_open then doors.set_open(x, y, z, true) end
        else engine.set_block(x, y, z, "air") end
    else
        engine.set_block(x, y, z, name)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- JSON designs
-- ---------------------------------------------------------------------------------------------------------------------------
local PHASE_OK = {}
for _, p in ipairs(PHASES) do PHASE_OK[p] = true end

-- A palette entry becomes (block name, spec): "air", "$plank", "cobble" or a table with block / door / bed
local function resolve(entry, pal)
    if type(entry) == "string" then return pal(entry), nil end
    if type(entry) ~= "table" then return nil end
    if entry.door then
        return pal(entry.door), { kind = "door", facing = FACE_NO[entry.facing or "south"] or 2, hinge_right = entry.hinge == "right", open = entry.open == true }
    end
    local state = {}
    for key, val in pairs(entry) do if key ~= "block" then state[key] = val end end
    return pal(entry.block or "air"), (next(state) and { kind = "state", state = state } or nil)
end

local function compile(def)
    return function(B, pal)
        local P = def.palette or {}
        for _, L in ipairs(def.layers or {}) do
            local ph = L.phase or "shell"
            if not PHASE_OK[ph] or ph == "clean" then
                print("[Homes] " .. tostring(def.id) .. ": unknown phase '" .. tostring(ph) .. "' (use found, shell, scaffold, roof, inside)")
            else
                for r, row in ipairs(L.rows or {}) do
                    for c = 1, #row do
                        local ch = row:sub(c, c)
                        if ch ~= "." and ch ~= " " then
                            if P[ch] == nil then
                                print("[Homes] " .. tostring(def.id) .. ": letter '" .. ch .. "' is not in the palette")
                                P[ch] = "air"
                            end
                            local x, z = (L.x0 or 0) + c - 1, (L.z0 or 0) + r - 1
                            local name, spec = resolve(P[ch], pal)
                            if name then
                                B.set(ph, x, L.y or 0, z, name, spec)
                                if ph == "scaffold" and name ~= "air" then B.scaff[#B.scaff + 1] = { x, L.y or 0, z } end
                            end
                        end
                    end
                end
            end
        end
        for _, b in ipairs(def.beds or {}) do B.bed(b.x, b.y, b.z, FACE_NO[b.facing or "south"] or 2) end
    end
end

local function needs_of(def)
    return function(c)
        local w = def.weight or 1
        if def.biomes and def.biomes[c.biome or ""] then w = def.biomes[c.biome] end
        local r = def.requires or {}
        if r.near_water and not c.near_water then return nil end
        if r.stone and not c.stone then return nil end
        if r.rift_blocks and not have("rift:riftstone_bricks") then return nil end
        if r.min_population and (c.pop or 0) < r.min_population then return nil end
        if r.min_built and (c.built or 0) < r.min_built then return nil end
        if def.chance and math.random() >= def.chance then return nil end
        return w
    end
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Registering, choosing
-- ---------------------------------------------------------------------------------------------------------------------------
--- creatures.homes.register(id, { name, beds, needs = function(ctx) -> weight|nil, build = function(B, pal) })
function H.register(id, def)
    if not H.templates[id] then H.order[#H.order + 1] = id end
    H.templates[id] = def
end

--- creatures.homes.register_json(table): a design as the JSON files hold it (see docs/guides/villager_homes.md)
function H.register_json(def)
    if type(def) ~= "table" or not def.id then print("[Homes] a design needs an \"id\""); return false end
    H.register(def.id, { name = def.name or def.id, beds = #(def.beds or {}), needs = needs_of(def), build = compile(def), json = def })
    return true
end

-- the six designs that come with the game; add your own file name to homes/index.json
local function load_files()
    if not (ok_json and engine.read_mod_file) then print("[Homes] cannot read the JSON designs (no json library)"); return end
    local idx_text = engine.read_mod_file("homes/index.json")
    local idx = idx_text and json.decode(idx_text)
    for _, id in ipairs(idx and idx.templates or {}) do
        local text, why = engine.read_mod_file("homes/" .. id .. ".json")
        local def, err = nil, why
        if text then def, err = json.decode(text) end
        if def then H.register_json(def) else print("[Homes] homes/" .. id .. ".json: " .. tostring(err)) end
    end
end
load_files()

function H.pick(ctx)
    local total, list = 0, {}
    for _, id in ipairs(H.order) do
        local w = H.templates[id].needs and H.templates[id].needs(ctx)
        if w and w > 0 then list[#list + 1] = { id, w }; total = total + w end
    end
    if total == 0 then return H.templates.cottage and "cottage" or H.order[1] end
    local r = math.random() * total
    for _, e in ipairs(list) do r = r - e[2]; if r <= 0 then return e[1] end end
    return list[#list][1]
end

--- creatures.homes.make(id, biome) -> { blocks = {{x,y,z,name,spec},...} in building order, beds = {{x,y,z,facing},...}, nbeds, name }
function H.make(id, biome, raw)
    local t = H.templates[id] or H.templates[H.order[1]]
    local B = new_builder()
    t.build(B, raw and function(k) return "$" .. k end or make_pal(biome))
    return { blocks = B.finish(), beds = B.beds, nbeds = #B.beds, name = t.name, id = id, phases = B.ph }
end
