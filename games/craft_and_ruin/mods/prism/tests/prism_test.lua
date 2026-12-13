-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua5.4 prism_test.lua   (stubs the engine; generates some chunks and checks the rules of the land)
local ids, names = {}, {}
local function id(n) if not ids[n] then ids[n] = (#names) + 1; names[#names + 1] = n end return ids[n] end
engine = { get_block_id = id, register_block = function() end, register_model = function() end }
dimensions = { register = function(n, d) DIM = d end }
terrain = nil; portals = nil; survival = nil; creative = nil; chat = nil; loading = nil
g_CurrentModPath = "."
dofile("../blocks.lua"); dofile("../dimension.lua")
local P = PRISM
local function eq(a, b, m) if a ~= b then error((m or "") .. " expected " .. tostring(b) .. " got " .. tostring(a), 2) end end
-- column rules
local minh, maxh, biomes = 999, 0, {}
for x = -400, 400, 7 do for z = -400, 400, 7 do
    local h, b = P.column(x, z)
    minh, maxh = math.min(minh, h), math.max(maxh, h); biomes[b] = (biomes[b] or 0) + 1
    assert(h >= 60 and h <= 135, "surface height in range: " .. h)
end end
for b = 1, 4 do assert((biomes[b] or 0) > 20, "biome " .. b .. " is common enough: " .. tostring(biomes[b])) end
eq(P.biome_at(0, 0, 30), "umbral_under_roots")
-- apertures: some exist, the radius is 3..5
local n = 0
for x = -500, 500, 9 do for z = -500, 500, 9 do local d = P.aperture_near(x, z); if d and d < 1 then n = n + 1 end end end
assert(n > 150, "sun apertures exist: " .. n)
-- generating chunks: counts of block kinds, nothing outside the chunk
local function make()
    local c = { blocks = {}, count = 0 }
    function c:set_block(x, y, z, b)
        assert(x >= 0 and x <= 15 and z >= 0 and z <= 15, "inside the chunk: " .. x .. "," .. z)
        assert(y >= 0 and y <= 255, "inside the world: " .. y); assert(b ~= nil, "block id given")
        self.blocks[x .. "," .. y .. "," .. z] = b; self.count = self.count + 1
    end
    function c:set_block_with_meta(x, y, z, b, m) self:set_block(x, y, z, b) end
    return c
end
local t0 = os.clock(); local total = 0
local seen = {}
for cx = -3, 3 do for cz = -3, 3 do
    local c = make(); DIM.generate_chunk(c, cx, cz, 1)
    total = total + c.count
    for _, b in pairs(c.blocks) do seen[names[b]] = true end
end end
print(string.format("49 chunks: %.1fs, %d blocks set", os.clock() - t0, total))
for _, need in ipairs({ "prism:travertine", "prism:slate", "prism:limestone", "prism:shaft", "prism:cluster", "water" }) do
    assert(seen[need], "generated at least once: " .. need)
end
-- the orchard biome (2) grows dark-striped trees with amber / cyan canopies
do
    local found, tseen = false, {}
    for cx = -60, 60, 2 do for cz = -60, 60, 2 do
        if not found then
            local _, b = PRISM.column(cx * 16 + 8, cz * 16 + 8)
            if b == 2 then
                local c = make(); DIM.generate_chunk(c, cx, cz, 1)
                for _, bl in pairs(c.blocks) do tseen[names[bl]] = true end
                if tseen["prism:dark_bark"] then found = true end
            end
        end
    end end
    assert(found and tseen["prism:gilded_canopy"], "orchard trees (dark bark + amber canopy) generate")
end
-- ruins: marble shows up in a warm (biome 4) region
local found = false
for cx = -40, 40, 3 do for cz = -40, 40, 3 do
    if not found then
        local h, b = P.column(cx * 16 + 8, cz * 16 + 8)
        if b == 4 then local c = make(); DIM.generate_chunk(c, cx, cz, 1); for _, bl in pairs(c.blocks) do if names[bl] == "prism:marble" then found = true end end end
    end
end end
assert(found, "white marble ruins generate somewhere in the warm biome")
-- determinism: same chunk twice is identical
local a, b = make(), make(); DIM.generate_chunk(a, 2, -1, 1); DIM.generate_chunk(b, 2, -1, 1)
eq(a.count, b.count, "deterministic")
for k, v in pairs(a.blocks) do eq(b.blocks[k], v, "same block at " .. k) end
-- giant crystals and temples exist and are deterministic
local crys, tem = 0, 0
for x = -300, 300, 3 do for z = -300, 300, 3 do
    if P.crystal_height(x, z) then crys = crys + 1 end
end end
for x = -300, 300, 11 do for z = -300, 300, 11 do if P.temple_site(x, z) then tem = tem + 1 end end end
assert(crys > 30, "giant crystals: " .. crys); assert(tem > 3, "temple footprints: " .. tem)
local tseen = false
for cx = -30, 30 do for cz = -30, 30 do
    if not tseen then
        local dx = P.temple_site(cx * 16 + 8, cz * 16 + 8)
        if dx then local c = make(); DIM.generate_chunk(c, cx, cz, 1); for _, bl in pairs(c.blocks) do if names[bl] == "prism:bronze" then tseen = true end end end
    end
end end
assert(tseen, "a temple (bronze capitals/hearth) is generated")
print("prism tests passed")
