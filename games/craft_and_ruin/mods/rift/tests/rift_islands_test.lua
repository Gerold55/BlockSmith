-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Rules test for the Rift's island layers (no engine needed: the engine is stubbed). Run from this folder:  lua5.4 rift_islands_test.lua
local stub = setmetatable({}, { __index = function(t) return t end, __call = function(t) return t end })
local real_G = _G
setmetatable(_G, { __index = function(_, k) if k == "RIFT" then return nil end return stub end })
engine = stub; dimensions = stub; events = stub; survival = stub; structures = stub; particles = stub; sky = stub; loot = stub
g_CurrentModPath = "."
local chunk = loadfile("../init.lua")
local ok, err = pcall(chunk)
assert(ok, "loading init.lua: " .. tostring(err))
local R = RIFT
local fails, passes = 0, 0
local function check(c, m) if c then passes = passes + 1 else fails = fails + 1; print("FAIL: " .. m) end end

check(#R.layers == 5, "five island layers")
-- counts per layer in a 1024 x 1024 area, and sizes inside each layer's range
local total, byname = 0, {}
for li, L in ipairs(R.layers) do
    local n = 0
    for cx = 0, 1024 // L.cell - 1 do for cz = 0, 1024 // L.cell - 1 do
        local I = R.island_of(li, cx, cz)
        if I then
            n = n + 1
            check(I.R >= L.r0 - 0.001 and I.R <= L.r1 + 0.001, L.name .. " radius in range: " .. I.R)
            -- inside its own cell
            check(I.ox - I.reach >= cx * L.cell - 1 and I.ox + I.reach <= (cx + 1) * L.cell + 1, L.name .. " stays inside its cell at " .. cx .. "," .. cz)
            check(I.top - I.T >= 4, L.name .. " bottom above the world floor")
            check(I.top <= 226, L.name .. " top below the sky limit")
        end
    end end
    byname[L.name] = n; total = total + n
end
print("islands in 1024x1024:", total, "giant", byname.giant, "large", byname.large, "medium", byname.medium, "small", byname.small, "tiny", byname.tiny)
check(byname.giant >= 8 and byname.large >= 30 and byname.medium >= 150 and byname.small >= 600, "a dense sky: enough islands of each size")
-- same layer: no two islands overlap in the plan view
local bad = 0
for li, L in ipairs(R.layers) do
    for cx = 0, 6 do for cz = 0, 6 do
        local A, B = R.island_of(li, cx, cz), R.island_of(li, cx + 1, cz)
        if A and B and math.sqrt((A.ox - B.ox) ^ 2 + (A.oz - B.oz) ^ 2) < (A.R + B.R) * 1.1 then bad = bad + 1 end
    end end
end
check(bad == 0, "islands of one layer never overlap, overlaps: " .. bad)
-- the spawn island's neighbourhood is clear
local near = 0
for li, L in ipairs(R.layers) do
    for cx = -2, 2 do for cz = -2, 2 do
        local I = R.island_of(li, cx, cz)
        if I and math.sqrt(I.ox ^ 2 + I.oz ^ 2) < I.reach * 0.85 + 26 then near = near + 1 end
    end end
end
check(near == 0, "nothing near the spawn island")
-- deterministic
local a, b = R.island_of(3, 5, 7), R.island_of(3, 5, 7)
check((a == nil) == (b == nil) and (a == nil or (a.ox == b.ox and a.top == b.top)), "same cell, same island")
print(string.format("rift_islands_test: %d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
