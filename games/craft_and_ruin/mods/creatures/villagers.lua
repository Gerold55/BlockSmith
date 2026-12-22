-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Hearthfolk: villagers who run a town.
--
--   * A group of Hearthfolk that finds itself on open ground founds a village (a centre, a stockpile, a plan).
--   * Foragers fell trees (and replant), farmers tend real wheat plots (harvesting ripe wheat and replanting),
--     builders put up the buildings block by block (walking to the site first), guards chase off monsters, and
--     they sleep in their beds at night.
--   * The village looks at what it needs and picks the next project: a well first, then houses when there are more
--     people than beds, a farm when food runs short, a watchtower when it's big. New plots spiral out from the centre,
--     on level ground, facing the street. When beds are free and food is in store, children are born and grow up.
--   * Villages and their stock are saved with the world (storage "creatures:villages").
--
--   creatures.villages -> table of villages;  creatures.found_village(x, y, z)
local C = creatures
if not (entities and entities.register) then return end
local random, floor, sqrt, abs = math.random, math.floor, math.sqrt, math.abs

local PROFS = { "farmer", "builder", "forager", "guard", "elder" }
local COST = { house = 30, farm = 14, well = 16, tower = 40 }
local CELL = 9                                    -- plots are 9x9 blocks, laid out on a grid round the centre
local LOGS = { log_oak = 1, log_birch = 1, log_spruce = 1, log_jungle = 1, log_acacia = 1 }
local FOOD_USE = 1 / 90                           -- food a villager eats per second

local V = { list = {}, nextid = 1 }
C.villages = V.list

-- ---------------------------------------------------------------------------
-- Saving
-- ---------------------------------------------------------------------------
local function save()
    if not engine.set_storage then return end
    local out = {}
    for _, v in pairs(V.list) do
        local cells = {}
        for k, st in pairs(v.cells) do cells[#cells + 1] = k .. ":" .. st end
        local houses = {}
        for _, h in ipairs(v.houses) do houses[#houses + 1] = string.format("%d,%d,%d,%d", h[1], h[2], h[3], h[4] or 0) end
        local farms = {}
        for _, f in ipairs(v.farms) do farms[#farms + 1] = string.format("%d,%d,%d", f[1], f[2], f[3]) end
        out[#out + 1] = table.concat({ v.id, v.cx, v.cy, v.cz, floor(v.planks), floor(v.food), v.beds, v.built, v.spiral,
            table.concat(cells, ";"), table.concat(houses, ";"), table.concat(farms, ";"), v.name }, "|")
    end
    engine.set_storage("creatures:villages", table.concat(out, "\n"))
end
local function load()
    V.list = {}; C.villages = V.list; V.nextid = 1
    local s = engine.get_storage and engine.get_storage("creatures:villages")
    if not s or s == "" then return end
    for line in s:gmatch("[^\n]+") do
        local f = {}
        for part in (line .. "|"):gmatch("([^|]*)|") do f[#f + 1] = part end
        local v = { id = tonumber(f[1]), cx = tonumber(f[2]), cy = tonumber(f[3]), cz = tonumber(f[4]), planks = tonumber(f[5]) or 0,
                    food = tonumber(f[6]) or 0, beds = tonumber(f[7]) or 0, built = tonumber(f[8]) or 0, spiral = tonumber(f[9]) or 0,
                    cells = {}, houses = {}, farms = {}, name = f[13] ~= "" and f[13] or "Hearthfolk Village", born = 0, project = nil }
        for k, st in (f[10] or ""):gmatch("([%-%d,]+):(%a+)") do v.cells[k] = st end
        for a, b, c, d in (f[11] or ""):gmatch("(%-?%d+),(%-?%d+),(%-?%d+),(%-?%d+)") do v.houses[#v.houses + 1] = { tonumber(a), tonumber(b), tonumber(c), tonumber(d) } end
        for a, b, c in (f[12] or ""):gmatch("(%-?%d+),(%-?%d+),(%-?%d+)") do v.farms[#v.farms + 1] = { tonumber(a), tonumber(b), tonumber(c) } end
        if v.id then V.list[v.id] = v; V.nextid = math.max(V.nextid, v.id + 1) end
    end
end
V.save, V.load = save, load

local NAMES = { "Ashford", "Brindle", "Copperfield", "Dunmere", "Eldergrove", "Fernhollow", "Greywater", "Hearthstone", "Ivywick", "Juniper Hill", "Kettlebrook", "Larkspur", "Mossbury", "Nettlewood", "Oakhaven", "Pebblemere", "Quillfeather", "Rookwood", "Stonebridge", "Thistledown" }

function C.found_village(x, y, z)
    local v = { id = V.nextid, cx = floor(x), cy = floor(y), cz = floor(z), planks = 70, food = 12, beds = 0, built = 0, spiral = 0,
                cells = { ["0,0"] = "well" }, houses = {}, farms = {}, born = 0, name = NAMES[random(#NAMES)] .. (random() < 0.5 and "" or " " .. random(2, 9)) }
    V.nextid = V.nextid + 1
    V.list[v.id] = v
    V.queue_well(v)
    save()
    return v
end

local function nearest_village(x, z, maxd)
    local best, bd
    for _, v in pairs(V.list) do
        local d = sqrt((v.cx - x) ^ 2 + (v.cz - z) ^ 2)
        if d <= maxd and (not bd or d < bd) then best, bd = v, d end
    end
    return best, bd
end

-- ---------------------------------------------------------------------------
-- Blueprints: lists of { dx, dy, dz, block } (dy 0 = standing level) for a plot, plus where the builder stands
-- ---------------------------------------------------------------------------
local function rot(dx, dz, k)               -- turn a local offset k quarter turns (so the front faces the street)
    for _ = 1, k % 4 do dx, dz = -dz, dx end
    return dx, dz
end

local function house_blocks()
    local b = {}
    local function add(x, y, z, n) b[#b + 1] = { x, y, z, n } end
    for x = 0, 4 do for z = 0, 4 do add(x, -1, z, "planks_oak") end end             -- floor
    for y = 0, 3 do
        for x = 0, 4 do for z = 0, 4 do
            local edge = x == 0 or x == 4 or z == 0 or z == 4
            if edge then
                local corner = (x == 0 or x == 4) and (z == 0 or z == 4)
                local door = (x == 2 and z == 4 and y <= 1)
                local window = (y == 1 or y == 2) and ((x == 0 and z == 2) or (x == 4 and z == 2) or (z == 0 and x == 2))
                if door or (window and y == 1) then add(x, y, z, "air")
                elseif corner then add(x, y, z, "log_oak")
                else add(x, y, z, "planks_oak") end
            end
        end end
    end
    for x = -1, 5 do for z = -1, 5 do add(x, 4, z, (x >= 0 and x <= 4 and z >= 0 and z <= 4) and "planks_spruce" or "planks_spruce") end end
    for x = 1, 3 do for z = 1, 3 do add(x, 5, z, "planks_spruce") end end
    add(3, 0, 1, "workbench")
    return b
end
local function farm_blocks()
    local b = {}
    for x = 0, 6 do for z = 0, 6 do
        if x == 3 and z == 3 then b[#b + 1] = { x, -1, z, "water" }
        else
            b[#b + 1] = { x, -1, z, "farmland_wet" }
            b[#b + 1] = { x, 0, z, "wheat_stage_0" }
        end
    end end
    for x = -1, 7 do for z = -1, 7 do
        if x == -1 or x == 7 or z == -1 or z == 7 then b[#b + 1] = { x, 0, z, (x + z) % 2 == 0 and "planks_oak" or "air" } end
    end end
    return b
end
local function well_blocks()
    local b = {}
    for x = 0, 4 do for z = 0, 4 do b[#b + 1] = { x, -1, z, "cobble" } end end                 -- little plaza
    for x = 1, 3 do for z = 1, 3 do b[#b + 1] = { x, 0, z, (x == 2 and z == 2) and "water" or "stonebricks" } end end
    b[#b + 1] = { 2, -2, 2, "water" }
    for _, c in ipairs({ { 1, 1 }, { 3, 1 }, { 1, 3 }, { 3, 3 } }) do for y = 1, 3 do b[#b + 1] = { c[1], y, c[2], "log_oak" } end end
    for x = 0, 4 do for z = 0, 4 do if x == 0 or x == 4 or z == 0 or z == 4 then b[#b + 1] = { x, 4, z, "planks_spruce" } end end end
    return b
end
local function tower_blocks()
    local b = {}
    for x = 0, 4 do for z = 0, 4 do b[#b + 1] = { x, -1, z, "cobble" } end end
    for y = 0, 8 do for x = 1, 3 do for z = 1, 3 do
        local edge = x == 1 or x == 3 or z == 1 or z == 3
        if edge then
            local door = x == 2 and z == 3 and y <= 1
            b[#b + 1] = { x, y, z, door and "air" or ((y % 4 == 0 and "log_oak") or "cobble") }
        end
    end end end
    for x = 0, 4 do for z = 0, 4 do b[#b + 1] = { x, 9, z, "planks_oak" } end end
    for x = 0, 4 do for z = 0, 4 do if x == 0 or x == 4 or z == 0 or z == 4 then b[#b + 1] = { x, 10, z, "planks_oak" } end end end
    return b
end
local BLUEPRINT = { house = { house_blocks, 5, 2 }, farm = { farm_blocks, 7, 3 }, well = { well_blocks, 5, 2 }, tower = { tower_blocks, 5, 2 } }

-- ---------------------------------------------------------------------------
-- Plots: spiral cells round the centre, level ground, not water
-- ---------------------------------------------------------------------------
local function spiral_cell(n)                  -- 0 -> (0,0), then the ring out from there
    if n == 0 then return 0, 0 end
    local x, z, dx, dz, seg, len, passed = 0, 0, 1, 0, 1, 1, 0
    for _ = 1, n do
        x, z = x + dx, z + dz; passed = passed + 1
        if passed == len then passed = 0; dx, dz = -dz, dx; seg = seg + 1; if seg % 2 == 1 then len = len + 1 end end
    end
    return x, z
end
local function height_of(x, z, ref)
    local top = C.ground_below(x, ref + 12, z, 30)
    return top
end
local function judge_cell(v, ix, iz)
    local ox, oz = v.cx + ix * CELL - 2, v.cz + iz * CELL - 2         -- the building sits in the cell's middle
    local hs, lo, hi = {}, 1e9, -1e9
    for _, o in ipairs({ { 0, 0 }, { 6, 0 }, { 0, 6 }, { 6, 6 }, { 3, 3 }, { 3, 0 }, { 0, 3 }, { 6, 3 }, { 3, 6 } }) do
        local x, z = ox + o[1], oz + o[2]
        local h = height_of(x, z, v.cy)
        if not h then return nil end
        if C.is_water(x, h, z) or C.is_water(x, h - 1, z) then return nil end
        local under = C.block(x, h - 1, z)
        if under == "air" or under == "lava" or under == "flowing_lava" then return nil end
        hs[#hs + 1] = h; if h < lo then lo = h end; if h > hi then hi = h end
    end
    if hi - lo > 4 then return nil end
    table.sort(hs)
    return ox, hs[5], oz
end

-- What the builders look at to decide which home to build on this plot (see homes.lua)
local function home_context(v, ox, level, oz)
    local near_water = false
    for x = -9, 15, 3 do for z = -9, 15, 3 do
        if C.is_water(ox + x, level - 1, oz + z) or C.is_water(ox + x, level - 2, oz + z) then near_water = true end
    end end
    local under = C.block(ox + 3, level - 1, oz + 3)
    local stone = under == "stone" or under == "cobble" or under == "andesite" or under == "granite" or under == "diorite" or level > 85
    return { biome = get_biome and get_biome(ox + 3, oz + 3) or "", pop = v.pop or #(v.houses or {}), beds = #v.houses, built = v.built or 0,
             near_water = near_water, stone = stone, rift = false, planks = v.planks }
end

-- Make a queue of blocks for a project: level the plot, then the building
local function make_project(v, kind)
    local bp = BLUEPRINT[kind]
    for _ = 1, 40 do
        local ix, iz = spiral_cell(v.spiral)
        local key = ix .. "," .. iz
        local state = v.cells[key]
        if state == nil then
            local ox, level, oz = judge_cell(v, ix, iz)
            if ox then
                -- the front faces the centre
                local dx, dz = v.cx - (ox + 2), v.cz - (oz + 2)
                local k
                if abs(dz) >= abs(dx) then k = dz >= 0 and 0 or 2 else k = dx > 0 and 3 or 1 end
                if ix == 0 and iz == 0 then k = 0 end
                local blocks = {}
                local size = 7
                -- level: clear the volume above, fill under the floor
                for x = -1, size do for z = -1, size do
                    for y = 0, 12 do blocks[#blocks + 1] = { ox + x, level + y, oz + z, "air", true } end
                    for y = 2, 5 do
                        local bx, by, bz = ox + x, level - y, oz + z
                        local n = C.block(bx, by, bz)
                        if n == "air" or n == "water" or n == "flowing_water" or LOGS[n] or n:find("leaves") then
                            blocks[#blocks + 1] = { bx, by, bz, "dirt", true }
                        end
                    end
                    blocks[#blocks + 1] = { ox + x, level - 1, oz + z, "grass", true }
                end end
                local c = 2                                  -- the turning point of the blueprint
                local beds, home_name, tid = {}, nil, nil
                if kind == "house" and C.homes then
                    c = 3
                    tid = C.homes.pick(home_context(v, ox, level, oz))
                    local h = C.homes.make(tid, get_biome and get_biome(ox + 3, oz + 3) or nil)
                    home_name = h.name
                    for _, e in ipairs(h.blocks) do
                        local rx, rz = rot(e[1] - 3, e[3] - 3, k)
                        blocks[#blocks + 1] = { ox + 3 + rx, level + e[2], oz + 3 + rz, e[4], nil, C.homes.turn(e[5], k) }   -- stairs, doors... turn with the house
                    end
                    for _, b in ipairs(h.beds) do
                        local rx, rz = rot(b[1] - 3, b[3] - 3, k)
                        beds[#beds + 1] = { ox + 3 + rx, level + b[2], oz + 3 + rz, (b[4] + k) % 4 }
                    end
                else
                    for _, e in ipairs(bp[1]()) do
                        local rx, rz = rot(e[1] - 2, e[3] - 2, k)
                        blocks[#blocks + 1] = { ox + 2 + rx, level + e[2], oz + 2 + rz, e[4] }
                    end
                    if kind == "house" then
                        local rx, rz = rot(1 - 2, 1 - 2, k)
                        beds[1] = { ox + 2 + rx, level, oz + 2 + rz, (1 + k) % 4 }
                    end
                end
                v.cells[key] = kind
                v.spiral = v.spiral + 1
                local sx, sz = rot(0, c + 2, k)
                return { kind = kind, blocks = blocks, idx = 1, level = level, beds = beds, template = tid, home_name = home_name,
                         site = { ox + c + sx, level, oz + c + sz }, centre = { ox + c, level, oz + c }, k = k }
            else
                v.cells[key] = "bad"
                v.spiral = v.spiral + 1
            end
        else
            v.spiral = v.spiral + 1
        end
    end
    return nil
end
function V.queue_well(v)
    v.project = make_project(v, "well"); v.cells["0,0"] = "well"
end

-- ---------------------------------------------------------------------------
-- The village mind: needs -> projects, jobs, births. Runs every couple of seconds for villages a player is near.
-- ---------------------------------------------------------------------------
local function villagers_of(v)
    local out = {}
    for _, e in ipairs(entities.get_all() or {}) do
        if e.is_villager and e.vid == v.id and e:is_alive() then out[#out + 1] = e end
    end
    return out
end

-- 1. In save() / load() / found_village(): include `saplings` (default 8)
-- In found_village():
local v = {
    id = V.nextid, cx = floor(x), cy = floor(y), cz = floor(z),
    planks = 70, saplings = 8, food = 12, beds = 0, built = 0, spiral = 0,
    cells = { ["0,0"] = "well" }, houses = {}, farms = {}, born = 0,
    name = NAMES[random(#NAMES)] .. (random() < 0.5 and "" or " " .. random(2, 9))
}

-- 2. Strategic sapling placement around the village perimeter
local function plant_strategic_sapling(v, ox, oz)
    if (v.saplings or 0) <= 0 then return false end
    if not (engine.get_block_id and engine.get_block_id("sapling_oak") ~= 0) then return false end
    for _ = 1, 16 do
        local angle = random() * math.pi * 2
        local dist = random(16, 34)
        local tx = floor((ox or v.cx) + math.cos(angle) * dist)
        local tz = floor((oz or v.cz) + math.sin(angle) * dist)
        local g = C.ground_below(tx, v.cy + 14, tz, 30)
        if g then
            local ground = C.block(tx, g - 1, tz)
            local here = C.block(tx, g, tz)
            if (ground == "grass" or ground == "dirt") and here == "air" and not C.is_water(tx, g, tz) then
                engine.set_block(tx, g, tz, "sapling_oak")
                v.saplings = v.saplings - 1
                return true
            end
        end
    end
    return false
end

-- 3. In choose_project(v, pop, beds): let farms start when food is tight or planks are mid-range
local function choose_project(v, pop, beds)
    if v.planks < COST.farm then return nil end
    local farms_needed = math.max(1, math.ceil(pop / 4))
    local food_low = v.food < math.max(6, pop * 1.5)
    if (#v.farms == 0 or food_low) and #v.farms < farms_needed then
        return "farm"
    end
    if beds < pop + 1 and v.planks >= COST.house then
        return "house"
    end
    if #v.farms < farms_needed then
        return "farm"
    end
    if pop >= 8 and not v.tower and v.planks >= COST.tower then
        return "tower"
    end
    if v.planks >= COST.house + 30 then
        return "house"
    end
    return nil
end

local JOB_NEED = function(v, pop)
    return { builder = pop >= 1 and (1 + floor(pop / 10)) or 0, forager = (v.planks < 120) and (1 + floor(pop / 4)) or 1,
             farmer = math.min(#v.farms, pop), guard = floor(pop / 5) }
end

local function reassign(v, list)
    local pop = #list
    local need = JOB_NEED(v, pop)
    local have, by = { builder = 0, forager = 0, farmer = 0, guard = 0, elder = 0 }, { builder = {}, forager = {}, farmer = {}, guard = {}, elder = {} }
    for _, e in ipairs(list) do if e.job and have[e.job] then have[e.job] = have[e.job] + 1; table.insert(by[e.job], e) end end
    for _, job in ipairs({ "builder", "forager", "farmer", "guard" }) do
        while have[job] < (need[job] or 0) do
            local donor
            for _, j in ipairs({ "elder", "forager", "farmer", "guard", "builder" }) do
                if j ~= job and (have[j] > (need[j] or 0) or j == "elder") and #by[j] > 0 and (j == "elder" or have[j] > (need[j] or 0)) then donor = j; break end
            end
            if not donor then break end
            local e = table.remove(by[donor]); have[donor] = have[donor] - 1
            local n = C.swap(e, "creatures:villager_" .. job .. (random() < 0.5 and "_b" or ""), { vid = v.id, name = e.vname, home = e.home, born = e.born_at })
            have[job] = have[job] + 1
            if n then table.insert(by[job], n) end
        end
    end
end

local brain_t = 0
events.on("update", function(e)
    local dt = e.dt
    if not (entities and entities.get_players) then return end
    brain_t = brain_t + dt
    if brain_t < 2 then return end
    local step = brain_t; brain_t = 0
    local players = entities.get_players() or {}
    local dirty = false
    for _, v in pairs(V.list) do
        local near = false
        for _, p in ipairs(players) do
            if sqrt((p.x - v.cx) ^ 2 + (p.z - v.cz) ^ 2) < 110 then near = true; break end
        end
        if near then
            local list = villagers_of(v)
            local pop = #list; v.pop = pop
            v.food = math.max(0, v.food - pop * FOOD_USE * step)
            local nb = 0
            for _, h in ipairs(v.houses) do nb = nb + 1 end
            v.beds = nb
            if pop > 0 then reassign(v, list) end
            -- logs in the stockpile turn to planks as needed (the foragers' work)
            if not v.project then
                local want = choose_project(v, pop, v.beds)
                if want then
                    v.planks = v.planks - COST[want]
                    v.project = make_project(v, want)
                    if not v.project then v.planks = v.planks + COST[want] end
                    dirty = true
                end
            end
            -- births: free beds and enough food
            v.born = (v.born or 0) + step
            if pop > 0 and pop < 40 and v.beds > pop and v.food > pop * 2 + 4 and v.born > 90 then
                v.born = 0
                local h = v.houses[random(#v.houses)]
                if h then
                    local c = entities.spawn("creatures:villager_child", h[1] + 0.5, h[2] + 0.2, h[3] + 0.5, { vid = v.id })
                    v.food = v.food - 3
                end
            end
        end
    end
    if dirty then save() end
end)

-- ---------------------------------------------------------------------------
-- Building: placed by a builder standing at the site
-- ---------------------------------------------------------------------------
local function build_step(v, self, dt)
    local pr = v.project
    if not pr then return false end
    self.build_acc = math.min(6, (self.build_acc or 0) + dt * 14)           -- blocks a second (looking is free, placing costs)
    local looked = 0
    while pr.idx <= #pr.blocks and looked < 4000 do
        local b = pr.blocks[pr.idx]
        local cur = C.block(b[1], b[2], b[3])
        looked = looked + 1
        local spec = b[6]
        if cur == b[4] then
            pr.idx = pr.idx + 1
        elseif spec and spec.kind == "unscaffold" then
            -- taking the scaffolding down: only scaffolding goes. A block of the house that was built on the same spot meanwhile stays.
            if cur ~= "scaffolding" then pr.idx = pr.idx + 1
            else
                if self.build_acc < 0.5 then break end
                self.build_acc = self.build_acc - 0.5
                engine.set_block(b[1], b[2], b[3], "air")
                pr.idx = pr.idx + 1
            end
        elseif b[4] == "scaffolding" and cur ~= "air" then
            pr.idx = pr.idx + 1                       -- scaffolding never replaces a block of the house (or anything else)
        else
            local cost = b[5] and 0.25 or 1                                       -- levelling the ground goes quicker
            if self.build_acc < cost then break end
            self.build_acc = self.build_acc - cost
            if b[6] then C.homes.place(b[1], b[2], b[3], b[4], b[6]) else engine.set_block(b[1], b[2], b[3], b[4]) end
            pr.idx = pr.idx + 1
        end
    end
    if pr.idx > #pr.blocks then
        -- finished
        if pr.kind == "house" then
            -- one bed (and one entry in the village's list of homes) for each bed the template has
            for _, b in ipairs(pr.beds or {}) do
                if engine.place_multiblock then engine.place_multiblock("bed_red", b[1], b[2], b[3], b[4]) end
                v.houses[#v.houses + 1] = { b[1], b[2] + 1, b[3], pr.k }
            end
            if not pr.beds or #pr.beds == 0 then v.houses[#v.houses + 1] = { pr.centre[1], pr.centre[2] + 1, pr.centre[3], pr.k } end
        elseif pr.kind == "farm" then v.farms[#v.farms + 1] = { pr.centre[1], pr.centre[2], pr.centre[3] }
        elseif pr.kind == "tower" then v.tower = pr.centre end
        v.built = v.built + 1
        v.project = nil
        save()
    end
    return true
end

-- ---------------------------------------------------------------------------
-- The villagers
-- ---------------------------------------------------------------------------
local function parse_saved(self, saved)
    local data = type(saved) == "table" and saved or {}
    if type(saved) == "string" then
        local vid, name, hx, hy, hz, born = saved:match("^(%d*)|([^|]*)|(%-?%d*),(%-?%d*),(%-?%d*)|?(%-?%d*)")
        data = { vid = tonumber(vid), name = name, home = hx ~= "" and { tonumber(hx), tonumber(hy), tonumber(hz) } or nil, born = tonumber(born) }
    end
    return data
end

local GIVEN = { "Alder", "Briar", "Cole", "Dara", "Edda", "Finn", "Greta", "Hale", "Isla", "Jory", "Kit", "Lena", "Moss", "Nora", "Orin", "Pip", "Rue", "Sage", "Tamsin", "Wren" }

local function setup(self, saved, is_child)
    self.is_villager = true
    local d = parse_saved(self, saved)
    self.vname = d.name ~= "" and d.name or GIVEN[random(#GIVEN)]
    self.vid, self.home, self.born_at = d.vid, d.home, d.born
    if not self.vid then
        local x, y, z = self:get_pos()
        local v = nearest_village(x, z, 90)
        if not v then
            -- a new village, if the ground here is open enough (not in water, not nearly inside another village)
            if C.is_solid(x, y - 0.5, z) and not C.is_water(x, y, z) then v = C.found_village(x, y, z) end
        end
        self.vid = v and v.id or nil
    end
    local v = self.vid and V.list[self.vid]
    if v and not self.home and #v.houses > 0 then
        local h = v.houses[random(#v.houses)]; self.home = { h[1], h[2], h[3] }
    end
    self.timer = random(1, 3)
    self.age = 0
    self:set_nametag("")
end
local function save_state(self)
    local h = self.home or {}
    return string.format("%s|%s|%s,%s,%s|%s", self.vid or "", self.vname or "", h[1] or "", h[2] or "", h[3] or "", self.born_at or "")
end

local function stay_in_village(self, v, r)
    local x, y, z = self:get_pos()
    if sqrt((v.cx - x) ^ 2 + (v.cz - z) ^ 2) > r then self:go_to(v.cx + random(-6, 6), v.cy, v.cz + random(-6, 6), 1.6); return true end
    return false
end

local JOBS = {}
-- builder: walk to the building site and build
-- Where a builder climbs the scaffolding: the corner pole (found from the project's own scaffolding blocks) and the height of the plates.
local function scaffold_info(pr)
    if pr.scaf == nil then
        pr.scaf = false
        local lo, hi, px, pz
        for _, b in ipairs(pr.blocks) do
            if b[4] == "scaffolding" then
                if not lo or b[2] < lo then lo, px, pz = b[2], b[1], b[3] end
                if not hi or b[2] > hi then hi = b[2] end
            end
        end
        if lo and hi and hi > lo then pr.scaf = { x = px, z = pz, y0 = lo, top = hi } end
    end
    return pr.scaf or nil
end
JOBS.builder = function(self, v, dt)
    local pr = v.project
    if pr then
        local x, y, z = self:get_pos()
        local s = pr.site
        local info = scaffold_info(pr)
        local nb = pr.blocks[pr.idx]
        -- high work (past the scaffolding is up): climb the corner pole, work from the plates, climb down for the last clean-up
        if info and nb and C.block(info.x, info.y0, info.z) == "scaffolding" and C.block(info.x, info.top, info.z) == "scaffolding" then
            local high = nb[2] > info.y0 + 3 and nb[4] ~= "scaffolding" and not (nb[6] and nb[6].kind == "unscaffold")
            local pdx, pdz = x - (info.x + 0.5), z - (info.z + 0.5)
            local at_pole = pdx * pdx + pdz * pdz < 0.7
            if high then
                if not self.climb then
                    if not at_pole then self:go_to(info.x + 0.5, info.y0, info.z + 0.5, 2.2); self:set_animation("walk"); return true end
                    self.climb = { to = info.top + 1 }
                end
            elseif self.climb then
                self.climb.to = info.y0
                if y <= info.y0 + 0.6 then self.climb = nil
                elseif not at_pole and y > info.y0 + 1.5 then self:go_to(info.x + 0.5, y, info.z + 0.5, 1.6); self:set_animation("walk"); return true end
                if self.climb and y > info.y0 + 1.2 then self:set_animation("walk"); return true end      -- (nothing is taken down until the builder is on the ground)
            end
        elseif self.climb then self.climb = nil end
        local on_scaffold = self.climb and y > s[2] + 1.5
        local d = sqrt((x - s[1]) ^ 2 + (z - s[3]) ^ 2)
        if not on_scaffold and (d > 7 or abs(y - s[2]) > 5) then
            self:go_to(s[1] + 0.5, s[2], s[3] + 0.5, 2.2); self:set_animation("walk"); return true
        end
        if build_step(v, self, dt) then
            self:stop(); self:set_animation("work"); self:look_at(pr.centre[1], pr.centre[3]); return true
        end
    elseif self.climb then self.climb = nil end
    return false
end
-- forager: fell the nearest tree near the village; replant; bring the wood home
JOBS.forager = function(self, v, dt)
    if self.tree then
        local t = self.tree
        local x, y, z = self:get_pos()
        local d = sqrt((x - t[1]) ^ 2 + (z - t[3]) ^ 2)
        if d > 2.2 then
            if self:path_state() ~= "following" then self:go_to(t[1] + 0.5, t[2], t[3] + 0.5, 2) end
            self:set_animation("walk")
            self.tree_t = (self.tree_t or 0) + dt
            if self.tree_t > 25 then self.tree = nil; self.tree_t = 0 end
            return true
        end
        self:stop(); self:set_animation("work"); self:look_at(t[1], t[3])
        self.chop = (self.chop or 0) + dt
        if self.chop > 1.2 then
            self.chop = 0
            local ty = t[2]
            local cut = 0
            while LOGS[C.block(t[1], ty, t[3])] and cut < 14 do
                engine.set_block(t[1], ty, t[3], "air"); ty = ty + 1; cut = cut + 1
            end
            v.planks = v.planks + cut * 4
            if C.block(t[1], t[2] - 1, t[3]) == "dirt" or C.block(t[1], t[2] - 1, t[3]) == "grass" then
                if engine.get_block_id and engine.get_block_id("sapling_oak") ~= 0 then engine.set_block(t[1], t[2], t[3], "sapling_oak") end
            end
            self.tree = nil
        end
        return true
    end
    self.tree_look = (self.tree_look or 0) - dt
    if self.tree_look <= 0 then
        self.tree_look = 3
        local x, y, z = self:get_pos()
        for _ = 1, 40 do
            local tx, tz = floor(x + random(-24, 24)), floor(z + random(-24, 24))
            local g = C.ground_below(tx, y + 14, tz, 30)
            if g and LOGS[C.block(tx, g, tz)] and sqrt((tx - v.cx) ^ 2 + (tz - v.cz) ^ 2) < 60 then
                -- not the village's own beams: the block under the trunk must be dirt or grass
                local under = C.block(tx, g - 1, tz)
                if under == "dirt" or under == "grass" then self.tree = { tx, g, tz }; return true end
            end
        end
    end
    return false
end
-- farmer: harvest ripe wheat, replant; otherwise stroll the field
JOBS.farmer = function(self, v, dt)
    local f = v.farms[(self.farm_i or 0) % math.max(1, #v.farms) + 1]
    if not f then return false end
    if self.crop then
        local c = self.crop
        local x, y, z = self:get_pos()
        if sqrt((x - c[1] - 0.5) ^ 2 + (z - c[3] - 0.5) ^ 2) > 1.8 then
            if self:path_state() ~= "following" then self:go_to(c[1] + 0.5, c[2], c[3] + 0.5, 2) end
            self:set_animation("walk")
            self.crop_t = (self.crop_t or 0) + dt
            if self.crop_t > 12 then self.crop = nil; self.crop_t = 0 end
            return true
        end
        self:stop(); self:set_animation("work")
        self.chop = (self.chop or 0) + dt
        if self.chop > 0.8 then
            self.chop = 0
            if C.block(c[1], c[2], c[3]) == "wheat_ripe" then
                engine.set_block(c[1], c[2], c[3], "wheat_stage_0"); v.food = v.food + 3
            end
            self.crop = nil
        end
        return true
    end
    self.scan = (self.scan or 0) - dt
    if self.scan <= 0 then
        self.scan = 2
        local ripe
        for x = f[1] - 3, f[1] + 3 do for z = f[3] - 3, f[3] + 3 do
            if C.block(x, f[2], z) == "wheat_ripe" then ripe = { x, f[2], z }; break end
        end if ripe then break end end
        if ripe then self.crop = ripe; return true end
        self.farm_i = (self.farm_i or 0) + 1
    end
    if self:path_state() ~= "following" and random() < dt * 0.3 then self:go_to(f[1] + random(-2, 2) + 0.5, f[2], f[3] + 5 + 0.5, 1.3) end
    return false
end
-- guard: patrol; set upon monsters
-- blacksmith and cleric: they keep to the middle of the village and busy themselves at their craft (their forge and chapel come with the community buildings)
local function craftsman(self, v, dt)
    local x, y, z = self:get_pos()
    self.busy = (self.busy or random(4, 9)) - dt
    if self.working then
        self:stop(); self:set_animation("work"); self.working = self.working - dt
        if self.working <= 0 then self.working = nil; self.busy = random(6, 14) end
        return true
    end
    if self.busy <= 0 and self:path_state() ~= "following" then self.working = random(4, 8); return true end
    if sqrt((x - v.cx) ^ 2 + (z - v.cz) ^ 2) > 14 and self:path_state() ~= "following" then self:go_to(v.cx + random(-5, 5) + 0.5, v.cy, v.cz + random(-5, 5) + 0.5, 1.6); self:set_animation("walk"); return true end
    return false
end
JOBS.blacksmith, JOBS.cleric = craftsman, craftsman

JOBS.guard = function(self, v, dt)
    local x, y, z = self:get_pos()
    self.scan = (self.scan or 0) - dt
    if self.foe and (not self.foe:is_alive()) then self.foe = nil end
    if not self.foe and self.scan <= 0 then
        self.scan = 1
        for _, kind in ipairs({ "creatures:thornling", "creatures:thornling_ruins", "creatures:thornling_blossom", "creatures:thornling_withered", "zombie" }) do
            local list = entities.in_radius(x, y, z, 18, kind)
            if list and #list > 0 then self.foe = list[1]; break end
        end
    end
    if self.foe then
        local fx, fy, fz = self.foe:get_pos()
        self:go_to(fx, fy, fz, 3)
        self:set_animation("walk", 1.4)
        self.cd = (self.cd or 0) - dt
        if self:distance_to(fx, fy, fz) < 2.2 and self.cd <= 0 then
            self.cd = 0.8; self.foe:damage(5)
        end
        return true
    end
    return false
end

local function villager_def(prof, skin)
    local toddler, youth = prof == "child", prof == "youth"
    local child = toddler or youth                    -- the young ones don't work yet: a toddler plays, a youth (apprentice) tags along
    local name = "villager_" .. prof .. "_" .. (skin or 0)       -- model and picture made by tools/villagers2.py
    return {
        hitbox = toddler and { 0.4, 1.1 } or youth and { 0.5, 1.6 } or { 0.6, 1.95 }, health = 20,
        scale = toddler and 0.55 or youth and 0.82 or 1, step_height = 1.0,
        model = name .. ".geo.json", texture = name .. ".png", animations = "villager.animation.json",
        on_spawn = function(self, saved)
            setup(self, saved, child)
            self.job = prof
        end,
        on_save = save_state,
        on_punch = function(self, player) self.scare = 6 end,
        on_right_click = function(self, player, held)
            local v = self.vid and V.list[self.vid]
            if not v then C.say(player, self.vname .. ": I'm just wandering, looking for a place to settle."); return end
            local list = villagers_of(v)
            local say = string.format("%s of %s (%s): %d folk, %d homes, %d food, %d planks.", self.vname, v.name, (prof == "forager" and "lumberjack" or prof == "child" and "toddler" or prof == "youth" and "apprentice" or prof), #list, #v.houses, floor(v.food), floor(v.planks))
            if v.project then say = say .. " Building a " .. v.project.kind .. " (" .. floor(100 * v.project.idx / #v.project.blocks) .. "%)." end
            C.say(player, say)
            -- gifts: wood, wheat and bread go to the village stores
            if held == "planks_oak" or held == "planks_spruce" or held == "planks_birch" then v.planks = v.planks + 1; C.consume_held(held)
            elseif held == "wheat" or held == "bread" or held == "golden_apple" then v.food = v.food + 3; C.consume_held(held) end
        end,
        on_step = function(self, dt)
            self.age = self.age + dt
            if toddler and self.age > 120 then            -- toddler -> youth -> adult with a trade
                C.swap(self, "creatures:villager_youth" .. (random() < 0.5 and "_b" or ""), { vid = self.vid, name = self.vname, home = self.home })
                return
            elseif youth and self.age > 120 then
                local pick = ({ "farmer", "builder", "forager", "guard" })[random(4)]
                C.swap(self, "creatures:villager_" .. pick .. (random() < 0.5 and "_b" or ""), { vid = self.vid, name = self.vname, home = self.home })
                return
            end
            local v = self.vid and V.list[self.vid]
            if self.scare and self.scare > 0 then
                self.scare = self.scare - dt
                if self:path_state() ~= "following" then self:wander(10, 3.2) end
                self:set_animation("walk", 1.6); return
            end
            if not v then
                self.timer = self.timer - dt
                if self.timer <= 0 and self:path_state() ~= "following" then self.timer = random(4, 8); self:wander(12, 1) end
                self:set_animation(self:path_state() == "following" and "walk" or "idle")
                -- somebody founded a village nearby since: join it
                local x, y, z = self:get_pos()
                local nv = nearest_village(x, z, 90); if nv then self.vid = nv.id end
                return
            end
            local x, y, z = self:get_pos()
            -- night: home to bed
            local t = sky and sky.get_time and sky.get_time() or 0.75
            local night = t < 0.45
            if night and not child then
                local h = self.home or (#v.houses > 0 and { v.houses[1][1], v.houses[1][2], v.houses[1][3] }) or nil
                if not self.home and h then self.home = h end
                if h then
                    local d = sqrt((x - h[1]) ^ 2 + (z - h[3]) ^ 2)
                    if d > 2 then
                        if self:path_state() ~= "following" then self:go_to(h[1] + 0.5, h[2], h[3] + 0.5, 2.2) end
                        self:set_animation("walk"); return
                    end
                    self:stop(); self:set_animation("idle"); return
                end
            end
            if not child and JOBS[prof] and JOBS[prof](self, v, dt) then return end
            self.timer = self.timer - dt
            if self.timer <= 0 and self:path_state() ~= "following" then
                self.timer = random(3, 8)
                if not stay_in_village(self, v, 38) and random() < 0.7 then self:wander(child and 7 or 9, 1.1) end
            end
            self:set_animation(self:path_state() == "following" and "walk" or "idle")
        end,
    }
end
for _, prof in ipairs({ "farmer", "builder", "forager", "guard", "elder", "blacksmith", "cleric", "youth", "child" }) do
    entities.register("creatures:villager_" .. prof, villager_def(prof, 0))
    entities.register("creatures:villager_" .. prof .. "_b", villager_def(prof, 1))
end
-- the plain name makes a settler of no particular trade (the brain gives it a job)
entities.register("creatures:villager", villager_def("elder", 0))

-- Wild groups come across the land now and then; a group on open ground settles.
if entities.register_spawn then
    entities.register_spawn({ name = "creatures:villager_elder", on = { "grass" }, min_light = 10, sky = true, when = "day", chance = 0.004, group = { 3, 5 }, max_nearby = 8 })
end

-- Villages load when this mod does and save whenever they change (above). The engine has no "world loaded" /
-- "world saved" hooks, so the old on_world_loaded / on_world_save functions that stood here were never called: removed.
load()
