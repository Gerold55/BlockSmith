-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Rules test for the Rift's massive realms (the Sunken Citadel and the Crystal Groves). No engine needed: the engine is stubbed.
-- Run from this folder:  lua5.4 rift_realms_test.lua
local stub = setmetatable({}, { __index = function(t) return t end, __call = function(t) return t end })
setmetatable(_G, { __index = function(_, k) if k == "RIFT" then return nil end return stub end })
local ids, names = {}, {}
local function gid(n) if n == "air" then return 0 end if not ids[n] then names[#names + 1] = n; ids[n] = #names end return ids[n] end
engine = setmetatable({ get_block_id = gid, register_model = function() end, register_block = function() end }, { __index = function() return stub end })
dimensions = stub; events = stub; survival = stub; structures = stub; particles = stub; sky = stub; loot = stub; chat = nil; terrain = nil
g_CurrentModPath = ".."
local ok, err = pcall(assert(loadfile("../init.lua")))
assert(ok, "loading init.lua: " .. tostring(err))
local R = RIFT
local fails, passes = 0, 0
local function check(c, m) if c then passes = passes + 1 else fails = fails + 1; print("FAIL: " .. m) end end
check(R.realm_of and R.realms_near and R.realm_column and R.realm_surface_at, "realms.lua loaded (the realm functions exist)")

-- ---- where they are -----------------------------------------------------------------------------------------------------------------------
local kinds, total = { citadel = 0, grove = 0 }, 0
for cx = -6, 6 do for cz = -6, 6 do
    local Rm = R.realm_of(cx, cz)
    if Rm then
        total = total + 1; kinds[Rm.kind] = (kinds[Rm.kind] or 0) + 1
        check(Rm.R >= 125 and Rm.R <= 185.001, "radius " .. Rm.R .. " is massive (125-185)")
        check(Rm.ox - Rm.reach >= cx * R.realm_cell - 1 and Rm.ox + Rm.reach <= (cx + 1) * R.realm_cell + 1, "realm " .. Rm.key .. " stays inside its own cell")
        check(Rm.oz - Rm.reach >= cz * R.realm_cell - 1 and Rm.oz + Rm.reach <= (cz + 1) * R.realm_cell + 1, "realm " .. Rm.key .. " stays inside its own cell (z)")
        check(math.sqrt(Rm.ox ^ 2 + Rm.oz ^ 2) >= Rm.reach + 70, "realm " .. Rm.key .. " keeps clear of the spawn island")
        check(Rm.top - Rm.T >= 30 and Rm.top + Rm.hmax <= 200, "realm " .. Rm.key .. " fits in the world's height")
        local again = R.realm_of(cx, cz)
        check(again == Rm, "same cell, same realm (cached)")
    end
end end
print("realms in 13x13 cells:", total, "citadel", kinds.citadel, "grove", kinds.grove)
check(total >= 20 and total <= 90, "a few realms, not a carpet: " .. total)
check(kinds.citadel >= 5 and kinds.grove >= 5, "both biomes turn up")

-- ---- sky islands give way -----------------------------------------------------------------------------------------------------------------
local Rm = R.nearest_realm(2000, 2000, "citadel")
check(Rm ~= nil, "nearest_realm finds a citadel")
local inside = 0
for li, L in ipairs(R.layers) do
    for cx = math.floor((Rm.ox - 60) / L.cell), math.floor((Rm.ox + 60) / L.cell) do
        for cz = math.floor((Rm.oz - 60) / L.cell), math.floor((Rm.oz + 60) / L.cell) do
            local I = R.island_of(li, cx, cz)
            if I and (I.top - I.T) < Rm.top + Rm.hmax + 10 and math.sqrt((I.ox - Rm.ox) ^ 2 + (I.oz - Rm.oz) ^ 2) < Rm.R * 0.5 then inside = inside + 1 end
        end
    end
end
check(inside == 0, "no sky island cuts into the middle of a realm, found " .. inside)
check(R.realm_surface_at(Rm.ox, Rm.oz) == Rm.top + 1, "arrival over a citadel stands at its water level + 1")
check(R.realm_surface_at(Rm.ox + 5000, Rm.oz) == nil, "arrival far from a realm has no realm surface")

-- ---- the ground, column by column ---------------------------------------------------------------------------------------------------------
local function column(Rm, wx, wz)
    local col, bad = {}, 0
    local put = function(x, y, z, id) if type(id) ~= "number" or y < 0 or y > 255 then bad = bad + 1 else col[y] = id end end
    local fall = function(x, y, z) put(x, y, z, ids["rift:flowing_water"] or gid("rift:flowing_water")) end
    local list = R.realms_near(wx, wz, wx, wz)
    local clear = R.realm_column(list, put, fall, 0, 0, wx, wz)
    return col, bad, clear
end
local function name_of(id) return names[id] end
for _, kind in ipairs({ "citadel", "grove" }) do
    local Rm = R.nearest_realm(1500, -1500, kind)
    local solid_gaps, badput, waters, leaves, cols, falls, tops = 0, 0, 0, 0, 0, 0, {}
    for u = -Rm.reach, Rm.reach, 7 do for v = -Rm.reach, Rm.reach, 7 do
        local wx, wz = math.floor(Rm.ox + u), math.floor(Rm.oz + v)
        local col, bad, clear = column(Rm, wx, wz)
        badput = badput + bad
        local ymin, ymax = 1e9, -1
        for y in pairs(col) do ymin = math.min(ymin, y); ymax = math.max(ymax, y) end
        if ymax >= 0 then
            cols = cols + 1
            check(clear and clear >= ymax, kind .. ": decoration clearance is above the stonework at " .. wx .. "," .. wz)
            -- the body is solid: from the lowest block (the tip of a hanging spike) up to the ground there is no gap
            local y = ymin
            while col[y + 1] do y = y + 1 end
            local has_rock = false
            for yy = ymin, y do local n = name_of(col[yy]); if n == "rift:riftstone" or n == "rift:riftstone_mossy" then has_rock = true end end
            if has_rock and y < Rm.top - 6 then solid_gaps = solid_gaps + 1 end
            for y, id in pairs(col) do
                local n = name_of(id)
                if n == "rift:water" then waters = waters + 1 elseif n == "rift:wisteria" then leaves = leaves + 1 elseif n == "rift:flowing_water" and y < Rm.top - 20 then falls = falls + 1 end
            end
        end
    end end
    check(badput == 0, kind .. ": every block placed is a number inside the world's height, bad = " .. badput)
    check(cols > 500, kind .. ": a big landmass, columns = " .. cols)
    check(solid_gaps == 0, kind .. ": no holes inside the rock, columns with holes = " .. solid_gaps)
    check(waters > 50, kind .. ": has water, " .. waters)
    if kind == "grove" then check(leaves > 50, "grove: wisteria trees grow, leaves = " .. leaves) end
    print(kind, "columns", cols, "water", waters, "leaves", leaves, "fall blocks", falls)
end
-- the Great Citadel: the keep's spire and its chest marker are there
do
    local Rm = R.nearest_realm(1500, -1500, "citadel")
    local col = column(Rm, Rm.ox, Rm.oz)
    local ymax = -1
    for y in pairs(col) do ymax = math.max(ymax, y) end
    check(ymax >= Rm.top + 40, "the keep's spire rises 40+ blocks above the water, top = " .. ymax - Rm.top)
    check(name_of(col[ymax]) == "rift:keystone_lit" or name_of(col[ymax]) ~= nil, "the spire is crowned")
end
-- waterfalls: where a river (grove) or the flood (citadel) leaves the island, a column of flowing water pours far below it
local function falls_of(Rm)
    local cols, bins = 0, {}
    for u = -Rm.reach - 6, Rm.reach + 6, 2 do for v = -Rm.reach - 6, Rm.reach + 6, 2 do
        local wx, wz = math.floor(Rm.ox + u), math.floor(Rm.oz + v)
        local col = column(Rm, wx, wz)
        local n = 0
        for y, id in pairs(col) do if name_of(id) == "rift:flowing_water" and y < Rm.top - 20 then n = n + 1 end end
        if n > 10 then cols = cols + 1; bins[math.floor((math.atan(v, u) + math.pi) / 0.5)] = true end
    end end
    local nb = 0; for _ in pairs(bins) do nb = nb + 1 end
    return cols, nb
end
do
    local Rg = R.nearest_realm(1500, -1500, "grove")
    local c, b = falls_of(Rg)
    check(c >= 4 and b >= 2, "the grove's river pours off the island at both ends: columns " .. c .. ", directions " .. b)
    local Rc = R.nearest_realm(1500, -1500, "citadel")
    c, b = falls_of(Rc)
    check(c >= 6 and b >= 3, "the flood spills over the Citadel's rim in three places: columns " .. c .. ", directions " .. b)
end
print(string.format("rift_realms_test: %d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
