-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Run: lua5.4 vault_test.lua   (the pure voxel builder: shape rules of the dungeon)
dofile("../vault.lua")
local V = PRISM.vault
local B, marks = V.build(0, 0, 70, function(x, G, z, set) set(x, G, z, "prism:limestone") end)
local n = 0; for _ in pairs(B) do n = n + 1 end
assert(n > 10000, "a real build: " .. n)
local function at(x, y, z) return B[x .. "," .. y .. "," .. z] end
local F1, F2 = 60, 48
assert(at(18, F1 + 1, 18) == "prism:sun_lens_e", "lens under the shaft")
assert(at(16, F1 + 1, 12) == "prism:seal_off", "seal")
assert(at(34, F1 + 1, 18) == "prism:vault_gate", "gate")
assert(at(36, F2 + 1, 37) == "prism:watcher_seed", "watcher")
for y = F1 + 9, 78 do assert(at(18, y, 18) == "air", "open shaft at " .. y) end
-- the lens's ray can go east: cells between lens and splitter are air
for u = 19, 23 do assert(at(u, F1 + 1, 18) == "air", "road east " .. u) end
-- the whole ray path to the seal: flip mirror at (30,18) and the road north/west must be air
for v = 13, 17 do assert(at(30, F1 + 1, v) == "air", "north leg " .. v) end
for u = 17, 29 do assert(at(u, F1 + 1, 12) == "air", "west leg " .. u) end
-- stair walkable: each step has air 2 above
for k = 0, 9 do assert(at(24, 70 - k + 1, 1 + k) == "air" and at(24, 70 - k + 2, 1 + k) == "air", "headroom on step " .. k) end
print("vault_test OK", n)
